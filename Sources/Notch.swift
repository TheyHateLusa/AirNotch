import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable { case music, links, clipboard, today, notes, timer, shelf
    var icon: String { switch self {
        case .music: "music.note"; case .links: "bookmark"; case .clipboard: "doc.on.clipboard"; case .today: "checklist"
        case .notes: "square.and.pencil"; case .timer: "timer"; case .shelf: "tray" } }
    var label: String { switch self {
        case .music: "Music"; case .links: "Links"; case .clipboard: "Clipboard"; case .today: "Reminders and calendar"
        case .notes: "Notes"; case .timer: "Timer"; case .shelf: "File shelf" } }
}

enum Background: String { case glass, cover, black, color }

/// A few quiet words under the top edge, such as a reminder that is due.
struct Peek: Equatable { var title: String, detail: String, tab: Tab }

final class Notch: ObservableObject {
    @Published var open = false
    @Published var onScreen = false // outlasts `open` by the closing animation; nothing is drawn or timed without it
    @Published var tab = Tab.music
    @Published var peek: Peek?
    @Published var awake: NSObjectProtocol?
    @AppStorage("lyricsOn") var lyricsOn = true { willSet { objectWillChange.send() } }
    @AppStorage("richOn") var richOn = true { willSet { objectWillChange.send() } }
    @AppStorage("big") var big = false { willSet { objectWillChange.send() } }
    @AppStorage("lyricSize") var lyricSize = 22.0 { willSet { objectWillChange.send() } }
    @AppStorage("glow") var glow = 1.0 { willSet { objectWillChange.send() } }
    @AppStorage("blurOn") var blurOn = true { willSet { objectWillChange.send() } }
    @AppStorage("background") var background = Background.glass { willSet { objectWillChange.send() } }
    @AppStorage("clearGlass") var clearGlass = false { willSet { objectWillChange.send() } }
    @AppStorage("color") var color = "0.16,0.2,0.42" { willSet { objectWillChange.send() } }
    @AppStorage("width") var width = 620.0 { willSet { objectWillChange.send() } }
    @AppStorage("firstTab") var firstTab = "last" { willSet { objectWillChange.send() } }
    @AppStorage("delay") var delay = 0.0 { willSet { objectWillChange.send() } }
    @AppStorage("peeksOn") var peeksOn = true { willSet { objectWillChange.send() } }
    @AppStorage("hotkeyOn") var hotkeyOn = true { willSet { objectWillChange.send() } didSet { hotkeyChanged() } }
    @Published private var nudges = UserDefaults.standard.dictionary(forKey: "nudges") as? [String: Double] ?? [:] { didSet { UserDefaults.standard.set(nudges, forKey: "nudges") } }
    @Published private(set) var tabs: [Tab] = Tab.allCases.filter { UserDefaults.standard.object(forKey: $0.rawValue + "On") as? Bool ?? true }
    var openSettings: () -> Void = {}
    var hotkeyChanged: () -> Void = {}
    var tabsChanged: () -> Void = {}

    func shows(_ t: Tab) -> Binding<Bool> {
        Binding(get: { self.tabs.contains(t) }, set: { on in
            guard on || self.tabs.count > 1 else { NSSound.beep(); return } // something has to be left to show
            UserDefaults.standard.set(on, forKey: t.rawValue + "On")
            self.tabs = Tab.allCases.filter { $0 == t ? on : self.tabs.contains($0) }
            if !self.tabs.contains(self.tab) { self.tab = self.tabs[0] }
            self.tabsChanged()
        })
    }
    func step(_ by: Int) { if let i = tabs.firstIndex(of: tab) { tab = tabs[(i + by + tabs.count) % tabs.count] } }

    var ownColor: Color {
        get { let c = color.split(separator: ",").compactMap { Double($0) }; return c.count == 3 ? Color(.sRGB, red: c[0], green: c[1], blue: c[2]) : .black }
        set { let c = NSColor(newValue).darkEnough; color = "\(c.redComponent),\(c.greenComponent),\(c.blueComponent)" }
    }
    func nudge(_ id: String?) -> Double { id.flatMap { nudges[$0] } ?? 0 }
    func nudge(_ id: String?, by ms: Double) { if let id { let n = nudge(id) + ms; nudges[id] = n == 0 ? nil : n } }
    /// How far ahead of the music to run the lyrics, in ms.
    func lead(_ id: String?) -> Double { nudge(id) - delay }

    func keepAwake(_ on: Bool) {
        if on, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Keep awake is on in Notch") }
        else if !on, let held = awake { ProcessInfo.processInfo.endActivity(held); awake = nil }
    }

