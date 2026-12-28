import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable { case music, timer, shelf
    var icon: String { switch self { case .music: "music.note"; case .timer: "timer"; case .shelf: "tray" } }
    var label: String { switch self { case .music: "Music"; case .timer: "Timer"; case .shelf: "File shelf" } }
}

final class Notch: ObservableObject {
    @Published var open = false
    @Published var tab = Tab.music
    @AppStorage("lyricsOn") var lyricsOn = true { willSet { objectWillChange.send() } }
    @AppStorage("timerOn") var timerOn = true { willSet { objectWillChange.send() } }
    @AppStorage("shelfOn") var shelfOn = true { willSet { objectWillChange.send() } }
    var tabs: [Tab] { Tab.allCases.filter { $0 == .music || ($0 == .timer && timerOn) || ($0 == .shelf && shelfOn) } }
    var size: CGSize {
        switch tab {
        case .music: lyricsOn ? CGSize(width: 620, height: 236) : CGSize(width: 300, height: 236)
        case .timer: CGSize(width: 356, height: 190)
        case .shelf: CGSize(width: 440, height: 190)
        }
    }
}

/// Flares into the screen edge at the top, rounded at the bottom.
struct NotchShape: Shape {
    func path(in r: CGRect) -> Path {
        let flare = min(10, r.height / 2), round = min(26, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + flare, y: r.minY + flare), control: CGPoint(x: r.minX + flare, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + flare, y: r.maxY - round))
        p.addQuadCurve(to: CGPoint(x: r.minX + flare + round, y: r.maxY), control: CGPoint(x: r.minX + flare, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - flare - round, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - flare, y: r.maxY - round), control: CGPoint(x: r.maxX - flare, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - flare, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - flare, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed ? 0.88 : 1).opacity(configuration.isPressed ? 0.7 : 1) }
}

struct RootView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    @EnvironmentObject var shelf: Shelf
    let inset: CGFloat // height of a real notch, if the screen has one

    var body: some View {
        let size = notch.size
        ZStack(alignment: .top) {
            Color.black
            if notch.tab == .music, music.track != nil {
                RadialGradient(colors: [music.tint.opacity(0.75), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
            }
            VStack(spacing: 10) {
                header
                Group {
                    switch notch.tab {
                    case .music: MusicView()
                    case .timer: TimerView()
                    case .shelf: ShelfView()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 28).padding(.top, 9 + inset).padding(.bottom, 18)
            .frame(width: size.width, height: size.height + inset)
            .opacity(notch.open ? 1 : 0).blur(radius: notch.open ? 0 : 8)
        }
        .frame(width: notch.open ? size.width : 170, height: notch.open ? size.height + inset : 0.5, alignment: .top)
        .clipShape(NotchShape())
        .onDrop(of: [.fileURL], isTargeted: nil) { items in
            guard notch.shelfOn else { return false }
            notch.tab = .shelf
            return shelf.take(items)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: notch.open)
        .animation(.spring(response: 0.36, dampingFraction: 0.85), value: size)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
    }

    var header: some View {
        HStack(spacing: 4) {
            if notch.tabs.count > 1 {
                ForEach(notch.tabs, id: \.self) { tab in
                    Button { notch.tab = tab } label: { Image(systemName: tab.icon).font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 22).opacity(notch.tab == tab ? 1 : 0.45) }
                        .help(tab.label).accessibilityLabel(tab.label)
                }
            }
            Spacer()
            Menu {
                Toggle("Lyrics", isOn: $notch.lyricsOn)
                Toggle("Timer", isOn: $notch.timerOn)
                Toggle("File shelf", isOn: $notch.shelfOn)
                Divider()
                Toggle("Open at login", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSSound.beep() }
                }))
                Button("Quit Notch") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 22) }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize().opacity(0.6).accessibilityLabel("Options")
        }
        .buttonStyle(Press())
        .onChange(of: notch.tabs) { _, tabs in if !tabs.contains(notch.tab) { notch.tab = .music } }
    }
}

// MARK: Music

struct MusicView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    var body: some View {
        if music.denied {
            Message(title: "Spotify is off limits", detail: "Allow Notch to control Spotify in System Settings, under Privacy & Security, Automation.", action: "Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
        } else if let track = music.track {
            HStack(alignment: .top, spacing: 24) {
                player(track).frame(width: notch.lyricsOn ? 196 : nil)
                if notch.lyricsOn { LyricsPane() }
            }
        } else {
            Message(title: "It’s quiet in here", detail: "Play something in Spotify.", action: "Open Spotify", run: music.openSpotify)
        }
    }

    func player(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group { if let art = music.art { Image(nsImage: art).resizable().scaledToFit() } else { Color.white.opacity(0.1) } }
                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 4))
                    .onTapGesture { music.openSpotify() }
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Text(track.artist).font(.system(size: 12)).opacity(0.65).lineLimit(1)
                }.help("\(track.title), \(track.artist)")
            }.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            Scrubber(duration: track.duration)
            HStack {
                control("backward.fill", 16, "Previous", music.back)
                Spacer()
                control(music.playing ? "pause.fill" : "play.fill", 24, music.playing ? "Pause" : "Play", music.toggle)
                Spacer()
                control("forward.fill", 16, "Next", music.next)
            }.padding(.horizontal, 22)
        }
    }
    func control(_ icon: String, _ size: CGFloat, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: icon).font(.system(size: size)).frame(width: 36, height: 32) }.buttonStyle(Press()).accessibilityLabel(label)
    }
}

