import SwiftUI

struct LyricsPane: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    @State private var over = false
    var body: some View {
        switch music.lyrics {
        case .loading: Message(title: "Finding lyrics…", detail: "")
        case .failed: Message(title: "Couldn’t load lyrics", detail: "The lyrics database didn’t answer.", action: "Try again", run: music.loadLyrics)
        case .ready(let l) where l.kind == "synced":
            SyncedLyrics(lines: l.lines).id("\(music.track?.id ?? "") \(l.lines.count)") // it keeps one height per line
               .overlay(alignment: .bottomTrailing) { if over { tools(timed: true) } }.onHover { over = $0 }
        case .ready(let l) where l.kind == "plain":
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("These aren’t timed, so scroll along yourself.").font(.system(size: 12)).opacity(0.7)
                    Text(l.lines.map { $0.text ?? "" }.joined(separator: "\n")).font(.system(size: notch.textSize * 0.7, weight: .semibold)).lineSpacing(5)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
            }.mask(fade).overlay(alignment: .bottomTrailing) { if over { tools(timed: false) } }.onHover { over = $0 }
        case .ready(let l): Message(title: l.kind == "instrumental" ? "Instrumental" : "No lyrics for this one", detail: l.kind == "instrumental" ? "No words in this one." : "It isn’t in the lyrics database yet.")
        }
    }

    func tools(timed: Bool) -> some View {
        let id = music.track?.id
        return HStack(spacing: 8) {
            if timed {
                Button("Later") { notch.nudge(id, by: -100) }.help("The lyrics are ahead of the singing")
                Text(String(format: "%+.1f s", notch.nudge(id) / 1000)).monospacedDigit().opacity(0.7)
                Button("Earlier") { notch.nudge(id, by: 100) }.help("The lyrics are behind the singing")
            }
            Button { notch.big.toggle() } label: { Image(systemName: notch.big ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
                .help(notch.big ? "Smaller" : "Bigger").accessibilityLabel(notch.big ? "Make lyrics smaller" : "Make lyrics bigger")
        }
        .font(.system(size: 11, weight: .semibold)).buttonStyle(Press())
        .padding(.horizontal, 11).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.85)))
    }
}

private var fade: LinearGradient { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }

struct SyncedLyrics: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    @Environment(\.accessibilityReduceMotion) var calm
    let lines: [Line]
    @State private var heights: [CGFloat]
    @State private var current = -1
    @State private var browse: CGFloat = 0
    @State private var browsingUntil = Date.distantPast
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    init(lines: [Line]) { self.lines = lines; _heights = State(initialValue: Array(repeating: 40, count: lines.count)) }

    var body: some View {
        let tops = heights.reduce(into: [CGFloat(0)]) { $0.append($0.last! + $1) }
        let at = max(current, 0), rich = notch.richOn && !calm
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(lines.indices, id: \.self) { i in
                    LineView(line: lines[i], on: i == current, distance: browse != 0 ? 0 : min(abs(i - at), 7), size: notch.textSize, rich: notch.richOn, glow: notch.richOn ? notch.glow : 0, blur: rich && notch.blurOn, awake: notch.open)
                        .accessibilityAddTraits(.isButton).accessibilityAction { jump(i) }.accessibilityHidden(lines[i].gap == true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[i] = $0 }
                        .offset(y: tops[i] - tops[at] + g.size.height * 0.17 - browse)
                        // Each line sets off a beat after the one above it.
                        .animation(rich ? .spring(response: 0.6, dampingFraction: 0.84).delay(Double(max(0, min(i - at, 7))) * 0.045) : calm ? nil : .easeOut(duration: 0.25), value: current)
                }
            }
            .allowsHitTesting(false) // lines scrolled out of sight would still catch clicks meant for the buttons above
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .contentShape(Rectangle()).onTapGesture { p in
                let y = p.y - (g.size.height * 0.17 - browse - tops[at])
                if let i = lines.indices.last(where: { tops[$0] <= y }), y < tops[lines.count] { jump(i) }
            }
            .padding(.horizontal, 12)
            .background(WheelWatcher { dy in
                browsingUntil = Date().addingTimeInterval(3)
                browse = min(max(browse - dy, -tops[at]), tops[lines.count] - tops[at] - 30)
            })
        }
        .mask(fade.padding(.horizontal, -12)).padding(.trailing, 12)
        .onReceive(tick) { now in
            guard notch.open else { return }
            if browse != 0, now > browsingUntil { withAnimation(.spring(response: 0.6, dampingFraction: 0.86)) { browse = 0 } }
            let index = Self.index(lines, music.position() + notch.lead(music.track?.id) + 120)
            guard index != current else { return }
            if browse != 0 { browse -= tops[max(index, 0)] - tops[at] } // hold still while someone reads ahead
            if current == -1 { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { current = index } } else { current = index }
        }
    }
    func jump(_ i: Int) { browse = 0; music.seek(lines[i].start) }
    static func index(_ lines: [Line], _ ms: Double) -> Int { lines.lastIndex { $0.start <= ms } ?? -1 }
}