    var textSize: Double { big ? lyricSize * 1.45 : lyricSize }
    static let maxHeight: CGFloat = 480, maxWidth: CGFloat = 900
    var size: CGSize {
        if peek != nil { return CGSize(width: 360, height: 66) }
        let s = tabSize
        return background == .glass ? CGSize(width: s.width, height: s.height + 18) : s // room for the gaps between tiles
    }
    private var tabSize: CGSize {
        switch tab {
        case .music: return !lyricsOn ? CGSize(width: 372, height: 236) : big ? CGSize(width: 860, height: 440) : CGSize(width: width, height: 236)
        case .links: return CGSize(width: 480, height: 206)
        case .clipboard: return CGSize(width: 480, height: 300)
        case .today: return CGSize(width: 480, height: 300)
        case .notes: return CGSize(width: 440, height: 260)
        case .timer: return CGSize(width: 372, height: 190)
        case .shelf: return CGSize(width: 440, height: 190)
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

struct RootView: View {
    @EnvironmentObject var notch: Notch
    @EnvironmentObject var music: Music
    @EnvironmentObject var shelf: Shelf
    @EnvironmentObject var links: Links
    @Environment(\.accessibilityReduceMotion) var calm
    let inset: CGFloat // height of a real notch, if the screen has one

    var body: some View {
        let size = notch.size
        Group { if notch.background == .glass { floating(size) } else { solid(size) } }
        .onDrop(of: [.fileURL, .url], isTargeted: nil, perform: drop)
        .animation(calm ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.8), value: notch.open)
        .animation(calm ? nil : .spring(response: 0.36, dampingFraction: 0.85), value: size)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
    }

    /// One black shape growing out of the screen edge.
    func solid(_ size: CGSize) -> some View {
        ZStack(alignment: .top) {
            Color.black
            if notch.background == .color { notch.ownColor }
            if notch.background == .cover, notch.tab == .music, notch.peek == nil, notch.onScreen, music.track != nil {
                CoverBackdrop(colors: music.colors, moving: notch.open && notch.richOn && !calm && music.playing)
            }
            Group {
                if !notch.onScreen { Color.clear } else if let peek = notch.peek { peekView(peek) } else {
                    VStack(spacing: 10) { HStack(spacing: 2) { tabs; Spacer(); extras }; content.frame(maxWidth: .infinity, maxHeight: .infinity).id(notch.tab).transition(.asymmetric(insertion: .opacity, removal: .identity)) }
                        .padding(.horizontal, 28).padding(.top, 9).padding(.bottom, 18)
                }
            }
            .padding(.top, inset)
            .frame(width: size.width, height: size.height + inset)
            .opacity(notch.open ? 1 : 0).blur(radius: notch.open || calm ? 0 : 8)
        }
        .frame(width: notch.open ? size.width : 170, height: notch.open ? size.height + inset : 0.5, alignment: .top)
        .clipShape(NotchShape())
    }

    /// Separate pieces of glass, like Control Center.
    func floating(_ size: CGSize) -> some View {
        VStack(spacing: 8) {
            if !notch.onScreen { Color.clear } else if let peek = notch.peek { peekView(peek).modifier(Tile(radius: 29, pad: 0)) } else {
                HStack(spacing: 8) {
                    if notch.tabs.count > 1 { HStack(spacing: 2) { tabs }.modifier(Tile(radius: 17, pad: 5, fills: false)) }
                    Spacer()
                    HStack(spacing: 2) { extras }.modifier(Tile(radius: 17, pad: 5, fills: false))
                }.fixedSize(horizontal: false, vertical: true)
                Group { if notch.tab == .music { content } else { content.modifier(Tile()) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).id(notch.tab).transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .padding(.top, inset + 8).padding(.horizontal, 10)
        .frame(width: size.width, height: size.height + inset)
        .scaleEffect(notch.open || calm ? 1 : 0.92, anchor: .top).offset(y: notch.open || calm ? 0 : -24).opacity(notch.open ? 1 : 0)
    }

    @ViewBuilder var content: some View {
        switch notch.tab {
        case .music: MusicView()
        case .links: LinksView()
        case .clipboard: ClipboardView()
        case .today: TodayView()
        case .notes: NotesView()
        case .timer: TimerView()
        case .shelf: ShelfView()
        }
    }

    func peekView(_ peek: Peek) -> some View {
        Button { notch.tab = peek.tab; notch.peek = nil } label: {
            HStack(spacing: 12) {
                Image(systemName: peek.tab.icon).font(.system(size: 15, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(peek.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(peek.detail).font(.system(size: 12)).opacity(0.7).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 30).frame(maxHeight: .infinity)
        }.buttonStyle(Press())
    }

    @ViewBuilder var tabs: some View {
        if notch.tabs.count > 1 {
            ForEach(notch.tabs, id: \.self) { tab in
                Button { notch.tab = tab } label: { Image(systemName: tab.icon).font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 24).opacity(notch.tab == tab ? 1 : 0.7)
                    .background(RoundedRectangle(cornerRadius: notch.background == .glass ? 12 : 7).fill(.white.opacity(notch.tab == tab ? 0.2 : 0))) }
                    .buttonStyle(Press()).help(tab.label).accessibilityLabel(tab.label).accessibilityAddTraits(notch.tab == tab ? .isSelected : [])
                    .contextMenu { Button("Hide \(tab.label)") { notch.shows(tab).wrappedValue = false } }
            }
        }
    }

    @ViewBuilder var extras: some View {
        if notch.awake != nil {
            Button { notch.keepAwake(false) } label: { Image(systemName: "cup.and.saucer.fill").font(.system(size: 12)).frame(width: 28, height: 24) }
                .buttonStyle(Press()).help("Keeping your Mac awake. Click to stop.").accessibilityLabel("Stop keeping awake")
        }
        Menu {
            Section("Show") {
                ForEach(Tab.allCases, id: \.self) { Toggle($0.label, isOn: notch.shows($0)) }
                Toggle("Lyrics", isOn: $notch.lyricsOn)
            }
            Toggle("Keep Mac awake", isOn: Binding(get: { notch.awake != nil }, set: notch.keepAwake))
            Divider()
            Button("Customize…") { notch.openSettings() }
            Button("Quit AirNotch") { NSApp.terminate(nil) }
        } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle()) }
            .menuStyle(.button).buttonStyle(Press()).menuIndicator(.hidden).fixedSize().accessibilityLabel("Options")
    }

    /// Files go to the shelf unless the links tab is showing; web addresses always become links.
    func drop(_ items: [NSItemProvider]) -> Bool {
        let toLinks = notch.tab == .links
        for item in items {
            _ = item.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    if url.isFileURL, !toLinks, notch.tabs.contains(.shelf) { shelf.add(url); notch.tab = .shelf }
                    else if notch.tabs.contains(.links) { links.add(url); notch.tab = .links }
                }
            }
        }
        return !items.isEmpty
    }
}

/// A piece of glass in the glass look, nothing in the others.
/// Apple's own Liquid Glass where the Mac has it (macOS 26), frosted before that.
struct Tile: ViewModifier {
    @EnvironmentObject var notch: Notch
    var radius: CGFloat = 24, pad: CGFloat = 14, fills = true
    func body(content: Content) -> some View {
        if notch.background == .glass {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let padded = content.padding(pad).frame(maxWidth: fills ? .infinity : nil, maxHeight: .infinity)
            Group {
                if #available(macOS 26, *) {
                    // Regular glass darkens itself over a white window, so white words stay readable. Clear glass doesn't.
                    if notch.clearGlass { padded.background(shape.fill(.black.opacity(0.12))).glassEffect(.clear, in: shape) } else { padded.glassEffect(.regular, in: shape) }
                } else { padded.background(.ultraThinMaterial, in: shape) }
            }.overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.12), .white.opacity(0.32)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1).allowsHitTesting(false))
        } else { content }
    }
}

