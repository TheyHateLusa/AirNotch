import AppKit
import SwiftUI

final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

final class NotchPanel: NSPanel { override var canBecomeKey: Bool { true } } // borderless panels refuse typing otherwise

final class AppDelegate: NSObject, NSApplicationDelegate {
    let notch = Notch(), music = Music(), timer = Countdown(), shelf = Shelf(), links = Links()
    let panel = NotchPanel(contentRect: CGRect(x: 0, y: 0, width: 820, height: 300), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    lazy var settings: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environmentObject(notch)))
        window.title = "Customize Notch"; window.styleMask = [.titled, .closable]; window.isReleasedWhenClosed = false
        return window
    }()
    var opening: DispatchWorkItem?, closing: DispatchWorkItem?
    var menuOpen = false, holdUntil = Date.distantPast, monitors: [Any] = [], inset: CGFloat = 0

    func root(_ inset: CGFloat) -> some View { RootView(inset: inset).environmentObject(notch).environmentObject(music).environmentObject(timer).environmentObject(shelf).environmentObject(links) }

    func applicationDidFinishLaunching(_ note: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshots") { return snapshots(CommandLine.arguments[i + 1]) }
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = true; panel.isReleasedWhenClosed = false
        panel.contentView = Host(rootView: root(0))
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] in self?.mouse($0) } as Any,
                    NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] in self?.mouse($0); return $0 } as Any]
        for (name, on) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.menuOpen = on; if !on { self?.mouse(nil) } }
        }
        timer.onRing = { [weak self] in
            guard let self else { return }
            self.notch.tab = .timer; self.holdUntil = Date().addingTimeInterval(8); self.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.1) { self.mouse(nil) }
        }
        // The notch stays down while settings are open, so changes show as they're made.
        notch.openSettings = { [weak self] in
            guard let self else { return }
            if !self.settings.isVisible, let s = self.screen { self.settings.setFrameTopLeftPoint(CGPoint(x: s.frame.midX - 210, y: s.frame.maxY - 290 - self.inset)) }
            self.show(); NSApp.activate(ignoringOtherApps: true); self.settings.makeKeyAndOrderFront(nil)
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.async { self?.mouse(nil) } }
        music.start()
        // Say hello once, so it's clear where the notch lives.
        if !UserDefaults.standard.bool(forKey: "greeted") {
            UserDefaults.standard.set(true, forKey: "greeted")
            holdUntil = Date().addingTimeInterval(5); show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.1) { self.mouse(nil) }
        }
    }

    /// Opening the app again (from Finder or Spotlight) drops the notch down.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        holdUntil = Date().addingTimeInterval(4); show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { self.mouse(nil) }
        return false
    }

    var screen: NSScreen? { NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main }

    func mouse(_ event: NSEvent?) {
        let p = NSEvent.mouseLocation
        if notch.open {
            let size = notch.size, f = panel.frame
            let zone = CGRect(x: f.midX - size.width / 2 - 14, y: f.maxY - size.height - inset - 14, width: size.width + 28, height: size.height + inset + 20)
            let pressing = NSEvent.pressedMouseButtons != 0
            if zone.contains(p) || menuOpen || pressing || Date() < holdUntil || settings.isVisible || NSApp.modalWindow != nil || NSApp.windows.contains { $0 is NSOpenPanel && $0.isVisible } { closing?.cancel(); closing = nil }
            else if closing == nil { closing = later(0.3) { $0.hide() } }
            return
        }
        guard let s = screen else { return }
        let dragging = event?.type == .leftMouseDragged
        let hit = abs(p.x - s.frame.midX) < 95 && p.y >= s.frame.maxY - (dragging ? 26 : 3)
        let drop = hit && dragging ? dropTab : nil
        guard hit, !dragging || drop != nil else { opening?.cancel(); opening = nil; return }
        if opening == nil { opening = later(0.12) { me in
            me.notch.tab = drop ?? me.notch.tabs.first { $0.rawValue == me.notch.firstTab } ?? me.notch.tab
            me.show()
        } }
    }

    /// Where the thing being dragged belongs, if anywhere.
    var dropTab: Tab? {
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != lastDrag else { return nil }
        if board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return notch.shelfOn ? .shelf : notch.linksOn ? .links : nil }
        return notch.linksOn && board.canReadObject(forClasses: [NSURL.self]) ? .links : nil
    }
    var lastDrag = -1 // the drag pasteboard keeps old contents, so remember which drag we've already seen end

    func later(_ delay: Double, _ run: @escaping (AppDelegate) -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem { [weak self] in if let self { run(self) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    func show() {
        opening = nil; closing?.cancel(); closing = nil
        guard !notch.open, let s = screen else { return }
        if s.safeAreaInsets.top != inset { inset = s.safeAreaInsets.top; panel.contentView = Host(rootView: root(inset)) }
        let height = 300 + inset
        panel.setFrame(CGRect(x: s.frame.midX - 410, y: s.frame.maxY - height, width: 820, height: height), display: true)
        panel.orderFrontRegardless()
        music.watch(true)
        DispatchQueue.main.async { self.notch.open = true }
    }

    func hide() {
        closing = nil
        guard notch.open else { return }
        notch.open = false
        lastDrag = NSPasteboard(name: .drag).changeCount
        music.watch(false)
        _ = later(0.45) { if !$0.notch.open { $0.panel.orderOut(nil) } }
    }

    /// Draws each tab with made-up data to image files, for checking the design without Spotify.
    func snapshots(_ folder: String) {
        let bundle = Bundle.main.bundleIdentifier!, mine = UserDefaults.standard.persistentDomain(forName: bundle) ?? [:] // put back afterwards
        let text = ["We hung the paper lanterns by the water", "And counted every colour in the dark", "You said the night was only getting started", "So I wrote your name in sparks"]
        let lines = text.enumerated().map { i, t -> Line in
            let s = Double(i) * 4000, parts = t.split(separator: " ").map(String.init)
            return Line(text: t, start: s, end: s + 3800, words: parts.enumerated().map { j, w in Word(text: w + (j < parts.count - 1 ? " " : ""), start: s + Double(j) * 500, end: s + Double(j + 1) * 500) })
        }
        let art = NSImage(size: CGSize(width: 128, height: 128), flipped: false) { r in NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])!.draw(in: r, angle: 40); return true }
        let window = NSWindow(contentRect: CGRect(x: -3000, y: -3000, width: 820, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = NSColor(white: 0.75, alpha: 1)
        let host = Host(rootView: root(0)); window.contentView = host; window.orderFrontRegardless()
        var view: NSView = host
        func save(_ name: String) {
            let host = view
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!; host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        notch.open = true
        var at = 0.8
        func step(_ name: String, _ setup: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { setup(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { save(name) } }
            at += 1.4
        }
        step("quiet") {}
        step("music") { self.music.demo(Track(id: "demo", title: "Paper Lanterns", artist: "Test Band", album: "Demo", duration: 200_000, art: ""), art, Lyrics(kind: "synced", lines: lines), at: 4600) }
        step("custom") { self.notch.lyricSize = 30; self.notch.background = .color; self.notch.width = 780 }
        step("next") {}
        step("links") { self.notch.tab = .links; ["https://github.com", "https://www.youtube.com", "file:///System/Applications/Calculator.app"].forEach { self.links.add(URL(string: $0)!) } }
        step("timer") { self.notch.tab = .timer }
        step("shelf") { self.notch.tab = .shelf }
        step("settings") { self.settings.setFrameOrigin(CGPoint(x: -3000, y: -3000)); self.settings.orderFrontRegardless(); view = self.settings.contentView! }
        DispatchQueue.main.asyncAfter(deadline: .now() + at + 1.5) { UserDefaults.standard.setPersistentDomain(mine, forName: bundle); NSApp.terminate(nil) }
    }
}

extension Music {
    func demo(_ t: Track, _ image: NSImage, _ l: Lyrics, at ms: Double) { track = t; art = image; tint = Color(hue: 0.93, saturation: 0.7, brightness: 0.45); lyrics = .ready(l); playing = true; jumpDemo(ms) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
