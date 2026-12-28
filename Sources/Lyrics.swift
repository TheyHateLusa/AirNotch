import Foundation
import JavaScriptCore

struct Word: Codable, Equatable { var text: String; var start: Double; var end: Double }
struct Line: Codable, Equatable { var text: String?; var start: Double; var end: Double; var gap: Bool?; var words: [Word]? }
struct Lyrics: Codable, Equatable { var kind: String; var lines: [Line] }

/// Finds lyrics: the ones Music saved on this Mac if an Apple Music song has them, else LRCLIB. Matching and parsing are shared with the phone app through engine.js.
actor LyricsFinder {
    private var cache: [String: Lyrics] = [:]
    private let own: AppleLyrics
    private var looked: Date?, has = "" // the last song Music had saved lyrics for
    init(own: AppleLyrics = AppleLyrics()) { self.own = own }
    private lazy var js: JSContext? = {
        guard let url = Bundle.main.url(forResource: "engine", withExtension: "js"), let code = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let context = JSContext()
        context?.evaluateScript(code)
        return context
    }()

    func find(_ track: Track) async throws -> Lyrics {
        if let mine = saved(track) { return mine }
        if let hit = cache[track.id] { return hit }
        guard let js, let title = js.objectForKeyedSubscript("cleanTitle")?.call(withArguments: [track.title])?.toString() else { throw URLError(.cannotLoadFromNetwork) }
        let base = ["track_name": title, "artist_name": track.artist]
        var failure: Error?
        var exact: String?, search: String?
        do { exact = try await get("get", base.merging(["album_name": track.album, "duration": String(Int((track.duration / 1000).rounded()))]) { a, _ in a }) } catch { failure = error }
        do { search = try await get("search", base) } catch { failure = error }
        if exact == nil, search == nil, let failure { throw failure }
        let answer = js.objectForKeyedSubscript("chooseLyrics")?.call(withArguments: [exact ?? "", search ?? "", Self.json(["title": track.title, "artist": track.artist, "duration": track.duration])])?.toString() ?? ""
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: Data(answer.utf8))
        if failure == nil { if cache.count >= 100 { cache = [:] }; cache[track.id] = lyrics }
        return lyrics
    }

    /// Apple's own lyrics for this song. `again` only looks if Music has saved something since the last look.
    func saved(_ track: Track, again: Bool = false) -> Lyrics? {
        guard track.id.hasPrefix("apple:"), let js else { return nil }
        let changed = own.changed
        if again, changed == looked || has == track.id { return nil }
        looked = changed
        let songs = own.songs(again ? 10 : 200) // a new one is among the newest
        let list = songs.map { s in ["trackName": s.title, "artistName": s.artist, "duration": s.ms / 1000, "hasWordSync": s.ttml.contains("<span"), s.ttml.contains("begin=") ? "syncedLyrics" : "plainLyrics": "yes"] as [String: Any] }
        guard let i = js.objectForKeyedSubscript("pickSaved")?.call(withArguments: [Self.json(list), Self.json(["title": track.title, "artist": track.artist, "duration": track.duration])])?.toInt32(), songs.indices.contains(Int(i)), var lyrics = AppleLyrics.parse(songs[Int(i)].ttml) else { return nil }
        has = track.id
        if lyrics.kind == "synced", let plain = try? JSONEncoder().encode(lyrics.lines), let spaced = js.objectForKeyedSubscript("addGaps")?.call(withArguments: [String(decoding: plain, as: UTF8.self)])?.toString(), let lines = try? JSONDecoder().decode([Line].self, from: Data(spaced.utf8)) { lyrics.lines = lines }
        return lyrics
    }

    private static func json(_ value: Any) -> String { (try? JSONSerialization.data(withJSONObject: value)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    private func get(_ path: String, _ query: [String: String]) async throws -> String? {
        var parts = URLComponents(string: "https://lrclib.net/api/" + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: parts.url!, timeoutInterval: 15))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return String(decoding: data, as: UTF8.self)
    }
}
