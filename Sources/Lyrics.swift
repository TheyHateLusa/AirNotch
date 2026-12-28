import Foundation
import JavaScriptCore

struct Word: Codable, Equatable { var text: String; var start: Double; var end: Double }
struct Line: Codable, Equatable { var text: String?; var start: Double; var end: Double; var gap: Bool?; var words: [Word]? }
struct Lyrics: Codable, Equatable { var kind: String; var lines: [Line] }

/// Finds lyrics on LRCLIB. Matching and parsing are shared with the phone app through engine.js.
actor LyricsFinder {
    private var cache: [String: Lyrics] = [:]
    private lazy var js: JSContext? = {
        guard let url = Bundle.main.url(forResource: "engine", withExtension: "js"), let code = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let context = JSContext()
        context?.evaluateScript(code)
        return context
    }()

    func find(_ track: Track) async throws -> Lyrics {
        if let hit = cache[track.id] { return hit }
        guard let js, let title = js.objectForKeyedSubscript("cleanTitle")?.call(withArguments: [track.title])?.toString() else { throw URLError(.cannotLoadFromNetwork) }
        let base = ["track_name": title, "artist_name": track.artist]
        var failure: Error?
        var exact: String?, search: String?
        do { exact = try await get("get", base.merging(["album_name": track.album, "duration": String(Int((track.duration / 1000).rounded()))]) { a, _ in a }) } catch { failure = error }
        if exact?.contains("\"hasWordSync\":true") != true {
            do { search = try await get("search", base) } catch { failure = error }
        }
        if exact == nil, search == nil, let failure { throw failure }
        let info = try JSONSerialization.data(withJSONObject: ["title": track.title, "artist": track.artist, "duration": track.duration] as [String: Any])
        let answer = js.objectForKeyedSubscript("chooseLyrics")?.call(withArguments: [exact ?? "", search ?? "", String(decoding: info, as: UTF8.self)])?.toString() ?? ""
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: Data(answer.utf8))
        if failure == nil { cache[track.id] = lyrics }
        return lyrics
    }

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