struct WheelWatcher: NSViewRepresentable {
    let moved: (CGFloat) -> Void
    final class Watcher: NSView {
        var moved: (CGFloat) -> Void = { _ in }
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                guard let self, e.window === self.window, self.bounds.contains(self.convert(e.locationInWindow, from: nil)) else { return e }
                self.moved(e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 12)
                return e
            }
        }
    }
    func makeNSView(context: Context) -> Watcher { let v = Watcher(); v.moved = moved; return v }
    func updateNSView(_ view: Watcher, context: Context) { view.moved = moved }
}

struct LineView: View {
    let line: Line, on: Bool, distance: Int, size: Double, rich: Bool, glow: Double, blur: Bool, awake: Bool

    var body: some View {
        Group {
            if line.gap == true { Dots(line: line, on: on && awake) }
            else if let words = line.words {
                let (lead, echo) = Self.split(words)
                VStack(alignment: .leading, spacing: 2) {
                    if !lead.isEmpty { run(lead, size) }
                    if !echo.isEmpty { run(echo, size * 0.68) }
                }
            } else {
                Text(line.text ?? "").font(.system(size: size, weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .white.opacity(on ? min(0.5 * glow, 1) : 0), radius: size * 0.4)
            }
        }
        .opacity(on ? 1 : distance > 6 ? 0 : 0.42)
        .scaleEffect(on || !rich ? 1 : 0.9, anchor: .leading).blur(radius: on || !blur ? 0 : min(Double(distance) * 0.55, 2.4))
        .padding(.vertical, size * 0.27).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(line.text ?? "")
    }

    @ViewBuilder func run(_ words: [Word], _ size: Double) -> some View {
        if on, rich { SungWords(units: Self.units(words), size: size, glow: glow, awake: awake) }
        else { Flow { ForEach(Array(Self.units(words).enumerated()), id: \.offset) { _, unit in Text(unit.map(\.text).joined()).font(.system(size: size, weight: .heavy)) } } }
    }

    /// Backing vocals come in parentheses. They get their own smaller line, like on a karaoke screen.
    static func split(_ words: [Word]) -> (lead: [Word], echo: [Word]) {
        var lead: [Word] = [], echo: [Word] = [], inside = false
        for var w in words {
            if w.text.contains("(") { inside = true }
            let ends = w.text.contains(")")
            if inside { w.text = w.text.filter { $0 != "(" && $0 != ")" }; if !w.text.trimmingCharacters(in: .whitespaces).isEmpty { echo.append(w) } } else { lead.append(w) }
            if ends { inside = false }
        }
        return (lead, echo)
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

struct Dots: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    let line: Line, on: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !on || !music.playing)) { t in
            let now = music.position(t.date) + notch.lead(music.track?.id), p = (now - line.start) / max(1, line.end - line.start) * 3
            HStack(spacing: 7) { ForEach(0..<3, id: \.self) { i in Circle().frame(width: 10, height: 10).opacity(0.3 + 0.7 * min(max(p - Double(i), 0), 1)) } }
                .scaleEffect(notch.richOn ? 1 + 0.09 * sin(now / 640) : 1)
        }.frame(height: 26).opacity(on ? 1 : 0)
    }
}

