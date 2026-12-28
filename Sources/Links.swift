import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Websites, apps, folders and files that open with one click.
final class Links: ObservableObject {
    @Published var all: [URL] { didSet { UserDefaults.standard.set(all.map(\.absoluteString), forKey: "links") } }
    @Published private(set) var icons: [URL: NSImage] = [:]
    init() {
        all = (UserDefaults.standard.stringArray(forKey: "links") ?? []).compactMap(URL.init(string:))
        all.forEach(loadIcon)
    }

    /// Turns "github.com" or a full web address into a link. Anything else is refused.
    static func web(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host, host.contains(".") || host == "localhost" else { return nil }
        return url
    }
    func add(_ url: URL) {
        guard url.isFileURL || Self.web(url.absoluteString) != nil, !all.contains(url) else { return }
        all.append(url); loadIcon(url)
    }
    static func name(_ url: URL) -> String {
        if url.isFileURL { return url.deletingPathExtension().lastPathComponent }
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Asks the site itself for its icon, so no other service learns what's saved here.
    private func loadIcon(_ url: URL) {
        if url.isFileURL { icons[url] = NSWorkspace.shared.icon(forFile: url.path); return }
        Task { @MainActor in
            for path in ["/apple-touch-icon.png", "/favicon.ico"] {
                guard let place = URL(string: path, relativeTo: url),
                      let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: place, timeoutInterval: 8)),
                      (response as? HTTPURLResponse)?.statusCode == 200, let image = NSImage(data: data), image.isValid else { continue }
                icons[url] = image
                return
            }
        }
    }
}

struct LinksView: View {
    @EnvironmentObject var links: Links
    @State private var typed = ""
    @State private var refused = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if links.all.isEmpty {
                Text("Save websites, apps and folders here.\nType an address, or drag one in.").font(.system(size: 14, weight: .medium)).lineSpacing(3).opacity(0.7).frame(maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .top, spacing: 8) { ForEach(links.all, id: \.self) { LinkItem(url: $0) } }.padding(.top, 6) }.frame(maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                TextField("Web address", text: $typed).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(add)
                    .padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(.white.opacity(0.14)))
                    .overlay(Capsule().strokeBorder(.red, lineWidth: refused ? 1.5 : 0))
                    .onChange(of: typed) { refused = false }
                Button("Add", action: add).buttonStyle(Pill())
                Button("App or folder…", action: choose).buttonStyle(Pill(solid: false))
            }
        }
    }
    func add() {
        guard let url = Links.web(typed) else { refused = true; NSSound.beep(); return }
        links.add(url); typed = ""
    }
    func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true; picker.allowsMultipleSelection = true; picker.prompt = "Add"
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        picker.begin { if $0 == .OK { picker.urls.forEach(links.add) } }
    }
}

struct LinkItem: View {
    @EnvironmentObject var links: Links
    let url: URL
    @State private var over = false
    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            VStack(spacing: 5) {
                Group {
                    if let icon = links.icons[url] { Image(nsImage: icon).resizable().scaledToFit() }
                    else { Text(Links.name(url).prefix(1).uppercased()).font(.system(size: 20, weight: .bold)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.16)) }
                }.frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 9))
                Text(Links.name(url)).font(.system(size: 11)).lineLimit(1)
            }.frame(width: 76)
        }
        .buttonStyle(Press()).help(url.isFileURL ? url.path : url.absoluteString)
        .contextMenu { Button("Remove") { remove() } }
        .overlay(alignment: .topTrailing) { if over { RemoveButton(label: "Remove link", run: remove) } }.onHover { over = $0 }
    }
    func remove() { links.all.removeAll { $0 == url } }
}

struct RemoveButton: View {
    let label: String, run: () -> Void
    var body: some View {
        Button(action: run) { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).symbolRenderingMode(.palette).foregroundStyle(.black, .white) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
