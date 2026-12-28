import EventKit
import SwiftUI

struct Todo: Identifiable, Equatable { var id: String, title: String, due: Date?, timed: Bool, done = false }
struct Meeting: Identifiable, Equatable { var id: String, title: String, start: Date, end: Date, join: URL? }

/// Reads and writes Apple's own Reminders and Calendar, so everything syncs with the phone.
final class Today: ObservableObject {
    @Published var todos: [Todo] = []
    @Published var meetings: [Meeting] = []
    @Published var remindersOK = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    @Published var calendarOK = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    @Published var problem: String?
    var onDue: (Peek) -> Void = { _ in }
    private var store = EKEventStore()
    private var justDone: Set<String> = []
    private(set) var alarm: Timer?
    private var announced: Set<String> = []

    private var on = false, listening = false
    func start() {
        on = true
        defer { refresh() }
        guard !listening else { return }
        listening = true
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }
    func stop() { on = false; alarm?.invalidate(); alarm = nil }

    func connect(_ kind: EKEntityType) {
        let status = EKEventStore.authorizationStatus(for: kind)
        if status == .denied || status == .restricted || status == .writeOnly {
            let pane = kind == .reminder ? "Privacy_Reminders" : "Privacy_Calendars"
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
            return
        }
        let answer: (Bool, Error?) -> Void = { ok, _ in DispatchQueue.main.async {
            if kind == .reminder { self.remindersOK = ok } else { self.calendarOK = ok }
            self.store = EKEventStore() // a store made before permission was given stays empty
            self.refresh()
        } }
        if kind == .reminder { store.requestFullAccessToReminders(completion: answer) } else { store.requestFullAccessToEvents(completion: answer) }
    }