struct Scrubber: View {
    @EnvironmentObject var music: Music
    let duration: Double
    @State private var drag: Double?
    @State private var over = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            let part = drag ?? (duration > 0 ? music.position(t.date) / duration : 0)
            VStack(spacing: 4) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(.white).frame(width: g.size.width * min(max(part, 0), 1))
                    }
                    .frame(height: over || drag != nil ? 7 : 4).frame(maxHeight: .infinity).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag = min(max($0.location.x / g.size.width, 0), 1) }
                        .onEnded { _ in if let drag { music.seek(drag * duration) }; drag = nil })
                }.frame(height: 10).onHover { over = $0 }.animation(.easeOut(duration: 0.15), value: over)
                HStack { Text(clock(part * duration)); Spacer(); Text(clock(duration)) }.font(.system(size: 10, weight: .medium).monospacedDigit()).opacity(0.55)
            }
        }
    }
}
func clock(_ ms: Double) -> String { let s = Int(max(0, ms) / 1000); return String(format: "%d:%02d", s / 60, s % 60) }

struct Message: View {
    let title: String, detail: String
    var action: String?
    var run: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 20, weight: .bold))
            Text(detail).font(.system(size: 13)).opacity(0.65).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action, action: run).buttonStyle(Pill()).padding(.top, 8) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
struct Pill: ButtonStyle {
    var solid = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 13).padding(.vertical, 7)
            .foregroundStyle(solid ? .black : .white).background(Capsule().fill(.white.opacity(solid ? 1 : 0.14))).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: Lyrics

struct LyricsPane: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    var body: some View {
        switch music.lyrics {
        case .loading: Message(title: "Finding lyrics…", detail: "")
        case .failed: Message(title: "Couldn’t load lyrics", detail: "The lyrics database didn’t answer.", action: "Try again", run: music.loadLyrics)
        case .ready(let l) where l.kind == "synced": SyncedLyrics(lines: l.lines)
        case .ready(let l) where l.kind == "plain":
            ScrollView(showsIndicators: false) { Text(l.lines.map { $0.text ?? "" }.joined(separator: "\n")).font(.system(size: 15, weight: .semibold)).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14) }.mask(fade)
        case .ready(let l): Message(title: l.kind == "instrumental" ? "Instrumental" : "No lyrics for this one", detail: l.kind == "instrumental" ? "No words in this one." : "It isn’t in the lyrics database yet.")
        }
    }
}
private var fade: LinearGradient { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }

struct SyncedLyrics: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    let lines: [Line]
    @State private var current = -1
    @State private var browsingUntil = Date.distantPast
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 26)
                    ForEach(lines.indices, id: \.self) { i in
                        LineView(line: lines[i], on: i == current, distance: abs(i - max(current, 0))).id(i)
                            .contentShape(Rectangle()).onTapGesture { browsingUntil = .distantPast; music.seek(lines[i].start) }
                    }
                    Color.clear.frame(height: 150)
                }
            }
            .mask(fade)
            .onReceive(tick) { _ in
                guard notch.open else { return }
                let index = (lines.lastIndex { $0.start <= music.position() + 150 }) ?? -1
                guard index != current else { return }
                let first = current == -1
                withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { current = index }
                guard Date() > browsingUntil else { return }
                withAnimation(first ? nil : .spring(response: 0.6, dampingFraction: 0.88)) { scroll.scrollTo(max(index, 0), anchor: UnitPoint(x: 0, y: 0.2)) }
            }
            .background(WheelWatcher { browsingUntil = Date().addingTimeInterval(3) })
        }
    }
}

/// Notices two-finger scrolling so the lyrics don't jump back while someone is reading ahead.
struct WheelWatcher: NSViewRepresentable {
    let moved: () -> Void
    final class Holder { var monitor: Any?; deinit { if let monitor { NSEvent.removeMonitor(monitor) } } }
    func makeCoordinator() -> Holder { Holder() }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            if view.window === e.window, view.bounds.contains(view.convert(e.locationInWindow, from: nil)) { moved() }
            return e
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct LineView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    let line: Line, on: Bool, distance: Int
    private let font = Font.system(size: 22, weight: .heavy)

    var body: some View {
        Group {
            if line.gap == true { dots }
            else if on, let words = line.words {
                TimelineView(.animation(paused: !music.playing || !notch.open)) { t in
                    let now = music.position(t.date)
                    Flow { ForEach(Array(Self.units(words).enumerated()), id: \.offset) { _, unit in HStack(spacing: 0) { ForEach(unit.indices, id: \.self) { WordView(word: unit[$0], now: now, font: font) } } } }
                }
            } else if let words = line.words {
                Flow { ForEach(Array(Self.units(words).enumerated()), id: \.offset) { _, unit in Text(unit.map(\.text).joined()).font(font) } }
            } else {
                Text(line.text ?? "").font(font).fixedSize(horizontal: false, vertical: true).shadow(color: .white.opacity(on ? 0.55 : 0), radius: 9)
            }
        }
        .opacity(on ? 1 : 0.34).scaleEffect(on ? 1 : 0.88, anchor: .leading).blur(radius: on ? 0 : min(Double(distance) * 0.5, 2))
        .padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
    }

