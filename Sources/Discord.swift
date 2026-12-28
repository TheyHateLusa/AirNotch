import AppKit
import SwiftUI

/// Shortcuts into the Discord app. Discord doesn't let other apps read messages or run calls without its approval,
/// so this only opens the right place. It never signs in and never talks to Discord's servers.
struct Channel: Codable, Hashable { var name: String, path: String } // path is "server/channel", or "@me/chat" for a direct message

final class Discord: ObservableObject {
    @Published var channels: [Channel] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(channels), forKey: "discord") } }
    init() { channels = UserDefaults.standard.data(forKey: "discord").flatMap { try? JSONDecoder().decode([Channel].self, from: $0) } ?? [] }
    static var app: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.hnc.Discord") }

    /// The part after /channels/ in a link copied from Discord. Anything else is refused.
    static func path(_ typed: String) -> String? {
        guard let url = URL(string: typed.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https", ["discord.com", "ptb.discord.com", "canary.discord.com"].contains(url.host ?? "") else { return nil }
        let p = url.pathComponents.dropFirst()
        guard p.first == "channels", (3...4).contains(p.count) else { return nil }
        let rest = Array(p.dropFirst())
        guard rest[0] == "@me" || rest[0].allSatisfy(\.isNumber), rest.dropFirst().allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        return rest.joined(separator: "/")
    }
    static func address(_ path: String, installed: Bool) -> URL { URL(string: (installed ? "discord://-/channels/" : "https://discord.com/channels/") + path)! }
    func open(_ path: String) { NSWorkspace.shared.open(Self.address(path, installed: Self.app != nil)) }
    func add(_ link: String, _ name: String) -> Bool {
        guard let path = Self.path(link) else { return false }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        channels.removeAll { $0.path == path }
        channels.append(Channel(name: name.isEmpty ? (path.hasPrefix("@me") ? "Chat" : "Channel") + " \(channels.count + 1)" : name, path: path))
        return true
    }
    func move(_ c: Channel, _ by: Int) { if let i = channels.firstIndex(of: c), channels.indices.contains(i + by) { channels.swapAt(i, i + by) } }
}

struct DiscordView: View {
    @EnvironmentObject var discord: Discord
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button("Open messages") { discord.open("@me") }.buttonStyle(Pill())
                MicButton()
            }
            if discord.channels.isEmpty {
                Text("Keep your favorite chats and channels here.\nIn Discord, right-click one, choose Copy Link, and paste it below.").font(.system(size: 14, weight: .medium)).lineSpacing(3).opacity(0.7).frame(maxHeight: .infinity)
            } else {
                ScrollView(showsIndicators: false) { VStack(spacing: 2) { ForEach(discord.channels, id: \.self) { ChannelRow(channel: $0) } } }.frame(maxHeight: .infinity)
            }
            HStack(spacing: 8) {
                Field(hint: "Name", text: $name).frame(width: 120)
                AddField(hint: "Discord link") { link in guard discord.add(link, name) else { return false }; name = ""; return true }
            }
        }
    }
}

struct ChannelRow: View {
    @EnvironmentObject var discord: Discord
    let channel: Channel
    @State private var over = false
    var body: some View {
        Button { discord.open(channel.path) } label: {
            DeviceRow(icon: channel.path.hasPrefix("@me") ? "person.fill" : "number", name: channel.name) { EmptyView() }.padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(over ? 0.12 : 0)))
        }.buttonStyle(Press()).accessibilityLabel("Open \(channel.name)")
            .contextMenu { Button("Move up") { discord.move(channel, -1) }; Button("Move down") { discord.move(channel, 1) }; Divider(); Button("Remove") { remove() } }
            .overlay(alignment: .trailing) { if over { RemoveButton(label: "Remove \(channel.name)", run: remove).padding(.trailing, 8) } }.onHover { over = $0 }
    }
    func remove() { discord.channels.removeAll { $0 == channel } }
}