    func refresh() {
        guard on else { return } // the calendar keeps announcing changes after the widget is removed
        let now = Date()
        if calendarOK {
            let query = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(24 * 3600), calendars: nil)
            meetings = store.events(matching: query).filter { !$0.isAllDay && $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(3).map {
                Meeting(id: "\($0.eventIdentifier ?? "")\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                        join: Self.joinLink([$0.url?.absoluteString, $0.location, $0.notes]))
            }
        }
        guard remindersOK else { schedule(); return }
        let done = justDone
        store.fetchReminders(matching: store.predicateForReminders(in: nil)) { [weak self] found in
            let all = (found ?? []).filter { !$0.isCompleted || done.contains($0.calendarItemIdentifier) }.map { r in
                Todo(id: r.calendarItemIdentifier, title: r.title ?? "Untitled", due: r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, timed: r.dueDateComponents?.hour != nil, done: r.isCompleted)
            }
            DispatchQueue.main.async { self?.todos = Self.sorted(all); self?.schedule() }
        }
    }
    static func sorted(_ all: [Todo]) -> [Todo] { all.sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) } }

    /// Reminders checked off here stay in the list, crossed out, until the notch closes.
    func closed() { if !justDone.isEmpty { justDone = []; refresh() } }

    func toggle(_ todo: Todo) {
        guard let r = store.calendarItem(withIdentifier: todo.id) as? EKReminder else { return refresh() }
        r.isCompleted = !todo.done
        do {
            try store.save(r, commit: true)
            if r.isCompleted { justDone.insert(todo.id) } else { justDone.remove(todo.id) }
            if let i = todos.firstIndex(where: { $0.id == todo.id }) { todos[i].done = r.isCompleted }
            problem = nil
        } catch { problem = "Couldn’t save that. Try it in the Reminders app." }
    }

    func add(_ typed: String) -> Bool {
        let (title, due, timed) = Self.read(typed)
        guard !title.isEmpty, let list = store.defaultCalendarForNewReminders() else { return false }
        let r = EKReminder(eventStore: store)
        r.title = title; r.calendar = list
        if let due { r.dueDateComponents = Calendar.current.dateComponents(timed ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: due); if timed { r.addAlarm(EKAlarm(absoluteDate: due)) } }
        do { try store.save(r, commit: true); problem = nil; refresh(); return true } catch { problem = "Couldn’t save that. Try it in the Reminders app."; return false }
    }

    /// "Call mom tomorrow at 5pm" becomes "Call mom", due tomorrow at 5. "Pay rent friday" is due that day, at no set time.
    static func read(_ typed: String, now: Date = Date()) -> (title: String, due: Date?, timed: Bool) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let hit = finder.matches(in: text, range: NSRange(text.startIndex..., in: text)).last, let due = hit.date, let range = Range(hit.range, in: text) else { return (text, nil, false) }
        // macOS says 12:00 when no time was typed, so noon has to be spelled out to count.
        // shortcut: only knows English words for noon, add others if AirNotch gets translated.
        let timed = due != Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: due) || text[range].range(of: #"noon|midday|\b12(:00| ?p)|at 12\b(?!/)"#, options: [.regularExpression, .caseInsensitive]) != nil
        guard due > (timed ? now : Calendar.current.startOfDay(for: now)) else { return (text, nil, false) }
        var title = text.replacingCharacters(in: range, with: " ").split(separator: " ").joined(separator: " ")
        for word in [" at", " on", " by"] where title.lowercased().hasSuffix(word) { title = String(title.dropLast(word.count)) }
        return title.isEmpty ? (text, nil, false) : (title, due, timed)
    }

    static func joinLink(_ places: [String?]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in places.compactMap({ $0 }) {
            for hit in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = hit.url, url.scheme == "https", let host = url.host?.lowercased(), hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    /// The next thing worth a quiet word: a reminder with a time, or a meeting five minutes out.
    static func nextPeek(_ todos: [Todo], _ meetings: [Meeting], after now: Date) -> (at: Date, key: String, peek: Peek)? {
        let time = Date.FormatStyle.dateTime.hour().minute()
        let a = todos.filter { $0.timed && !$0.done }.compactMap { t in t.due.map { ($0, t.id + "\($0.timeIntervalSince1970)", Peek(title: t.title, detail: "Reminder, due now", tab: .today)) } }
        let b = meetings.map { ($0.start.addingTimeInterval(-300), $0.id, Peek(title: $0.title, detail: "Starts at \($0.start.formatted(time))", tab: .today)) }
        return (a + b).filter { $0.0 > now }.min { $0.0 < $1.0 }.map { (at: $0.0, key: $0.1, peek: $0.2) }
    }
    private func schedule() {
        alarm?.invalidate()
        guard on else { return }
        // Look again within the hour even if nothing is due, so meetings entering the 24-hour window are noticed.
        let next = Self.nextPeek(todos, meetings, after: Date()), wait = min(next?.at.timeIntervalSinceNow ?? 3600, 3600)
        let t = Timer(timeInterval: max(wait, 0.1), repeats: false) { [weak self] _ in
            guard let self else { return }
            if let next, next.at <= Date().addingTimeInterval(1), self.announced.insert(next.key).inserted { self.onDue(next.peek) }
            self.refresh()
        }
        RunLoop.main.add(t, forMode: .common)
        alarm = t
    }
}

struct TodayView: View {
    @EnvironmentObject var today: Today
    var body: some View {
        if !today.remindersOK && !today.calendarOK {
            VStack(alignment: .leading, spacing: 12) {
                Message(title: "Your day, up here", detail: "Uses Apple’s Reminders and Calendar, so it matches your iPhone. Connect one or both.").frame(maxHeight: 90)
                HStack { Button("Connect Reminders") { today.connect(.reminder) }; Button("Connect Calendar") { today.connect(.event) } }.buttonStyle(Pill())
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if today.calendarOK { ForEach(today.meetings.prefix(2)) { MeetingRow(meeting: $0) } }
                if today.remindersOK {
                    if today.todos.isEmpty { Text("Nothing on your list.").font(.system(size: 14, weight: .medium)).opacity(0.7).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading) }
                    else { ScrollView(showsIndicators: false) { LazyVStack(alignment: .leading, spacing: 0) { ForEach(today.todos) { TodoRow(todo: $0) } } }.frame(maxHeight: .infinity) }
                    if let problem = today.problem { Text(problem).font(.system(size: 12, weight: .medium)) }
                    HStack(spacing: 8) { AddField(hint: "Call mom tomorrow at 5pm", add: today.add) }
                } else { Spacer(minLength: 0); Button("Connect Reminders") { today.connect(.reminder) }.buttonStyle(Pill(solid: false)) }
                if !today.calendarOK { Button("Connect Calendar") { today.connect(.event) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).opacity(0.7) }
                else if today.meetings.isEmpty, !today.remindersOK { Text("No events in the next day.").font(.system(size: 13)).opacity(0.7) }
            }
        }
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(meeting.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(meeting.start <= Date() ? "Now, until \(meeting.end.formatted(date: .omitted, time: .shortened))" : meeting.start.formatted(date: Calendar.current.isDateInToday(meeting.start) ? .omitted : .abbreviated, time: .shortened)).font(.system(size: 12)).opacity(0.7)
            }
            Spacer(minLength: 0)
            if let join = meeting.join { Button("Join call") { NSWorkspace.shared.open(join) }.buttonStyle(Pill()) }
        }
    }
}

struct TodoRow: View {
    @EnvironmentObject var today: Today
    let todo: Todo
    var late: Bool { !todo.done && (todo.due.map { todo.timed ? $0 < Date() : $0 < Calendar.current.startOfDay(for: Date()) } ?? false) }
    var body: some View {
        Button { today.toggle(todo) } label: {
            HStack(spacing: 10) {
                Image(systemName: todo.done ? "checkmark.circle.fill" : "circle").font(.system(size: 15))
                Text(todo.title).font(.system(size: 13)).strikethrough(todo.done).lineLimit(1)
                Spacer(minLength: 0)
                if let due = todo.due { Text((late ? "Late, " : "") + Self.when(due, timed: todo.timed)).font(.system(size: 12, weight: late ? .semibold : .regular)).opacity(late ? 1 : 0.7) }
            }.frame(minHeight: 28).opacity(todo.done ? 0.6 : 1)
        }.buttonStyle(Press()).accessibilityLabel("\(todo.title), \(todo.done ? "done" : "not done")")
    }
    static func when(_ d: Date, timed: Bool) -> String {
        let c = Calendar.current, time = d.formatted(date: .omitted, time: .shortened)
        let day = c.isDateInToday(d) ? "today" : c.isDateInTomorrow(d) ? "tomorrow" : c.isDateInYesterday(d) ? "yesterday" : d.formatted(.dateTime.month(.abbreviated).day())
        return timed ? (c.isDateInToday(d) ? time : "\(day), \(time)") : day
    }
}