    var dots: some View {
        TimelineView(.animation(paused: !on || !music.playing || !notch.open)) { t in
            let p = (music.position(t.date) - line.start) / max(1, line.end - line.start) * 3
            HStack(spacing: 7) { ForEach(0..<3, id: \.self) { i in Circle().frame(width: 9, height: 9).opacity(0.3 + 0.7 * min(max(p - Double(i), 0), 1)) } }
        }.frame(height: 24).opacity(on ? 1 : 0)
    }

    /// Joins syllables of one word so a line never wraps in the middle of it.
    static func units(_ words: [Word]) -> [[Word]] {
        var out: [[Word]] = [], joined = false
        for w in words {
            if joined, var last = out.last, last.reduce(0, { $0 + $1.text.count }) < 16 { last.append(w); out[out.count - 1] = last } else { out.append([w]) }
            joined = w.text.last?.isWhitespace != true
        }
        return out
    }
}

struct WordView: View {
    let word: Word, now: Double, font: Font
    var body: some View {
        let length = max(1, word.end - word.start), p = min(max((now - word.start) / length, 0), 1)
        let swell = min(max((now - word.start) / min(length, 450), 0), 1), fade = min(max(1 - max(0, now - word.end) / 550, 0), 1)
        let glow = swell * swell * (3 - 2 * swell) * fade * fade * (3 - 2 * fade) * min(max(length / 1000, 0.35), 1)
        let edge = p * 1.16 - 0.08
        Text(word.text).font(font).opacity(0.36)
            .overlay { Text(word.text).font(font).mask(LinearGradient(stops: [.init(color: .black, location: max(0, edge - 0.08)), .init(color: .clear, location: min(1, max(0.0001, edge + 0.08)))], startPoint: .leading, endPoint: .trailing)).opacity(p > 0 ? 1 : 0) }
            .shadow(color: .white.opacity(glow * 0.85), radius: 7).scaleEffect(1 + glow * 0.07, anchor: .bottom).offset(y: -glow * 1.2)
    }
}

struct Flow: Layout {
    func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0, points: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width + 5 { x = 0; y += row; row = 0 } // +5: a trailing space may hang over
            points.append(CGPoint(x: x, y: y)); x += s.width; row = max(row, s.height); widest = max(widest, x)
        }
        return (points, CGSize(width: min(widest, width), height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(b.width, subviews).points) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}

// MARK: Timer and shelf

struct TimerView: View {
    @EnvironmentObject var timer: Countdown
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    Text(timer.rang ? "Time’s up" : clock(timer.remaining.rounded(.up) * 1000)).font(.system(size: 44, weight: .bold).monospacedDigit())
                }
                Spacer()
                if timer.ends == nil, timer.left == nil, !timer.rang {
                    Stepper("Minutes", value: Binding(get: { timer.minutes }, set: { timer.set($0) }), in: 1...180).labelsHidden()
                }
            }
            HStack(spacing: 7) {
                if timer.rang { Button("Done", action: timer.reset).buttonStyle(Pill()) }
                else {
                    Button(timer.ends != nil ? "Pause" : timer.left != nil ? "Resume" : "Start", action: timer.startOrPause).buttonStyle(Pill())
                    if timer.ends != nil || timer.left != nil { Button("Reset", action: timer.reset).buttonStyle(Pill(solid: false)) }
                    else { ForEach([5, 15, 25], id: \.self) { m in Button("\(m) min") { timer.set(m) }.buttonStyle(Pill(solid: false)) } }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct ShelfView: View {
    @EnvironmentObject var shelf: Shelf
    var body: some View {
        if shelf.files.isEmpty {
            Text("Drag files up here to park them.\nDrag them back out when you need them.").font(.system(size: 14, weight: .medium)).lineSpacing(3).opacity(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) { ForEach(shelf.files, id: \.self) { FileItem(url: $0) } }.padding(.top, 6)
                }
                Button("Clear shelf") { shelf.files = [] }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).opacity(0.6).help("Takes files off the shelf. The files themselves stay where they are.")
            }
        }
    }
}
struct FileItem: View {
    @EnvironmentObject var shelf: Shelf
    let url: URL
    @State private var over = false
    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 48, height: 48)
            Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
        }
        .frame(width: 78).contentShape(Rectangle()).help(url.lastPathComponent)
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .overlay(alignment: .topTrailing) {
            if over { Button { shelf.files.removeAll { $0 == url } } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette).foregroundStyle(.black, .white) }.buttonStyle(.plain).accessibilityLabel("Take off shelf") }
        }.onHover { over = $0 }
    }
}
