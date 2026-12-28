import AppKit
import SwiftUI

final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

final class NotchPanel: NSPanel { override var canBecomeKey: Bool { true } } // borderless panels refuse typing otherwise

extension NSWindow.Level {
    static let notch = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    static let aboveNotch = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4) // or the notch hides it
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let notch = Notch(), music = Music(), timer = Countdown(), shelf = Shelf(), links = Links(), today = Today()
    var clipboard = Clipboard(), devices = Devices(), screenTime = ScreenTime(), discord = Discord()
    let monitor = Monitor()
    let panel = NotchPanel(contentRect: CGRect(x: 0, y: 0, width: Notch.maxWidth, height: Notch.maxHeight), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    lazy var settings: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environmentObject(notch).environmentObject(clipboard)))
        window.title = "Customize AirNotch"; window.level = .aboveNotch; window.setContentSize(CGSize(width: 440, height: 460)); window.styleMask = [.titled, .closable]; window.isReleasedWhenClosed = false
        return window
    }()
    lazy var hotkey = Hotkey { [weak self] in self?.pressedHotkey() }
    var opening: DispatchWorkItem?, closing: DispatchWorkItem?
    var menuOpen = false, holdUntil = Date.distantPast, monitors: [Any] = [], inset: CGFloat = 0
    var leaving: DispatchWorkItem? // when a drop-down that opened by itself should go
    var staying = false // opened from the keyboard, so the mouse being elsewhere doesn't close it

    func root(_ inset: CGFloat) -> some View {
        RootView(inset: inset).environmentObject(notch).environmentObject(music).environmentObject(timer).environmentObject(shelf)
            .environmentObject(links).environmentObject(clipboard).environmentObject(today)
            .environmentObject(devices).environmentObject(screenTime).environmentObject(discord).environmentObject(monitor)
    }

    func setUpPanel() {
        panel.level = .notch
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.becomesKeyOnlyIfNeeded = true; panel.isReleasedWhenClosed = false
        panel.contentView = Host(rootView: root(0))
        timer.onRing = { [weak self] in self?.notch.peek = nil; self?.notch.tab = .timer; self?.show(for: 8) }
        today.onDue = { [weak self] in self?.offer($0) }
        notch.openSettings = { [weak self] in self?.showSettings() }
        notch.hotkeyChanged = { [weak self] in if let self { self.notch.hotkeyTaken = !self.hotkey.set(self.notch.hotkeyOn) } }
        notch.tabsChanged = { [weak self] in self?.startTabs() }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        #if TESTS
        return runTests()
        #else
        setUpPanel()
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp, .leftMouseDown]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] e in if e.type == .leftMouseDown { self?.clickedAway() } else { self?.mouse(e) } } as Any,
                    NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] in self?.mouse($0); return $0 } as Any,
                    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] in self?.typed($0) == true ? nil : $0 } as Any]
        for (name, on) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.menuOpen = on; if !on { self?.mouse(nil) } }
        }
        for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.async { self?.mouse(nil) } }
        }
        devices.restore() // in case it crashed with the microphone muted
        music.start()
        startTabs()
        notch.hotkeyChanged()
        // Say hello once, so it's clear where the notch lives.
        if !UserDefaults.standard.bool(forKey: "greeted") { UserDefaults.standard.set(true, forKey: "greeted"); show(for: 5) }
        #endif
    }

    /// A hidden tab does no work in the background.
    private var running: Set<Tab> = []
    func startTabs() {
        let on = Set(notch.tabs)
        if on.contains(.clipboard) != running.contains(.clipboard) { clipboard.watch(on.contains(.clipboard)) }
        if on.contains(.today), !running.contains(.today) { today.start() } else if !on.contains(.today) { today.stop() }
        screenTime.run(on.contains(.screenTime))
        running = on
    }

    /// Opening the app again (from Finder or Spotlight) drops the notch down.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { show(for: 4); return false }

    func applicationWillTerminate(_ note: Notification) { devices.restore(); screenTime.run(false) }

    func showSettings() {
        notch.hotkeyChanged() // another app may have taken or freed the shortcut since
        if !settings.isVisible, let s = screen {
            // Just under the notch if there's room, otherwise as low as it goes. Either way it stays in front.
            settings.layoutIfNeeded()
            let f = settings.frame, under = s.frame.maxY - notch.size.height - inset - 14
            settings.setFrameTopLeftPoint(CGPoint(x: s.frame.midX - f.width / 2, y: max(under, s.visibleFrame.minY + f.height)))
            NSColorPanel.shared.level = .aboveNotch
        }
        show(); NSApp.activate(ignoringOtherApps: true); settings.makeKeyAndOrderFront(nil)
    }

    func offer(_ peek: Peek) {
        // Never over a film, a game or a presentation, and never in place of something already open.
        guard notch.peeksOn, notch.tabs.contains(.today), !notch.open, !NSApp.currentSystemPresentationOptions.contains(.fullScreen) else { return }
        notch.peek = peek
        show(for: 7)
    }

    // MARK: Mouse and keyboard

    var screen: NSScreen? { NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main }
    var writing: Bool { panel.isKeyWindow && panel.firstResponder is NSText }
    var busy: Bool {
        menuOpen || staying || writing || NSEvent.pressedMouseButtons != 0 || Date() < holdUntil || settings.isVisible || NSApp.windows.contains { $0 is NSOpenPanel && $0.isVisible }
    }

    func mouse(_ event: NSEvent?) {
        let p = NSEvent.mouseLocation
        if notch.open {
            let size = notch.size, f = panel.frame
            let inside = CGRect(x: f.midX - size.width / 2 - 14, y: f.maxY - size.height - inset - 14, width: size.width + 28, height: size.height + inset + 20).contains(p)
            if inside { staying = false }
            if inside || busy { closing?.cancel(); closing = nil }
            else if closing == nil { closing = later(0.3) { me in me.closing = nil; if !me.busy { me.hide() } } }
            return
        }
        guard let s = screen else { return }
        let dragging = event?.type == .leftMouseDragged
        let hit = abs(p.x - s.frame.midX) < 95 && p.y >= s.frame.maxY - (dragging ? 26 : 3)
        let drop = hit && dragging ? dropTab(NSPasteboard(name: .drag)) : nil
        guard hit, !dragging || drop != nil else { opening?.cancel(); opening = nil; return }
        if opening == nil { opening = later(0.12) { me in if let drop { me.notch.tab = drop } else { me.chooseFirstTab() }; me.show() } }
    }
    func chooseFirstTab() { if let first = notch.tabs.first(where: { $0.rawValue == notch.firstTab }) { notch.tab = first } else if !notch.tabs.contains(notch.tab) { notch.tab = notch.tabs[0] } }

    func clickedAway() { staying = false; if notch.open, !settings.isVisible { hide() } }

    func pressedHotkey() {
        if notch.open, notch.peek == nil { hide(); return }
        notch.peek = nil
        chooseFirstTab(); staying = true; notch.keys = true; show(); panel.makeKeyAndOrderFront(nil)
    }

    /// Escape closes, Command-1 to 9 picks a tab, and the arrows move between tabs when nothing is being typed.
    func typed(_ e: NSEvent) -> Bool {
        guard notch.open, e.window === panel else { return false }
        if e.keyCode == 53 { hide(); return true }
        if e.modifierFlags.contains(.command), let n = e.charactersIgnoringModifiers.flatMap(Int.init), notch.tabs.indices.contains(n - 1) { notch.tab = notch.tabs[n - 1]; return true }
        if !writing, e.keyCode == 123 || e.keyCode == 124 { notch.step(e.keyCode == 123 ? -1 : 1); return true }
        return false
    }

    /// Where the thing being dragged belongs, if anywhere.
    func dropTab(_ board: NSPasteboard) -> Tab? {
        guard board.changeCount != lastDrag else { return nil }
        let shelfOn = notch.tabs.contains(.shelf), linksOn = notch.tabs.contains(.links)
        if board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return shelfOn ? .shelf : linksOn ? .links : nil }
        return linksOn && board.canReadObject(forClasses: [NSURL.self]) ? .links : nil
    }
    lazy var lastDrag = NSPasteboard(name: .drag).changeCount // the drag pasteboard keeps old contents, so remember the ones already dealt with

    func later(_ delay: Double, _ run: @escaping (AppDelegate) -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem { [weak self] in if let self { run(self) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    // MARK: Opening and closing

    /// Drops down, stays for a while, then leaves unless the mouse is on it.
    func show(for seconds: Double) {
        leaving?.cancel()
        holdUntil = Date().addingTimeInterval(seconds); show()
        leaving = later(seconds + 0.1) { $0.mouse(nil) }
    }

    func show() {
        opening = nil; closing?.cancel(); closing = nil
        guard !notch.open, let s = screen else { return }
        if s.safeAreaInsets.top != inset { inset = s.safeAreaInsets.top; panel.contentView = Host(rootView: root(inset)) }
        let height = Notch.maxHeight + inset
        panel.setFrame(CGRect(x: s.frame.midX - Notch.maxWidth / 2, y: s.frame.maxY - height, width: Notch.maxWidth, height: height), display: true)
        panel.orderFrontRegardless()
        notch.onScreen = true
        notch.open = true
        music.watch(true)
    }

    func hide() {
        closing?.cancel(); closing = nil; leaving?.cancel(); leaving = nil; staying = false; holdUntil = .distantPast
        guard notch.open else { return }
        notch.open = false
        lastDrag = NSPasteboard(name: .drag).changeCount
        music.watch(false)
        today.closed()
        _ = later(0.45) { if !$0.notch.open { $0.panel.orderOut(nil); $0.notch.onScreen = false; $0.notch.keys = false; $0.notch.peek = nil } }
    }
}

#if TESTS
UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!) // before anything reads its settings
#endif
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
