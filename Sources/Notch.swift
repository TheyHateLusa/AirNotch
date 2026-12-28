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
        set { if let p = NSColor(newValue).usingColorSpace(.sRGB), // capped, so white text stays readable
                 let c = NSColor(hue: p.hueComponent, saturation: p.saturationComponent, brightness: min(p.brightnessComponent, 0.42), alpha: 1).usingColorSpace(.sRGB) { color = "\(c.redComponent),\(c.greenComponent),\(c.blueComponent)" } }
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
        ZStack(alignment: .top) {
            if notch.background == .glass { GlassBackdrop(); if inset > 0 { Color.black.frame(height: inset) } } else { Color.black }
            if notch.background == .color { notch.ownColor }
            if notch.background == .cover || notch.background == .glass, notch.tab == .music, notch.peek == nil, notch.onScreen, music.track != nil {
                CoverBackdrop(colors: music.colors, moving: notch.open && notch.richOn && !calm && music.playing)
                    .opacity(notch.background == .glass ? 0.6 : 1)
            }
            Group {
                if !notch.onScreen { Color.clear } else if let peek = notch.peek { peekView(peek) } else {
                    VStack(spacing: 10) { header; content.frame(maxWidth: .infinity, maxHeight: .infinity).id(notch.tab).transition(.asymmetric(insertion: .opacity, removal: .identity)) }
                        .padding(.horizontal, 28).padding(.top, 9).padding(.bottom, 18)
                }
            }
            .padding(.top, inset)
            .frame(width: size.width, height: size.height + inset)
            .opacity(notch.open ? 1 : 0).blur(radius: notch.open || calm ? 0 : 8)
        }
        .frame(width: notch.open ? size.width : 170, height: notch.open ? size.height + inset : 0.5, alignment: .top)
        .clipShape(NotchShape())
        .onDrop(of: [.fileURL, .url], isTargeted: nil, perform: drop)
        .animation(calm ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.8), value: notch.open)
        .animation(calm ? nil : .spring(response: 0.36, dampingFraction: 0.85), value: size)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white).environment(\.colorScheme, .dark)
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

    var header: some View {
        HStack(spacing: 2) {
            if notch.tabs.count > 1 {
                ForEach(notch.tabs, id: \.self) { tab in
                    Button { notch.tab = tab } label: { Image(systemName: tab.icon).font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 24).opacity(notch.tab == tab ? 1 : 0.6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(.white.opacity(notch.tab == tab ? 0.16 : 0))) }
                        .help(tab.label).accessibilityLabel(tab.label).accessibilityAddTraits(notch.tab == tab ? .isSelected : [])
                        .contextMenu { Button("Hide \(tab.label)") { notch.shows(tab).wrappedValue = false } }
                }
            }
            Spacer()
            if notch.awake != nil {
                Button { notch.keepAwake(false) } label: { Image(systemName: "cup.and.saucer.fill").font(.system(size: 12)).frame(width: 28, height: 24) }
                    .help("Keeping your Mac awake. Click to stop.").accessibilityLabel("Stop keeping awake")
            }
            Menu {
                Section("Show") {
                    ForEach(Tab.allCases, id: \.self) { Toggle($0.label, isOn: notch.shows($0)) }
                    Toggle("Lyrics", isOn: $notch.lyricsOn)
                }
                Toggle("Keep Mac awake", isOn: Binding(get: { notch.awake != nil }, set: notch.keepAwake))
                Divider()
                Button("Customize…") { notch.openSettings() }
                Button("Quit Notch") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 28, height: 24).contentShape(Rectangle()) }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize().opacity(0.8).accessibilityLabel("Options")
        }
        .buttonStyle(Press())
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

/// Apple's own Liquid Glass where the Mac has it (macOS 26), frosted glass before that.
/// Both are darkened so white text stays readable over a white window.
struct GlassBackdrop: View {
    var body: some View {
        if #available(macOS 26, *) { Color.black.opacity(0.5).background(Color.clear.glassEffect(.regular.tint(.black.opacity(0.45)), in: NotchShape())) }
        else { Color.black.opacity(0.5).background(.ultraThinMaterial) }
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
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(solid ? (over ? 0.85 : 1) : (over ? 0.24 : 0.14)))).opacity(configuration.isPressed ? 0.6 : 1).onHover { over = $0 }
    }
}

/// The one-line box used to add links and reminders.
struct AddField: View {
    let hint: String, add: (String) -> Bool
    @State private var typed = ""
    @State private var refused = false
    var body: some View {
        TextField(hint, text: $typed, prompt: Text(hint).foregroundStyle(.white.opacity(0.6))).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(submit)
            .padding(.horizontal, 11).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.red, lineWidth: refused ? 1.5 : 0)).onChange(of: typed) { refused = false }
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
