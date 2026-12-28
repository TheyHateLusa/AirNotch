import Foundation
import SQLite3

/// Lyrics the Music app has already saved on this Mac, usually timed word by word. Nothing is changed or sent, and only entries about lyrics are opened.
/// shortcut: Apple can change how Music saves these at any time. When nothing is found LRCLIB is used, so revisit this if Apple's lyrics stop appearing.
struct AppleLyrics {
    #if TESTS // tests must never read the real one
    var folder = URL(fileURLWithPath: "/dev/null")
    #else
    var folder = URL.libraryDirectory.appending(path: "Caches/com.apple.Music")
    #endif

    struct Song { var title, artist: String; var ms: Double; var ttml: String }

    /// When Music last saved anything.
    var changed: Date? {
        ["Cache.db-wal", "Cache.db"].lazy.compactMap { try? FileManager.default.attributesOfItem(atPath: folder.appending(path: $0).path)[.modificationDate] as? Date }.first
    }

    /// Newest first. Empty if there is no cache or the person said no to macOS's question.
    func songs(_ most: Int = 200) -> [Song] {
        var db: OpaquePointer?, row: OpaquePointer?
        defer { sqlite3_finalize(row); sqlite3_close(db) }
        guard sqlite3_open_v2(folder.appending(path: "Cache.db").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        sqlite3_busy_timeout(db, 250)
        let question = "SELECT d.isDataOnFS, d.receiver_data FROM cfurl_cache_response r JOIN cfurl_cache_receiver_data d USING (entry_ID) WHERE r.request_key LIKE '%lyrics%' ORDER BY r.time_stamp DESC LIMIT \(most)"
        guard sqlite3_prepare_v2(db, question, -1, &row, nil) == SQLITE_OK else { return [] }
        var found: [Song] = []
        while sqlite3_step(row) == SQLITE_ROW {
            guard let bytes = sqlite3_column_blob(row, 1) else { continue }
            var data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, 1)))
            if sqlite3_column_int(row, 0) == 1 { // big answers are kept in a file, and this is its name
                guard let name = UUID(uuidString: String(decoding: data, as: UTF8.self)), let file = try? Data(contentsOf: folder.appending(path: "fsCachedData/\(name.uuidString)")) else { continue }
                data = file
            }
            found += Self.songs(in: data)
        }
        return found
    }

    static func songs(in data: Data) -> [Song] {
        struct Reply: Decodable { var data: [Item] }
        struct Item: Decodable { var attributes: About?; var relationships: [String: Related]? }
        struct About: Decodable { var name, artistName: String?; var durationInMillis: Double? }
        struct Related: Decodable {
            var ttml: String?
            init(from decoder: Decoder) throws { // albums, artists and so on have other shapes, and aren't needed
                struct Body: Decodable { struct Piece: Decodable { var attributes: Text? }; var data: [Piece] }
                struct Text: Decodable { var ttml: String?; var ttmlLocalizations: String? }
                let text = (try? Body(from: decoder))?.data.first?.attributes
                ttml = text?.ttmlLocalizations ?? text?.ttml
            }
        }
        return ((try? JSONDecoder().decode(Reply.self, from: data))?.data ?? []).compactMap { item in
            guard let about = item.attributes, let title = about.name, let artist = about.artistName, let ttml = item.relationships?["syllable-lyrics"]?.ttml ?? item.relationships?["lyrics"]?.ttml else { return nil }
            return Song(title: title, artist: artist, ms: about.durationInMillis ?? 0, ttml: ttml)
        }
    }

    /// Nil if it's damaged or has no words.
    static func parse(_ ttml: String) -> Lyrics? {
        let reader = Reader(), parser = XMLParser(data: Data(ttml.utf8))
        parser.delegate = reader
        guard parser.parse(), !reader.lines.isEmpty else { return nil }
        let timed = reader.lines.filter(\.timed).map(\.line).sorted { $0.start < $1.start }
        return timed.isEmpty ? Lyrics(kind: "plain", lines: reader.lines.map(\.line)) : Lyrics(kind: "synced", lines: timed)
    }

    /// XMLDocument would be shorter, but it drops the spaces between words.
    private final class Reader: NSObject, XMLParserDelegate {
        enum Span { case word(Double, Double), echo, other, skip }
        var lines: [(line: Line, timed: Bool)] = []
        private var p: [String: String]?, spans: [Span] = [], text = "", word = "", lead: [Word] = [], echo: [Word] = []
        private var inEcho: Bool { spans.contains { if case .echo = $0 { true } else { false } } }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "p" { p = attributes; spans = []; text = ""; lead = []; echo = [] }
            guard name == "span", p != nil else { return }
            word = ""
            if let role = attributes["ttm:role"] { spans.append(role == "x-bg" ? .echo : .skip) } // the others are translations
            else if let start = ms(attributes["begin"]), let end = ms(attributes["end"]) { spans.append(.word(start, end)) }
            else { spans.append(.other) }
        }

        func parser(_ parser: XMLParser, foundCharacters s: String) {
            guard p != nil, !spans.contains(where: { if case .skip = $0 { true } else { false } }) else { return }
            text += s
            if case .word = spans.last { word += s } else if s.contains(where: \.isWhitespace) { if inEcho { Self.space(&echo) } else { Self.space(&lead) } }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "span", case .word(let start, let end)? = spans.popLast(), !word.isEmpty {
                let w = Word(text: word, start: start, end: end)
                if inEcho { echo.append(w) } else { lead.append(w) }
            }
            guard name == "p", let p else { return }
            self.p = nil
            if !echo.isEmpty {
                if !echo.contains(where: { $0.text.contains("(") }) { echo[0].text = "(" + echo[0].text; echo[echo.count - 1].text += ")" } // how LineView knows backing vocals
                Self.space(&lead)
            }
            let words = lead + echo
            let whole = (words.isEmpty ? text : words.map(\.text).joined()).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !whole.isEmpty else { return }
            let start = ms(p["begin"]) ?? words.first?.start
            lines.append((Line(text: whole, start: start ?? 0, end: ms(p["end"]) ?? words.last?.end ?? (start ?? 0) + 5000, words: words.isEmpty ? nil : words), start != nil))
        }

        /// Syllables of one word touch; a space ends the word.
        private static func space(_ words: inout [Word]) { if let last = words.last, last.text.last?.isWhitespace != true { words[words.count - 1].text += " " } }
    }

    /// "9.5", "1:02.500", "1:00:02.5", "12.5s" or "2500ms", in milliseconds.
    static func ms(_ time: String?) -> Double? {
        guard let time else { return nil }
        if time.hasSuffix("ms") { return Double(time.dropLast(2)) }
        let parts = (time.hasSuffix("s") ? time.dropLast() : time[...]).split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! } * 1000
    }
}