// MARK: Shared pieces

struct Press: ButtonStyle {
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) var calm
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).brightness(over ? 0.12 : 0).scaleEffect(configuration.isPressed && !calm ? 0.9 : 1).opacity(configuration.isPressed ? 0.6 : 1).onHover { over = $0 }
    }
}

struct Pill: ButtonStyle {
    var solid = true
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(solid ? .black : .white)
            .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(solid ? (over ? 0.85 : 1) : (over ? 0.24 : 0.14)))).opacity(configuration.isPressed ? 0.6 : 1).onHover { over = $0 }
    }
}

/// The one-line box used to add links and reminders.
struct AddField: View {
    let hint: String, add: (String) -> Bool
    @State private var typed = ""
    @State private var refused = false
    var body: some View {
        TextField(hint, text: $typed, prompt: Text(hint).foregroundStyle(.white.opacity(0.75))).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(submit)
            .padding(.horizontal, 11).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.red, lineWidth: refused ? 1.5 : 0)).onChange(of: typed) { refused = false }
        Button("Add", action: submit).buttonStyle(Pill())
    }
    func submit() { if add(typed) { typed = "" } else { refused = true; NSSound.beep() } }
}

struct Message: View {
    let title: String, detail: String
    var action: String?
    var run: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 20, weight: .bold))
            Text(detail).font(.system(size: 13)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action, action: run).buttonStyle(Pill()).padding(.top, 8) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct RemoveButton: View {
    let label: String, run: () -> Void
    var body: some View {
        Button(action: run) { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette).foregroundStyle(.black, .white) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
