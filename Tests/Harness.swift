import AppKit
import EventKit
import SwiftUI

/// Clicks through the real panel with made-up data. It never touches Spotify, Reminders, Calendar or the real clipboard.
@MainActor extension AppDelegate {
    func runTests() {
        setlinebuf(stdout)
        let folder = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory()
        Task { @MainActor in
            logic()
            await screens(folder)
            print(failures == 0 ? "ALL PASSED (\(checks) checks)" : "\(failures) FAILED of \(checks)")
            exit(failures == 0 ? 0 : 1)
        }
    }

    func logic() {
        // Clipboard, on a private pasteboard
        let board = NSPasteboard(name: .init("notch.test")), c = Clipboard(board)
        func copy(_ s: String, mark: String? = nil, from app: String? = nil) {
            board.clearContents(); board.setString(s, forType: .string); if let mark { board.setString("", forType: .init(mark)) }; c.check(from: app)
        }
        copy("one"); copy("two"); copy("one")
        check("clipboard: newest first, no repeats", c.clips.map(\.words) == ["one", "two"])
        copy("hunter2", mark: "org.nspasteboard.ConcealedType"); copy("hunter3", from: "com.apple.Passwords"); copy("   \n")
        check("clipboard: skips passwords and blanks", c.clips.count == 2)
        c.pin(c.clips[1]); for i in 0..<70 { copy("n\(i)") }
        check("clipboard: keeps to its limit, and keeps pins", c.clips.count == Clipboard.limit && c.clips.contains { $0.words == "two" })
        check("clipboard: pins come first, search ignores case", c.matching("").first?.words == "two" && c.matching("N69").count == 1)
        let before = c.clips.count; c.copy(c.matching("two")[0]); c.check(from: nil)
        check("clipboard: copying again puts it back without a repeat", board.string(forType: .string) == "two" && c.clips.count == before)
        board.clearContents(); board.writeObjects([URL(fileURLWithPath: "/Applications") as NSURL]); c.check(from: nil)
        check("clipboard: files", c.clips[0].words == "Applications")
        let dot = NSImage(size: .init(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        board.clearContents(); board.writeObjects([dot]); c.check(from: nil); let pic = c.clips[0]; c.copy(pic)
        check("clipboard: images survive a round trip", pic.words == "Image" && NSImage(pasteboard: board) != nil)
        check("clipboard: pictures get a small preview", pic.thumb != nil)
        c.clear(); check("clipboard: clear keeps pins", c.clips.map(\.words) == ["two"])
        c.watch(false); check("clipboard: switching the tab off forgets everything", c.clips.isEmpty)

        // Reminders and calendar
        let cal = Calendar.current, now = cal.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9))!
        check("reminder: plain text has no date", Today.read("  buy milk ").title == "buy milk" && Today.read("buy milk").due == nil)
        let mom = Today.read("Call mom tomorrow at 5pm")
        check("reminder: takes the date out of the words", mom.title == "Call mom" && mom.due.map { cal.component(.hour, from: $0) == 17 && cal.isDateInTomorrow($0) } == true)
        check("reminder: only a date still has a title", Today.read("tomorrow at 5pm").title == "tomorrow at 5pm")
        check("reminder: blank is refused", Today.read("   ").title.isEmpty)
        check("join link: found in notes", Today.joinLink([nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=x thanks"])?.host == "us02web.zoom.us")
        check("join link: lookalikes refused", Today.joinLink(["https://zoom.us.evil.com/j/1", "https://notzoom.us/j/1", "http://zoom.us/j/1"]) == nil)
        let todos = [Todo(id: "a", title: "Later", due: now + 900, timed: true), Todo(id: "b", title: "Done", due: now + 60, timed: true, done: true), Todo(id: "c", title: "All day", due: now + 30, timed: false), Todo(id: "d", title: "Past", due: now - 30, timed: true)]
        let meet = Meeting(id: "m", title: "Standup", start: now + 900, end: now + 1800, join: nil)
        check("peek: meeting five minutes ahead comes first", Today.nextPeek(todos, [meet], after: now)?.peek.title == "Standup")
        check("peek: skips done, past and all-day", Today.nextPeek(todos, [], after: now)?.peek.title == "Later")
        check("reminders: soonest first, undated last", Today.sorted([Todo(id: "1", title: "z", due: nil, timed: false), Todo(id: "2", title: "a", due: now, timed: true)]).first?.id == "2")

        // Links
        for (typed, want) in [("github.com", "https://github.com"), (" https://a.co/x?y=1 ", "https://a.co/x?y=1"), ("javascript://x.y", nil), ("file:///etc/passwd", nil), ("hello", nil), ("", nil)] as [(String, String?)] { check("link: “\(typed)”", Links.web(typed)?.absoluteString == want) }

        // Lyrics
        func w(_ t: String, _ s: Double, _ e: Double) -> Word { Word(text: t, start: s, end: e) }
        let parts = LineView.split([w("Hold ", 0, 1), w("on ", 1, 2), w("(ooh ", 2, 3), w("yeah)", 3, 4), w(" now", 4, 5)])
        check("lyrics: backing vocals split off", parts.lead.map(\.text) == ["Hold ", "on ", " now"] && parts.echo.map(\.text) == ["ooh ", "yeah"])
        check("lyrics: syllables stay together", LineView.units([w("beau", 0, 1), w("ti", 1, 2), w("ful ", 2, 3), w("day", 3, 4)]).map(\.count) == [3, 1])
        check("lyrics: only long short-worded notes ripple", WordView.held(w("love ", 0, 1500)) && !WordView.held(w("love", 0, 400)) && !WordView.held(w("愛して", 0, 1500)))
        check("lyrics: letters cover the word in order", { let l = WordView.letters(w("love", 1000, 2000)); return l.count == 4 && l[0].start == 1000 && l[3].end <= 2001 && l[1].start > l[0].start }())
        let ls = [Line(text: "a", start: 1000, end: 2000), Line(text: "b", start: 3000, end: 4000)]
        check("lyrics: current line", [0, 1000, 2999, 9999].map { SyncedLyrics.index(ls, $0) } == [-1, 0, 0, 1])
        let song = UUID().uuidString; notch.nudge(song, by: 200); notch.nudge(song, by: -100); notch.delay = 150
        check("lyrics: nudge and headphone delay combine", notch.nudge(song) == 100 && notch.lead(song) == -50 && notch.lead("other") == -150)
        notch.delay = 0
        let white = NSImage(size: .init(width: 90, height: 90), flipped: false) { NSColor.white.setFill(); $0.fill(); return true }
        // White text at some opacity on the brightest background allowed. Small text needs 4.5, large text 3.
        func contrast(_ alpha: Double, on b: NSColor, field: Double = 0) -> Double {
            func mix(_ c: NSColor, _ a: Double) -> NSColor { NSColor(srgbRed: c.redComponent + (1 - c.redComponent) * a, green: c.greenComponent + (1 - c.greenComponent) * a, blue: c.blueComponent + (1 - c.blueComponent) * a, alpha: 1) }
            let back = mix(b, field); return (mix(back, alpha).luminance + 0.05) / (back.luminance + 0.05)
        }
        let cover = Music.colors(white).map { NSColor($0).usingColorSpace(.sRGB)! }
        notch.ownColor = .yellow; let own = NSColor(notch.ownColor).usingColorSpace(.sRGB)!
        check("text is readable on a white cover and a yellow background", cover.count == 9 && (cover + [own]).allSatisfy { contrast(0.7, on: $0) >= 4.5 && contrast(0.75, on: $0, field: 0.14) >= 4.5 && contrast(0.42, on: $0) >= 3 })

        // Spotify and Apple Music. The replies are real script results, just not from the real apps.
        func reply(_ s: String) -> NSAppleEventDescriptor { var e: NSDictionary?; return NSAppleScript(source: "return " + s)!.executeAndReturnError(&e) }
        let sp = Player.spotify.read(reply(#"{"playing", 12.5, "spotify:track:1", "Song", "Band", "Album", 200000, "https://a.co/x.jpg"}"#))
        check("spotify: reply is read", sp?.playing == true && sp?.ms == 12500 && sp?.track == Track(id: "spotify:track:1", title: "Song", artist: "Band", album: "Album", duration: 200_000, art: "https://a.co/x.jpg"))
        let am = Player.apple.read(reply(#"{"paused", 3, "", "Song", "Band", "Album", 199500.0, ""}"#))
        check("apple music: reply is read", am?.playing == false && am?.ms == 3000 && am?.track.id == "apple:Song|Band|Album" && am?.track.duration == 199_500)
        let blank = reply(#"{"playing", 7, "", "", "", "", 0, ""}"#)
        let fromNews = Player.apple.read(blank, news: ["Name": "Stream", "Artist": "Band", "Album": "Radio", "Total Time": 180_000])
        check("apple music: a streamed song is filled in from its announcement", fromNews?.track.title == "Stream" && fromNews?.track.duration == 180_000 && fromNews?.ms == 7000)
        check("players: nothing loaded means no song", Player.apple.read(blank) == nil && Player.spotify.read(reply("{}")) == nil)
        check("players: follow the open one, unless one is chosen", Player.pick("auto", now: .spotify, open: [.apple]) == .apple && Player.pick(nil, now: .spotify, open: [.spotify, .apple]) == .spotify && Player.pick("spotify", now: .apple, open: [.apple]) == .spotify)
        music.hear(.spotify, ["Player State": "Playing"]); music.hear(.apple, ["Player State": "Paused"]); let still = music.player
        music.hear(.apple, ["Player State": "Playing"]); check("players: starting a song in the other app switches to it, pausing doesn't", still == .spotify && music.player == .apple)
        let found = Data(#"{"results":[{"artistName":"Someone Else","collectionName":"Album","artworkUrl100":"https://x/no/100x100bb.jpg"},{"artistName":"Band","collectionName":"Hits","artworkUrl100":"https://x/b/100x100bb.jpg"},{"artistName":"Band","collectionName":"album","artworkUrl100":"https://x/c/100x100bb.jpg"}]}"#.utf8)
        check("covers: same album first, never another artist's", Music.cover(in: found, for: am!.track)?.path == "/c/600x600bb.jpg" && Music.cover(in: Data("{}".utf8), for: am!.track) == nil && Music.coverSearch(Track(id: "", title: "A&B + C", artist: "D", album: "", duration: 0, art: ""))?.query == "term=D%20A%26B%20%2B%20C&entity=song&limit=10")

        // Timer
        timer.set(500); check("timer: capped", timer.minutes == 180); timer.set(5); timer.startOrPause(); timer.startOrPause()
        check("timer: pausing keeps the time left", timer.ends == nil && (timer.left ?? 0) > 298); timer.reset()

        // Dragging
        let drag = NSPasteboard(name: .init("notch.test.drag")); lastDrag = -1
        drag.clearContents(); drag.writeObjects([URL(fileURLWithPath: "/Applications") as NSURL]); check("drag: files go to the shelf", dropTab(drag) == .shelf)
        drag.clearContents(); drag.writeObjects([URL(string: "https://a.co")! as NSURL]); check("drag: web addresses go to links", dropTab(drag) == .links)
        drag.clearContents(); drag.setString("hi", forType: .string); check("drag: text is ignored", dropTab(drag) == nil)
        lastDrag = drag.changeCount; check("drag: an old drag is ignored", dropTab(drag) == nil)
        check("shortcut: can be claimed and let go", hotkey.set(true) && hotkey.set(false))
    }

    func screens(_ folder: String) async {
        clipboard = Clipboard(NSPasteboard(name: .init("notch.test.ui")))
        setUpPanel()
        func save(_ name: String) async {
            await wait(0.35) // let the tab change finish
            let v = panel.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
        }
        // SwiftUI only describes its controls once an accessibility client asks, so act like one.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        notch.tab = .music; show(); await wait(0.6)
        let me = AXUIElementCreateApplication(getpid())
        await Task.detached { var v: CFTypeRef?; _ = AXUIElementCopyAttributeValue(me, kAXWindowsAttribute as CFString, &v) }.value
        if CommandLine.arguments.contains("--hold") { print("WINDOW \(panel.windowNumber)"); await wait(20); exit(0) }
        check("opens", notch.open && panel.isVisible); await save("quiet")
        let text = ["We hung the paper lanterns by the water", "And counted every colour in the dark", "Hold on (hold on)", "You said the night was only getting started", "So I wrote your name in sparks", "Nobody has to go home tonight"]
        let lines = text.enumerated().map { i, t -> Line in
            let s = Double(i) * 4000, parts = t.split(separator: " ").map(String.init), each = 3800 / Double(parts.count)
            return Line(text: t, start: s, end: s + 3800, words: parts.enumerated().map { j, p in Word(text: p + (j < parts.count - 1 ? " " : ""), start: s + Double(j) * each, end: s + Double(j + 1) * each) })
        }
        let art = NSImage(size: CGSize(width: 128, height: 128), flipped: false) { r in NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])!.draw(in: r, angle: 40); return true }
        music.demo(Track(id: "demo", title: "Paper Lanterns", artist: "Test Band", album: "Demo", duration: 200_000, art: ""), art, Lyrics(kind: "synced", lines: lines), at: 9000)
        await wait(1.4); await save("rich")
        await wait(1); let rich = await cpu(3); await save("rich-next")
        if CommandLine.arguments.contains("--look") { music.playing = true; await look(folder); exit(0) }
        if CommandLine.arguments.contains("--power") {
            func measure(_ what: String) async { music.jumpDemo(12000); await wait(0.8); print(what, String(format: "%.0f%%", await cpu(3))) }
            await measure("rich"); await measure("rich again")
            notch.background = .black; await measure("no moving colour"); notch.background = .glass
            notch.blurOn = false; await measure("no blur"); notch.blurOn = true
            notch.glow = 0; await measure("no glow"); notch.glow = 1; notch.richOn = false; await measure("simple"); exit(0)
        }
        notch.big = true; music.jumpDemo(9500); await wait(1.2); await save("big"); notch.big = false
        notch.richOn = false; music.jumpDemo(4500); await wait(1); let simple = await cpu(3); await save("simple"); notch.richOn = true
        print(String(format: "CPU while lyrics play: rich %.0f%%, simple %.0f%% of one core", rich, simple))
        notch.lyricsOn = false; await wait(0.6); await save("no-lyrics"); notch.lyricsOn = true

        // Every tab button, by real mouse clicks
        for tab in Tab.allCases { await press(tab.label); check("click opens \(tab.label)", notch.tab == tab) }
        await press("Clipboard"); await save("clipboard-empty")
        let board = NSPasteboard(name: .init("notch.test.ui"))
        for s in ["https://theyhatelusa.github.io/lyrics/", "Meet by the side door at 7, bring the speaker", "let total = items.reduce(0) { $0 + $1.price }"] { board.clearContents(); board.setString(s, forType: .string); clipboard.check(from: nil) }
        await wait(0.4); clipboard.pin(clipboard.clips[1]); await wait(0.3); await save("clipboard")
        await press("Copy Meet by the side door at 7, bring the speaker"); check("clicking a clip copies it", board.string(forType: .string)?.hasPrefix("Meet by") == true)
        await press("Clear"); check("Clear keeps the pin", clipboard.clips.count == 1)

        await press("Links"); await save("links-empty"); links.add(URL(fileURLWithPath: "/System/Applications/Calculator.app")); links.add(URL(fileURLWithPath: "/Applications")); await wait(0.4); await save("links")
        links.move(links.all[1], -1); check("links can be reordered", links.all[0].path == "/Applications")
        await press("Web address"); await wait(0.2); type("not a link"); await press("Add"); check("bad address is refused", links.all.count == 2)

        await press("Reminders and calendar"); await save("today-connect")
        let now = Date(); today.remindersOK = true; today.calendarOK = true
        today.meetings = [Meeting(id: "m", title: "Band practice", start: now + 2400, end: now + 6000, join: URL(string: "https://zoom.us/j/1"))]
        today.todos = [Todo(id: "1", title: "Send the invoice", due: now - 7200, timed: true), Todo(id: "2", title: "Call mom", due: now + 86400, timed: true), Todo(id: "3", title: "Return the library books", due: nil, timed: false)]
        await wait(0.4); await save("today"); today.remindersOK = false; today.calendarOK = false

        await press("Notes"); await press("Notes", field: true); type("Rehearsal moved to Friday"); await wait(0.3); await save("notes")
        check("notes save as you type", UserDefaults.standard.string(forKey: "note") == "Rehearsal moved to Friday")
        check("stays open while typing", busy)

        await press("Timer"); await press("5 min"); check("timer preset", timer.minutes == 5); await press("Start"); check("timer starts", timer.ends != nil); await wait(0.3); await save("timer")
        await press("Pause"); check("timer pauses", timer.left != nil); await press("Reset"); check("timer resets", timer.left == nil)

        await press("File shelf"); await save("shelf-empty"); shelf.add(URL(fileURLWithPath: "/System/Applications/Calculator.app")); await wait(0.3); await save("shelf")
        await press("Clear shelf"); check("shelf clears", shelf.files.isEmpty)

        // Things that used to sit under or over something else
        for look in [Background.glass, .cover] {
            notch.background = look; notch.big = false; notch.tab = .music; music.jumpDemo(17000); await wait(0.9)
            let seeks = music.seeks, size = notch.size; var opened = false
            let token = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in opened = true; (n.object as? NSMenu)?.perform(#selector(NSMenu.cancelTracking), with: nil, afterDelay: 0.05, inModes: [.eventTracking, .common]) }
            await press("Options"); await wait(0.2); NotificationCenter.default.removeObserver(token)
            check("\(look): the ••• button opens its menu", opened)
            await click(NSPoint(x: panel.frame.width / 2 + size.width / 2 - 150, y: panel.frame.height - inset - 22))
            check("\(look): clicks along the top never jump the song", music.seeks == seeks)
            await click(NSPoint(x: panel.frame.width / 2 + size.width / 2 - 200, y: panel.frame.height - inset - 105))
            check("\(look): clicking a lyric still jumps to it", music.seeks == seeks + 1)
        }
        notch.background = .glass
        for big in [false, true] {
            notch.big = big; await wait(0.5); showSettings(); await wait(0.6)
            let low = panel.frame.maxY - notch.size.height - inset, screen = panel.screen!.visibleFrame
            check("Customize is in front and fully on screen, big: \(big)", settings.isVisible && settings.level > panel.level && screen.contains(settings.frame) && (big || settings.frame.maxY <= low))
            settings.orderOut(nil)
        }
        notch.big = false

        // Showing, hiding and the keyboard
        notch.tab = .timer; notch.shows(.timer).wrappedValue = false; await wait(0.3)
        check("hiding the open tab moves to another", notch.tab != .timer && !notch.tabs.contains(.timer)); notch.shows(.timer).wrappedValue = true
        for t in Tab.allCases { notch.shows(t).wrappedValue = false }
        check("the last tab can't be hidden", notch.tabs.count == 1); for t in Tab.allCases { notch.shows(t).wrappedValue = true }
        notch.keepAwake(true); await wait(0.3); await press("Stop keeping awake"); check("keep awake turns off", notch.awake == nil)
        key(53); check("Escape closes", !notch.open); await wait(0.7); check("and the panel goes away", !panel.isVisible)
        pressedHotkey(); await wait(0.5); check("shortcut opens and holds", notch.open && staying && panel.isKeyWindow)
        notch.tab = .music; panel.makeFirstResponder(nil); key(124); check("arrow moves to the next tab", notch.tab == .links); key(123); check("and back", notch.tab == .music)
        clickedAway(); check("clicking elsewhere closes", !notch.open); await wait(0.6)
        offer(Peek(title: "Call mom", detail: "Reminder, due now", tab: .today)); await wait(0.6); check("peek drops down", notch.open && notch.peek != nil); await save("peek")
        await press("Call mom"); check("clicking the peek opens reminders", notch.peek == nil && notch.tab == .today); hide(); await wait(0.6)
        notch.peeksOn = false; offer(Peek(title: "x", detail: "", tab: .today)); check("peeks can be switched off", !notch.open)
        for _ in 0..<40 { show(); hide() }; show(); await wait(0.7); check("opening and closing fast ends up open", notch.open && panel.isVisible); hide(); await wait(0.6)
        let idle = await cpu(3); print(String(format: "CPU while closed: %.2f%%", idle)); check("closed uses almost nothing", idle < 1)
        notch.tab = .music; show(); await wait(0.7); check("lyrics come back after reopening", notch.open && notch.onScreen); await save("reopened"); hide(); await wait(0.6)

        settings.orderFrontRegardless(); await wait(0.5)
        let v = settings.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("settings.png"))
        settings.orderOut(nil)
    }

    /// Pictures of the real glass, which only the window server can draw. macOS lets an app photograph its own windows, so this shows a
    /// made-up desktop behind the notch and never the actual screen.
    func look(_ folder: String) async {
        typealias Shot = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return print("no way to take pictures") }
        let shoot = unsafeBitCast(f, to: Shot.self), box = panel.frame
        let desk = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false); desk.level = NSWindow.Level(panel.level.rawValue - 1); desk.isReleasedWhenClosed = false
        let now = Date(); today.meetings = [Meeting(id: "m", title: "Band practice", start: now + 2400, end: now + 6000, join: URL(string: "https://zoom.us/j/1"))]
        today.todos = [Todo(id: "1", title: "Send the invoice", due: now - 7200, timed: true), Todo(id: "2", title: "Call mom", due: now + 86400, timed: true)]
        for (name, view) in [("wave", AnyView(CoverBackdrop(colors: [.blue, .teal, .cyan, .mint, .blue, .teal, .indigo, .blue, .cyan], moving: false).brightness(0.1))),
                             ("page", AnyView(Text(String(repeating: "A white page full of ordinary black words to read. ", count: 90)).foregroundStyle(.black).padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)))] {
            desk.contentView = NSHostingView(rootView: view); desk.setFrame(box, display: true); desk.orderFrontRegardless(); panel.orderFrontRegardless()
            for tab in [Tab.music, .today, .timer, .shelf] {
                notch.clearGlass = tab == .shelf // the last one is the brighter glass, with music

                today.remindersOK = tab == .today; today.calendarOK = tab == .today
                notch.tab = tab == .shelf ? .music : tab; music.jumpDemo(12800); await wait(1)
                var ids: [UnsafeRawPointer?] = [panel, desk].map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
                let list = CFArrayCreate(nil, &ids, 2, nil)!
                if let image = shoot(.null, list, 0)?.takeRetainedValue() { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("look-\(name)-\(tab.rawValue).png")); print(name, tab, image.width, image.height) } else { print("no picture") }
            }
        }
    }

    // MARK: Helpers

    func check(_ what: String, _ ok: Bool) { checks += 1; print(ok ? "ok" : "FAILED:", what, String(format: "(%.1fs)", ProcessInfo.processInfo.systemUptime - began)); if !ok { failures += 1 } }
    func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    func cpu(_ s: Double) async -> Double { let a = clock(); await wait(s); return Double(clock() - a) / Double(CLOCKS_PER_SEC) / s * 100 }

    /// Finds a control by its accessibility label, so this also proves every control has one.
    func press(_ label: String, field: Bool = false) async {
        await wait(0.45)
        var found: [NSRect] = []
        func look(_ e: NSObject, _ depth: Int) {
            guard depth < 40 else { return }
            func ask(_ key: String) -> Any? { e.responds(to: NSSelectorFromString(key)) ? e.value(forKey: key) : nil }
            let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityPlaceholderValue"].compactMap { ask($0) as? String }
            let isField = ["AXTextArea", "AXTextField"].contains(ask("accessibilityRole") as? String ?? "")
            if names.contains(label) || (label == "Call mom" && names.contains { $0.hasPrefix(label) }), !field || isField, let r = ask("accessibilityFrame") as? NSRect { found.append(r) }
            (ask("accessibilityChildren") as? [NSObject] ?? []).forEach { look($0, depth + 1) }
        }
        look(panel.contentView!, 0)
        guard let r = found.last(where: { $0.width > 0 }) else { check("found “\(label)” on screen", false); return }
        let p = panel.convertPoint(fromScreen: NSPoint(x: r.midX, y: r.midY))
        await click(p)
    }
    func click(_ p: NSPoint) async {
        func event(_ type: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        NSApp.postEvent(event(.leftMouseUp), atStart: false) // text fields wait for this inside the mouse-down
        panel.sendEvent(event(.leftMouseDown))
        await wait(0.1)
    }
    func type(_ s: String) { (panel.firstResponder as? NSTextView)?.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    func key(_ code: UInt16) { _ = typed(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }
}
nonisolated(unsafe) var checks = 0, failures = 0
let began = ProcessInfo.processInfo.systemUptime

extension Music {
    func demo(_ t: Track, _ image: NSImage, _ l: Lyrics, at ms: Double) { track = t; art = image; colors = Self.colors(image); lyrics = .ready(l); playing = true; jumpDemo(ms) }
}
