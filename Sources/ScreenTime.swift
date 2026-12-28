import AppKit
import SwiftUI

/// Counts how long each app is in front. Apple keeps its own Screen Time numbers private, so this is a separate count,
/// kept in one file on this Mac. Off until someone presses the button.
final class ScreenTime: ObservableObject {
    @Published private(set) var days: [String: [String: Double]] = [:] // day, then app, then seconds
    @Published private(set) var counting: Bool
    private let file: URL
    private var app: String?, since = Date(), away = false
    private var timer: Timer?, listeners: [(NotificationCenter, NSObjectProtocol)] = []
    static let ignored: Set<String> = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"], keep = 30

    static var place: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AirNotch/screentime.json") }
    init(file: URL = ScreenTime.place) {
        self.file = file
        counting = UserDefaults.standard.bool(forKey: "countScreenTime")
        days = (try? JSONDecoder().decode([String: [String: Double]].self, from: Data(contentsOf: file))) ?? [:]
    }

    /// Runs only while the widget is on the notch and counting is switched on.
    func run(_ wanted: Bool) {
        let on = wanted && counting
        guard on != (timer != nil) else { return }
        guard on else {
            flush(); app = nil; save(); timer?.invalidate(); timer = nil
            listeners.forEach { $0.0.removeObserver($0.1) }; listeners = []
            return
        }
        away = false; since = Date(); app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.flush(); self?.save() }
        t.tolerance = 10; RunLoop.main.add(t, forMode: .common); timer = t
        let work = NSWorkspace.shared.notificationCenter, mac = DistributedNotificationCenter.default()
        func hear(_ c: NotificationCenter, _ n: Notification.Name, _ run: @escaping (Notification) -> Void) { listeners.append((c, c.addObserver(forName: n, object: nil, queue: .main, using: run))) }
        hear(work, NSWorkspace.didActivateApplicationNotification) { [weak self] n in self?.front((n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier) }
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] { hear(work, n) { [weak self] _ in self?.leave(true) } }
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { hear(work, n) { [weak self] _ in self?.leave(false) } }
        hear(mac, .init("com.apple.screenIsLocked")) { [weak self] _ in self?.leave(true) }
        hear(mac, .init("com.apple.screenIsUnlocked")) { [weak self] _ in self?.leave(false) }
    }
    func count(_ on: Bool) { UserDefaults.standard.set(on, forKey: "countScreenTime"); counting = on; run(on) }
    func deleteAll() { days = [:]; since = Date(); try? FileManager.default.removeItem(at: file) }

    func front(_ id: String?, now: Date = Date()) { flush(now); app = id }
    func leave(_ gone: Bool, now: Date = Date()) { flush(now); away = gone }

    /// Adds the time since the last flush to the app in front.
    func flush(_ now: Date = Date()) {
        defer { since = now }
        // A flush comes at least once a minute, so a long gap means the Mac was asleep.
        guard let app, !away, !Self.ignored.contains(app), now > since, now.timeIntervalSince(since) < 180 else { return }
        var from = since
        while from < now { // split at midnight
            let next = min(now, Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: from))!)
            days[Self.key(from), default: [:]][app, default: 0] += next.timeIntervalSince(from)
            from = next
        }
        for old in days.keys.sorted().dropLast(Self.keep) { days[old] = nil }
    }
    func save() {
        guard !days.isEmpty else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(days).write(to: file, options: .atomic)
    }

    static func key(_ d: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    func total(_ d: Date) -> Double { days[Self.key(d)]?.values.reduce(0, +) ?? 0 }
    func top(_ d: Date) -> [(id: String, seconds: Double)] { (days[Self.key(d)] ?? [:]).map { ($0.key, $0.value) }.sorted { ($1.seconds, $0.id) < ($0.seconds, $1.id) } }
    static func name(_ id: String) -> String { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id }
    #if TESTS
    func demo(_ d: [String: [String: Double]]) { days = d; counting = true }
    func pretend(since d: Date, _ id: String) { since = d; app = id; away = false }
    #endif
}

struct ScreenTimeView: View {
    @EnvironmentObject var screenTime: ScreenTime
    @State private var sure = false
    var body: some View {
        if !screenTime.counting && screenTime.days.isEmpty {
            Message(title: "See where your time goes", detail: "Counts how long each app is in front while your screen is on. It starts from now, stays on this Mac, and you can delete it anytime.", action: "Start counting") { screenTime.count(true) }
        } else {
            let now = Date(), apps = screenTime.top(now)
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(screenTime.counting ? "Today" : "Today, paused").font(.system(size: 12)).opacity(0.7)
                    Text(span(screenTime.total(now))).font(.system(size: 34, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    week(now)
                }.frame(width: 170, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    if apps.isEmpty { Text("Nothing counted yet today.").font(.system(size: 13)).opacity(0.7).frame(maxHeight: .infinity, alignment: .top) }
                    else {
                        ScrollView(showsIndicators: false) { VStack(spacing: 9) { ForEach(apps.prefix(12), id: \.id) { AppTime(id: $0.id, seconds: $0.seconds, part: $0.seconds / max(apps[0].seconds, 1)) } } }.frame(maxHeight: .infinity)
                    }
                    HStack(spacing: 8) {
                        Button(screenTime.counting ? "Pause" : "Resume") { screenTime.count(!screenTime.counting) }.buttonStyle(Pill(solid: false))
                        Button(sure ? "Really delete it all?" : "Delete all") { if sure { screenTime.deleteAll() }; sure.toggle() }.buttonStyle(Pill(solid: false))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.onAppear { screenTime.flush() }
        }
    }
    func week(_ now: Date) -> some View {
        let days = (0..<7).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: now)! }, most = max(days.map(screenTime.total).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(days, id: \.self) { d in
                let t = screenTime.total(d), today = d == now
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(.white.opacity(today ? 1 : 0.45)).frame(height: max(3, 62 * t / most))
                    Text(d.formatted(.dateTime.weekday(.narrow))).font(.system(size: 10, weight: .medium)).opacity(today ? 1 : 0.7)
                }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide))), \(span(t))").help(span(t))
            }
        }.frame(height: 82, alignment: .bottom)
    }
}

struct AppTime: View {
    let id: String, seconds: Double, part: Double
    var body: some View {
        HStack(spacing: 9) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 24, height: 24) }
            else { RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.2)).frame(width: 24, height: 24) }
            VStack(spacing: 4) {
                HStack { Text(ScreenTime.name(id)).font(.system(size: 12, weight: .medium)).lineLimit(1); Spacer(); Text(span(seconds)).font(.system(size: 12).monospacedDigit()).opacity(0.7) }
                Bar(part: part)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(ScreenTime.name(id)), \(span(seconds))")
    }
}
