import AppKit
import SwiftUI

struct Track: Equatable { var id, title, artist, album: String; var duration: Double; var art: String }

enum Player: String, CaseIterable {
    case spotify, apple
    var name: String { self == .spotify ? "Spotify" : "Apple Music" }
    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    /// What the app announces to the whole Mac when a song starts, stops or changes.
    var news: Notification.Name { .init(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo") }
    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    /// Milliseconds for Spotify, seconds for Apple Music. Apple Music can't describe some streamed songs, so that part may come back empty.
    var question: String {
        self == .spotify ? """
        if player state is stopped then return {}
        set t to current track
        return {player state as string, player position, id of t, name of t, artist of t, album of t, duration of t, artwork url of t}
        """ : """
        if player state is stopped then return {}
        set s to "paused"
        if player state is playing then set s to "playing"
        set p to 0
        try
            set p to (player position) + 0
        end try
        try
            set t to current track
            return {s, p, "", name of t, artist of t, album of t, (duration of t) * 1000, ""}
        end try
        return {s, p, "", "", "", "", 0, ""}
        """
    }

    struct Answer { var track: Track, playing: Bool, ms: Double }
    /// Nil when nothing is loaded. `news` is the app's last announcement, used when the answer has no song in it.
    func read(_ reply: NSAppleEventDescriptor, news: [AnyHashable: Any] = [:]) -> Answer? {
        guard reply.numberOfItems == 8 else { return nil }
        func text(_ i: Int) -> String { reply.atIndex(i)?.stringValue ?? "" }
        var t = Track(id: text(3), title: text(4), artist: text(5), album: text(6), duration: reply.atIndex(7)?.doubleValue ?? 0, art: text(8))
        if self == .apple {
            if t.title.isEmpty {
                t.title = news["Name"] as? String ?? ""; t.artist = news["Artist"] as? String ?? ""; t.album = news["Album"] as? String ?? ""
                t.duration = (news["Total Time"] as? NSNumber)?.doubleValue ?? 0
            }
            guard !t.title.isEmpty else { return nil }
            t.id = "apple:" + [t.title, t.artist, t.album].joined(separator: "|")
        }
        return Answer(track: t, playing: text(1) == "playing", ms: (reply.atIndex(2)?.doubleValue ?? 0) * 1000)
    }

    /// The app to follow: the one that's chosen, or else the current one unless only the other is open.
    static func pick(_ chosen: String?, now: Player, open: Set<Player>) -> Player {
        if let p = chosen.flatMap(Player.init) { return p }
        return open.contains(now) ? now : open.first ?? now
    }
}

/// Talks to the Spotify or Apple Music app through the scripting commands they ship with. Never launches either by itself.
final class Music: ObservableObject {
    enum LyricsState: Equatable { case loading, ready(Lyrics), failed }
    @Published var track: Track?
    @Published var playing = false
    @Published var art: NSImage?
    @Published var colors: [Color] = []
    @Published var lyrics = LyricsState.loading
    @Published var denied = false
    @Published private(set) var clock = (ms: 0.0, at: Date())

    @Published private(set) var player = Player(rawValue: UserDefaults.standard.string(forKey: "lastPlayer") ?? "") ?? (Player.spotify.url != nil ? .spotify : .apple) {
        didSet { if player != oldValue { UserDefaults.standard.set(player.rawValue, forKey: "lastPlayer"); denied = false; ignoreUntil = .distantPast } }
    }
    private var heard: [AnyHashable: Any] = [:] // Apple Music's last announcement
    private let queue = DispatchQueue(label: "player-scripts")
    private let finder = LyricsFinder()
    private var poll: Timer?
    private var asking = false // one question at a time, or they pile up behind macOS's permission prompt
    private var ignoreUntil = Date.distantPast
    private var chosen: String? { UserDefaults.standard.string(forKey: "player") }
    private var open: Set<Player> { Set(Player.allCases.filter(\.running)) }

    func position(_ now: Date = Date()) -> Double {
        let ms = clock.ms + (playing ? now.timeIntervalSince(clock.at) * 1000 : 0)
        return min(max(ms, 0), track?.duration ?? ms)
    }

    func start() {
        for p in Player.allCases {
            DistributedNotificationCenter.default().addObserver(forName: p.news, object: nil, queue: .main) { [weak self] note in self?.hear(p, note.userInfo ?? [:]) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let self, (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == self.player.bundleID { self.clear(); self.refresh() }
        }
        refresh()
    }

    /// Follows whichever app starts playing.
    func hear(_ p: Player, _ news: [AnyHashable: Any]) {
        if p == .apple { heard = news }
        if p != player, Player.pick(chosen, now: p, open: [p]) == p, news["Player State"] as? String == "Playing" { player = p; asking = false }
        if p == player { refresh() }
    }

    /// Only checks repeatedly while the notch is open; otherwise the player tells us when something changes.
    func watch(_ on: Bool) {
        poll?.invalidate(); poll = nil
        guard on else { return }
        refresh()
        lookElsewhere()
        poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func clear() { track = nil; playing = false; art = nil }

    private func script(_ body: String, to p: Player, then: @escaping (NSAppleEventDescriptor?, _ refused: Bool) -> Void) {
        #if !TESTS // tests must never reach the real players
        queue.async {
            guard p.running else { return DispatchQueue.main.async { then(nil, false) } } // or the script would launch it
            var error: NSDictionary?
            let source = "with timeout of 4 seconds\ntell application id \"\(p.bundleID)\"\n\(body)\nend tell\nend timeout"
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { then(error == nil ? result : nil, code == -1743) }
        }
        #endif
    }

    func refresh() {
        #if TESTS
        return
        #endif
        let p = Player.pick(chosen, now: player, open: open)
        if p != player { player = p; asking = false }
        guard p.running else { clear(); return }
        guard !asking else { return }
        asking = true
        let asked = Date()
        script(p.question, to: p) { [weak self] reply, refused in
            guard let self, p == self.player else { return }
            self.asking = false
            self.denied = refused
            guard let reply else { return }
            guard let answer = p.read(reply, news: self.heard) else { self.clear(); return }
            guard asked > self.ignoreUntil else { return }
            self.show(answer, asked: asked)
        }
    }

    func show(_ answer: Player.Answer, asked: Date) {
        let changed = answer.track.id != track?.id, now = Date()
        let answered = asked.addingTimeInterval(now.timeIntervalSince(asked) / 2) // the player read its clock about halfway through
        let drift = answer.ms - position(answered)
        if changed { track = answer.track }
        if changed || answer.playing != playing || abs(drift) > 250 { clock = (answer.ms, answered) }
        else if answer.playing, abs(drift) > 25 { clock = (clock.ms + drift * 0.4, clock.at) } // ease in, so the lyrics never jerk
        if answer.playing != playing { playing = answer.playing }
        if changed { loadArt(answer.track); loadLyrics() } else { upgradeLyrics() }
    }

    /// If this app is quiet and the other one was already playing before AirNotch opened, switch to it.
    private func lookElsewhere() {
        guard !playing, let other = open.first(where: { $0 != player }), Player.pick(chosen, now: other, open: [other]) == other else { return }
        script(other.question, to: other) { [weak self] reply, _ in
            guard let self, !self.playing, let reply, other.read(reply, news: self.heard)?.playing == true else { return }
            self.player = other; self.asking = false; self.refresh()
        }
    }

    func toggle() { clock = (position(), Date()); playing.toggle(); command("playpause") }
    func next() { command("next track") }
    func back() { command("previous track") }
    #if TESTS
    var seeks = 0
    #endif
    func seek(_ ms: Double) {
        #if TESTS
        seeks += 1
        #endif
        clock = (ms, Date())
        command("set player position to \(String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), ms / 1000))")
    }
    private func command(_ body: String) {
        ignoreUntil = Date().addingTimeInterval(0.4)
        let p = player
        script(body, to: p) { [weak self] _, refused in if refused, p == self?.player { self?.denied = true } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }
    func openPlayer() {
        if let url = player.url { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    #if TESTS
    func jumpDemo(_ ms: Double) { clock = (ms, Date()) }
    #endif

    func loadLyrics() {
        guard let wanted = track else { return }
        lyrics = .loading
        guard wanted.id.hasPrefix("spotify:track:") || wanted.id.hasPrefix("spotify:local:") || wanted.id.hasPrefix("apple:") else { lyrics = .ready(Lyrics(kind: "none", lines: [])); return }
        Task { @MainActor in
            let found = try? await finder.find(wanted)
            if self.track?.id == wanted.id { self.lyrics = found.map(LyricsState.ready) ?? .failed }
        }
    }

    /// Music can save a song's lyrics a moment after it starts, or when its lyrics are opened there.
    private func upgradeLyrics() {
        guard let wanted = track, wanted.id.hasPrefix("apple:"), lyrics != .loading else { return }
        Task { @MainActor in
            if let better = await finder.saved(wanted, again: true), track?.id == wanted.id, lyrics != .ready(better) { lyrics = .ready(better) }
        }
    }

    private func loadArt(_ wanted: Track) {
        if wanted.id.hasPrefix("apple:") {
            art = nil
            return script("return raw data of artwork 1 of current track", to: .apple) { [weak self] reply, _ in
                if let data = reply?.data, let image = NSImage(data: data) { self?.use(image, for: wanted) } else { self?.fetchArt(Self.coverSearch(wanted), for: wanted) }
            }
        }
        guard let url = URL(string: wanted.art), url.scheme?.hasPrefix("http") == true else { art = nil; return }
        fetchArt(url, for: wanted)
    }
    private func use(_ image: NSImage, for wanted: Track) {
        guard track?.id == wanted.id else { return }
        art = image; colors = Self.colors(image)
    }
    /// Streamed songs often have no cover in the Music app, so ask Apple's public song search for it.
    static func coverSearch(_ t: Track) -> URL? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: t.artist + " " + t.title), .init(name: "entity", value: "song"), .init(name: "limit", value: "10")]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") // a bare plus would mean a space
        return c.url
    }
    /// The cover from the same album if it's there, else from the same artist, else none.
    static func cover(in data: Data, for t: Track) -> URL? {
        struct Reply: Decodable { struct Song: Decodable { var artistName, collectionName, artworkUrl100: String? }; var results: [Song] }
        let songs = ((try? JSONDecoder().decode(Reply.self, from: data))?.results ?? []).filter { $0.artistName?.localizedCaseInsensitiveContains(t.artist) == true || t.artist.localizedCaseInsensitiveContains($0.artistName ?? "?") }
        let best = songs.first { $0.collectionName?.caseInsensitiveCompare(t.album) == .orderedSame } ?? songs.first
        return best?.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) }
    }
    private func fetchArt(_ url: URL?, for wanted: Track) {
        Task { @MainActor in
            guard var url, var data = try? await URLSession.shared.data(from: url).0 else { return }
            if url.host == "itunes.apple.com" {
                guard let found = Self.cover(in: data, for: wanted), found.scheme == "https", let more = try? await URLSession.shared.data(from: found).0 else { return }
                url = found; data = more
            }
            if let image = NSImage(data: data) { self.use(image, for: wanted) }
        }
    }

    /// Shrinks the cover to nine pixels. Kept dark enough for white text.
    static func colors(_ image: NSImage) -> [Color] {
        var px = [UInt8](repeating: 0, count: 36)
        guard let cover = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let draw = CGContext(data: &px, width: 3, height: 3, bitsPerComponent: 8, bytesPerRow: 12, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
        draw.interpolationQuality = .high
        draw.draw(cover, in: CGRect(x: 0, y: 0, width: 3, height: 3))
        return (0..<9).map { i in
            let c = NSColor(srgbRed: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255, blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
            return Color(nsColor: NSColor(hue: c.hueComponent, saturation: min(c.saturationComponent * 1.4, 0.9), brightness: 0.1 + c.brightnessComponent * 0.32, alpha: 1).darkEnough)
        }
    }
}

extension NSColor {
    /// WCAG relative luminance.
    var luminance: Double {
        guard let c = usingColorSpace(.sRGB) else { return 1 }
        func l(_ v: CGFloat) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(c.redComponent) + 0.7152 * l(c.greenComponent) + 0.0722 * l(c.blueComponent)
    }
    /// Same hue, dark enough that even the dimmer white text on top stays readable.
    var darkEnough: NSColor {
        var c = usingColorSpace(.sRGB) ?? .black
        while c.luminance > 0.05 { c = NSColor(srgbRed: c.redComponent * 0.97, green: c.greenComponent * 0.97, blue: c.blueComponent * 0.97, alpha: 1) }
        return c
    }
}