/// The line being sung. The only part that redraws every frame.
struct SungWords: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    let units: [[Word]], size: Double, glow: Double, awake: Bool
    var body: some View {
        TimelineView(.animation(paused: !music.playing || !awake)) { t in
            let now = music.position(t.date) + notch.lead(music.track?.id)
            Flow {
                ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
                    HStack(spacing: 0) { ForEach(unit.indices, id: \.self) { i in
                        // Words that are finished or still to come get the same clock every frame, so they aren't redrawn.
                        WordView(word: unit[i], now: min(max(now, unit[i].start - 201), unit[i].end + 901), size: size, glow: glow).equatable()
                    } }
                }
            }
        }
    }
}

struct WordView: View, Equatable {
    let word: Word, now: Double, size: Double, glow: Double
    var body: some View {
        if Self.held(word), now > word.start - 200, now < word.end + 900 {
            HStack(spacing: 0) { ForEach(Array(Self.letters(word).enumerated()), id: \.offset) { _, l in Piece(word: l, now: now, size: size, strength: glow, swell: 1) } }
        } else { Piece(word: word, now: now, size: size, strength: glow, swell: min(max((word.end - word.start) / 1000, 0.3), 0.7)) }
    }
    /// Long notes ripple through the word one letter at a time.
    static func held(_ w: Word) -> Bool { let n = w.text.trimmingCharacters(in: .whitespaces).count; return w.end - w.start >= 900 && (2...10).contains(n) && w.text.unicodeScalars.allSatisfy { $0.value < 0x250 || $0.value == 0x2019 } }
    static func letters(_ w: Word) -> [Word] {
        let chars = Array(w.text), step = (w.end - w.start) / Double(chars.count + 1)
        return chars.enumerated().map { Word(text: String($1), start: w.start + step * Double($0), end: w.start + step * Double($0 + 2)) }
    }
}

struct Piece: View {
    let word: Word, now: Double, size: Double, strength: Double, swell: Double
    static func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
    var body: some View {
        let length = max(1, word.end - word.start), p = min(max((now - word.start) / length, 0), 1)
        let bloom = Self.ease((now - word.start) / min(length, 450)) * Self.ease(1 - (now - word.end) / 650) * swell
        let edge = p * 1.3 - 0.15, font = Font.system(size: size, weight: .heavy)
        Text(word.text).font(font).opacity(0.42)
            .overlay { if p > 0 { Text(word.text).font(font).mask(LinearGradient(stops: [.init(color: .black, location: min(max(edge - 0.15, 0), 0.999)), .init(color: .clear, location: min(max(edge + 0.15, 0.001), 1))], startPoint: .leading, endPoint: .trailing).opacity(p < 1 ? 1 : 0).overlay(p < 1 ? Color.clear : .black)) } }
            .shadow(color: .white.opacity(min(bloom * 0.9 * strength, 1)), radius: size * 0.3)
            .scaleEffect(1 + bloom * 0.09, anchor: .bottom).offset(y: -size * 0.055 * Self.ease(p)) // sung words stay slightly raised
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

/// The cover's own colours, laid out the way they sit on the cover and drifting slowly.
struct CoverBackdrop: View {
    let colors: [Color], moving: Bool
    /// Corners stay put; the middles wander.
    static func points(_ s: Double) -> [SIMD2<Float>] {
        func w(_ speed: Double, _ phase: Double) -> Float { 0.5 + Float(sin(s * speed + phase)) * 0.16 }
        return [[0, 0], [w(0.31, 0), 0], [1, 0], [0, w(0.27, 2)], [w(0.43, 1), w(0.37, 4)], [1, w(0.33, 5)], [0, 1], [w(0.29, 3), 1], [1, 1]]
    }
    var body: some View {
        Group {
            if #available(macOS 15, *), colors.count == 9 {
                TimelineView(.animation(minimumInterval: 1 / 15, paused: !moving)) { t in
                    MeshGradient(width: 3, height: 3, points: Self.points(t.date.timeIntervalSinceReferenceDate), colors: colors)
                }
            } else { LinearGradient(colors: colors.count == 9 ? [colors[0], colors[4], colors[8]] : [.black], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
        .animation(.easeInOut(duration: 1.2), value: colors)
        .overlay(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.35), location: 0.3), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)) // grows out of the black notch
    }
}
