import AppKit
import SwiftUI

final class Countdown: ObservableObject {
    @Published var minutes = 25
    @Published var ends: Date?
    @Published var left: TimeInterval?   // set while paused
    @Published var rang = false
    var onRing: () -> Void = {}
    private(set) var alarm: Timer?
    init() { NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.setAlarm() } }

    var remaining: TimeInterval { ends.map { max(0, $0.timeIntervalSinceNow) } ?? left ?? TimeInterval(minutes * 60) }
    func set(_ m: Int) { reset(); minutes = max(1, min(m, 180)) }
    func startOrPause() {
        rang = false
        if ends != nil { left = remaining; ends = nil; alarm?.invalidate(); return }
        ends = Date().addingTimeInterval(remaining); left = nil
        setAlarm()
    }
    /// Again on waking, because the alarm stands still while the Mac sleeps.
    private func setAlarm() {
        alarm?.invalidate()
        guard ends != nil else { return }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in self?.ring() }
        RunLoop.main.add(timer, forMode: .common)
        alarm = timer
    }
    func reset() { alarm?.invalidate(); ends = nil; left = nil; rang = false }
    private func ring() { ends = nil; left = nil; rang = true; NSSound(named: "Glass")?.play(); onRing() }
}

/// Remembers where files are. It never moves, copies or deletes them.
final class Shelf: ObservableObject {
    @Published var files: [URL] { didSet { UserDefaults.standard.set(files.map(\.path), forKey: "shelf") } }
    init() { files = (UserDefaults.standard.stringArray(forKey: "shelf") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
    func add(_ url: URL) { if !files.contains(url) { files.append(url) } }
}

struct NotesView: View {
    @AppStorage("note") private var note = ""
    var body: some View {
        TextEditor(text: $note).font(.system(size: 14)).lineSpacing(3).scrollContentBackground(.hidden).accessibilityLabel("Notes")
            .overlay(alignment: .topLeading) { if note.isEmpty { Text("Jot something down. It saves as you type.").font(.system(size: 14)).opacity(0.7).padding(.leading, 5).allowsHitTesting(false) } }
    }
}
