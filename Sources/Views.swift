import SwiftUI

// MARK: Music

struct MusicView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    var body: some View {
        if music.denied {
            Message(title: "\(music.player.name) is off limits", detail: "Allow AirNotch to control \(music.player == .apple ? "Music" : "Spotify") in System Settings, under Privacy & Security, Automation.", action: "Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }.modifier(Tile())
        } else if let track = music.track {
            HStack(alignment: .top, spacing: notch.background == .glass ? 8 : 24) {
                player(track).frame(width: notch.lyricsOn ? 232 : nil).modifier(Tile(fills: !notch.lyricsOn))
                if notch.lyricsOn { LyricsPane().modifier(Tile()) }
            }
        } else {
            Message(title: "It’s quiet in here", detail: "Play something in Spotify or Apple Music.", action: "Open \(music.player.name)", run: music.openPlayer).modifier(Tile())
        }
    }

    func player(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let large = notch.big && notch.lyricsOn // the big view has room for a proper cover
            let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Group { if let art = music.art { Image(nsImage: art).resizable().scaledToFit() } else { Color.white.opacity(0.1) } }
                    .frame(width: large ? 232 : 92, height: large ? 232 : 92).clipShape(RoundedRectangle(cornerRadius: large ? 12 : 8)).frame(maxWidth: large ? .infinity : nil)
                    .onTapGesture { music.openPlayer() }.help("Open \(music.player.name)")
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.system(size: 16, weight: .bold)).lineLimit(large ? 1 : 3).minimumScaleFactor(0.8)
                    Text(track.artist).font(.system(size: 13)).opacity(0.7).lineLimit(1)
                }.help("\(track.title), \(track.artist)")
            }.frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            Scrubber(duration: track.duration)
            HStack {
                control("backward.fill", 18, "Previous", music.back)
                Spacer()
                control(music.playing ? "pause.fill" : "play.fill", 28, music.playing ? "Pause" : "Play", music.toggle)
                Spacer()
                control("forward.fill", 18, "Next", music.next)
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
                    .accessibilityElement().accessibilityLabel("Song position").accessibilityValue("\(clock(part * duration)) of \(clock(duration))")
                    .accessibilityAdjustableAction { skip($0 == .increment ? 10 : -10) }
                    .modifier(Keys(keys: [.upArrow, .downArrow], radius: 5) { skip($0 == .upArrow ? 10 : -10) }) // left and right change tabs
                HStack { Text(clock(part * duration)); Spacer(); Text(clock(duration)) }.font(.system(size: 10, weight: .medium).monospacedDigit()).opacity(0.7).accessibilityHidden(true)
            }
        }
    }
    func skip(_ seconds: Double) { music.seek(min(max(music.position() + seconds * 1000, 0), duration)) }
}
func clock(_ ms: Double) -> String { let s = Int(max(0, ms) / 1000); return String(format: "%d:%02d", s / 60, s % 60) }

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
                Button("Clear shelf") { shelf.files = [] }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).opacity(0.7).help("Takes files off the shelf. The files themselves stay where they are.")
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
        .accessibilityElement(children: .ignore).accessibilityLabel(url.lastPathComponent).accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open).accessibilityAction(named: "Take off shelf", remove)
        .modifier(Keys(keys: [.space, .return, "\u{7F}"], radius: 9) { $0 == "\u{7F}" ? remove() : open() }) // what the Delete key sends; .delete is a different code
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2, perform: open)
        .overlay(alignment: .topTrailing) { if over { RemoveButton(label: "Take off shelf", run: remove) } }.onHover { over = $0 }
    }
    func open() { NSWorkspace.shared.open(url) }
    func remove() { shelf.files.removeAll { $0 == url } }
}
