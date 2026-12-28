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
    func move(_ url: URL, _ by: Int) { if let i = all.firstIndex(of: url), all.indices.contains(i + by) { all.swapAt(i, i + by) } }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if links.all.isEmpty {
                Text("Save websites, apps and folders here.\nType an address, or drag one in.").font(.system(size: 14, weight: .medium)).lineSpacing(3).opacity(0.7).frame(maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .top, spacing: 8) { ForEach(links.all, id: \.self) { LinkItem(url: $0) } }.padding(.top, 6) }.frame(maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                AddField(hint: "Web address") { typed in Links.web(typed).map { links.add($0); return true } ?? false }
                Button("App or folder…", action: choose).buttonStyle(Pill(solid: false))
            }
        }
    }
    func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true; picker.allowsMultipleSelection = true; picker.prompt = "Add"
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.level = .aboveNotch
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
        .contextMenu { Button("Move left") { links.move(url, -1) }; Button("Move right") { links.move(url, 1) }; Divider(); Button("Remove") { remove() } }
        .overlay(alignment: .topTrailing) { if over { RemoveButton(label: "Remove link", run: remove) } }.onHover { over = $0 }
    }
    func remove() { links.all.removeAll { $0 == url } }
}

