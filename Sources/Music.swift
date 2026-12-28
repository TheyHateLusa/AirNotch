import AppKit
import SwiftUI

struct Track: Equatable { var id, title, artist, album: String; var duration: Double; var art: String }

/// Talks to the Spotify Mac app through the scripting commands it ships with. Never launches Spotify by itself.
final class Music: ObservableObject {
    enum LyricsState: Equatable { case loading, ready(Lyrics), failed }
    @Published var track: Track?
    @Published var playing = false
    @Published var art: NSImage?
    @Published var colors: [Color] = []
    @Published var lyrics = LyricsState.loading
    @Published var denied = false
    @Published private(set) var clock = (ms: 0.0, at: Date())

    private let queue = DispatchQueue(label: "spotify-scripts")
    private let finder = LyricsFinder()
    private var poll: Timer?
    private var asking = false // one question at a time, or they pile up behind macOS's permission prompt
    private var ignoreUntil = Date.distantPast
    static let bundleID = "com.spotify.client"
    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    func position(_ now: Date = Date()) -> Double {
        let ms = clock.ms + (playing ? now.timeIntervalSince(clock.at) * 1000 : 0)
        return min(max(ms, 0), track?.duration ?? ms)
    }

    func start() {
        DistributedNotificationCenter.default().addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.bundleID { self?.clear() }
        }
        refresh()
    }

    /// Only checks repeatedly while the notch is open; otherwise Spotify tells us when something changes.
    func watch(_ on: Bool) {
        poll?.invalidate(); poll = nil
        guard on else { return }
        refresh()
        poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func clear() { track = nil; playing = false; art = nil }

    private func script(_ body: String, then: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        #if TESTS
        return // tests must never reach the real Spotify
        #endif
        guard running else { clear(); return }
        queue.async { [weak self] in
            var error: NSDictionary?
            let source = "with timeout of 4 seconds\ntell application id \"\(Self.bundleID)\"\n\(body)\nend tell\nend timeout"
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async {
                self?.denied = code == -1743
                then?(error == nil ? result : nil)
            }
        }
    }

    func refresh() {
        #if TESTS
        return
        #endif
        guard !asking, running else { if !running { clear() }; return }
        asking = true
        let asked = Date()
        script("""
        if player state is stopped then return {}
        set t to current track
        return {player state as string, player position, id of t, name of t, artist of t, album of t, duration of t, artwork url of t}
        """) { [weak self] reply in
            self?.asking = false
            guard let self, let reply else { return }
            guard reply.numberOfItems == 8 else { self.clear(); return }
            guard asked > self.ignoreUntil else { return }
            func text(_ i: Int) -> String { reply.atIndex(i)?.stringValue ?? "" }
            let next = Track(id: text(3), title: text(4), artist: text(5), album: text(6), duration: reply.atIndex(7)?.doubleValue ?? 0, art: text(8))
            let nowPlaying = text(1) == "playing", ms = (reply.atIndex(2)?.doubleValue ?? 0) * 1000
            let changed = next.id != self.track?.id, now = Date()
            let answered = asked.addingTimeInterval(now.timeIntervalSince(asked) / 2) // Spotify read its clock about halfway through
            let drift = ms - self.position(answered)
            if changed { self.track = next }
            if changed || nowPlaying != self.playing || abs(drift) > 250 { self.clock = (ms, answered) }
            else if nowPlaying, abs(drift) > 25 { self.clock = (self.clock.ms + drift * 0.4, self.clock.at) } // ease in, so the lyrics never jerk
            if nowPlaying != self.playing { self.playing = nowPlaying }
            if changed { self.loadArt(next); self.loadLyrics() }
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
        #if TESTS
        return // tests must never reach the real Spotify
        #endif
        ignoreUntil = Date().addingTimeInterval(0.4)
        script(body)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.refresh() }
    }
    func openSpotify() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    #if TESTS
    func jumpDemo(_ ms: Double) { clock = (ms, Date()) }
    #endif

    func loadLyrics() {
        guard let wanted = track else { return }
        lyrics = .loading
        guard wanted.id.hasPrefix("spotify:track:") || wanted.id.hasPrefix("spotify:local:") else { lyrics = .ready(Lyrics(kind: "none", lines: [])); return }
        Task { @MainActor in
            let found = try? await finder.find(wanted)
            if self.track?.id == wanted.id { self.lyrics = found.map(LyricsState.ready) ?? .failed }
        }
    }

    private func loadArt(_ wanted: Track) {
        guard let url = URL(string: wanted.art), url.scheme?.hasPrefix("http") == true else { art = nil; return }
        Task { @MainActor in
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data), self.track?.id == wanted.id else { return }
            self.art = image
            self.colors = Self.colors(image)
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
