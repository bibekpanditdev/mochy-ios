import Foundation

/// The lyrics services, in the order they are asked. Mochy uses them too. None needs a key.
enum LyricsSource: String, CaseIterable, Identifiable {
    case plus = "YouLyPlus", lrcRed = "lrc.red", lrclib = "LRCLIB", better = "Better Lyrics", simpMusic = "SimpMusic", unison = "Unison", youTubeMusic = "YouTube Music", netEase = "NetEase", kuGou = "KuGou"
    var id: String { rawValue }

    /// Empty with the lyrics pack off or the app offline.
    static var inUse: [LyricsSource] {
        guard Pref.lyricsPack.on, !Pref.offline.on else { return [] }
        let off = Pref.lyricsOff.list
        return allCases.filter { !off.contains($0.rawValue) }
    }

    var site: String {
        switch self {
        case .lrcRed: "https://lrc.red"
        case .better: "https://betterlyrics.org"
        case .plus: "https://github.com/ibratabian17/LyricsPlus"
        case .simpMusic: "https://simpmusic.org"
        case .unison: "https://unison.betterlyrics.org"
        case .lrclib: "https://lrclib.net"
        case .youTubeMusic: "https://music.youtube.com"
        case .netEase: "https://music.163.com"
        case .kuGou: "https://www.kugou.com"
        }
    }
    /// The source code on GitHub, for its star button.
    var project: String? {
        switch self {
        case .lrcRed, .youTubeMusic, .netEase, .kuGou: nil
        case .better: "https://github.com/better-lyrics/api"
        case .plus: "https://github.com/ibratabian17/LyricsPlus"
        case .simpMusic: "https://github.com/maxrave-dev/SimpMusic"
        case .unison: "https://github.com/better-lyrics/unison"
        case .lrclib: "https://github.com/tranxuanthang/lrclib"
        }
    }
    var detail: String {
        switch self {
        case .lrcRed: "A free catalogue of millions of songs, many timed word by word"
        case .better: "Timed syllable by syllable. Has the songs its listeners played before"
        case .plus: "Open-source YouLyPlus / LyricsPlus server that searches multiple providers"
        case .simpMusic: "Word-synced and line-synced lyrics from SimpMusic's community database"
        case .unison: "Written and voted on by its community"
        case .lrclib: "Free, open lyrics written by its community, most of them timed line by line"
        case .youTubeMusic: "YouTube Music's own built-in lyrics via InnerTube"
        case .netEase: "Synced LRC lyrics from NetEase Cloud Music"
        case .kuGou: "Synced LRC lyrics from KuGou Music"
        }
    }

    /// Asks one service after another and stops at the first lyrics with times. Without any, `sure` says that every service was there to answer.
    static func lyrics(for track: Track) async throws -> (text: String?, sure: Bool) {
        var plain: String?, problem: Error?, answers = 0
        for source in inUse {
            do {
                let text = try await source.ask(track)
                answers += 1
                if let text, !LRC.parse(text).isEmpty { return (text, true) }
                plain = plain ?? text
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .notConnectedToInternet { throw error }
                problem = error
            }
        }
        // User-installed custom modules with lyrics capability run as a fallback.
        if let mod = await CustomModules.shared.lyrics(for: track) {
            answers += 1
            if !LRC.parse(mod).isEmpty { return (mod, true) }
            plain = plain ?? mod
        }
        if answers == 0, let problem { throw problem }
        return (plain, problem == nil)
    }

    /// LRC text with a credit in front, or nil when this service doesn't have the song.
    func ask(_ track: Track) async throws -> String? {
        let named = track.artist != "Unknown artist" && !track.artist.isEmpty
        let length = String(Int(track.duration.rounded()))
        var credit = LyricsCredit(source: rawValue, link: site)
        var text: String?
        switch self {
        case .lrcRed:
            guard named, let data = try await Self.fetch("https://lrc.red/search.json", [("q", "\(track.title) \(track.artist)")]),
                  let hit = Self.best(try JSONDecoder().decode(Hits.self, from: data).hits, for: track) else { return nil }
            credit.link = "https://lrc.red/s/\(hit.isrc)"
            text = try await Self.fetch(credit.link + ".ttml").flatMap { TTML.lrc($0) }
        case .better:
            // Without a key it only has songs somebody asked for before. For others it says 401.
            guard named, let data = try await Self.fetch("https://api.betterlyrics.org/getLyrics", [("s", track.title), ("a", track.artist), ("al", track.album), ("d", length)], missing: [401, 404]) else { return nil }
            text = TTML.lrc(Data(try JSONDecoder().decode(Sheet.self, from: data).ttml.utf8))
        case .plus:
            guard named, let data = try await Self.fetch("https://lyricsplus.binimum.org/v1/ttml/get", [("title", track.title), ("artist", track.artist), ("album", track.album), ("duration", length)]) else { return nil }
            text = TTML.lrc(Data(try JSONDecoder().decode(Sheet.self, from: data).ttml.utf8))
        case .simpMusic:
            guard let found = try await Self.askSimpMusic(track) else { return nil }
            text = found.text
            if let vid = found.videoId, !vid.isEmpty { credit.link = "https://api-lyrics.simpmusic.org/v1/\(vid)" }
            if let by = found.contributor, !by.isEmpty { credit.by = by }
        case .unison:
            let first = track.artist.split(separator: ",").first.map(String.init) ?? track.artist
            let yt = track.source == .youtube || track.source == .tube
            guard named || yt,
                  let data = try await Self.fetch("https://unison.betterlyrics.org/lyrics", yt ? [("v", track.location)] : [("song", track.title), ("artist", first), ("duration", length)]) else { return nil }
            let song = try JSONDecoder().decode(Community.self, from: data).data
            text = song.format == "ttml" ? TTML.lrc(Data(song.lyrics.utf8)) : song.lyrics
            // Unison asks every app to name and link the person who wrote the lyrics down.
            if let video = song.videoId { credit.link = "https://unison.betterlyrics.org/song/\(video)" }
            credit.by = song.submitter?.displayName ?? ""
            credit.byLink = song.submitter.map { "https://unison.betterlyrics.org/curator/\($0.keyId)" } ?? ""
        case .lrclib:
            text = try await LRCLIB.lyrics(for: track)
        case .youTubeMusic:
            text = try await YouTubeMusic.lyrics(for: track)
        case .netEase:
            guard named else { return nil }
            text = try await Self.askNetEase(track)
        case .kuGou:
            guard named else { return nil }
            text = try await Self.askKuGou(track)
        }
        guard let text, !text.isEmpty else { return nil }
        return credit.line + "\n" + text
    }

    // MARK: SimpMusic

    struct SimpEntry: Decodable {
        let videoId: String?
        let songTitle: String?
        let artistName: String?
        let durationSeconds: Double?
        let richSyncLyrics: String?
        let syncedLyrics: String?
        let plainLyric: String?
        let contributor: String?

        private enum CodingKeys: String, CodingKey {
            case videoId, songTitle, artistName, durationSeconds, richSyncLyrics, syncedLyrics, plainLyric, contributor
        }

        init(videoId: String? = nil, songTitle: String? = nil, artistName: String? = nil, durationSeconds: Double? = nil,
             richSyncLyrics: String? = nil, syncedLyrics: String? = nil, plainLyric: String? = nil, contributor: String? = nil) {
            self.videoId = videoId; self.songTitle = songTitle; self.artistName = artistName; self.durationSeconds = durationSeconds
            self.richSyncLyrics = richSyncLyrics; self.syncedLyrics = syncedLyrics; self.plainLyric = plainLyric; self.contributor = contributor
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            videoId = try c.decodeIfPresent(String.self, forKey: .videoId)
            songTitle = try c.decodeIfPresent(String.self, forKey: .songTitle)
            artistName = try c.decodeIfPresent(String.self, forKey: .artistName)
            richSyncLyrics = try c.decodeIfPresent(String.self, forKey: .richSyncLyrics)
            syncedLyrics = try c.decodeIfPresent(String.self, forKey: .syncedLyrics)
            plainLyric = try c.decodeIfPresent(String.self, forKey: .plainLyric)
            contributor = try c.decodeIfPresent(String.self, forKey: .contributor)
            if let d = try? c.decodeIfPresent(Double.self, forKey: .durationSeconds) {
                durationSeconds = d
            } else if let s = try? c.decodeIfPresent(String.self, forKey: .durationSeconds) {
                durationSeconds = Double(s)
            } else {
                durationSeconds = nil
            }
        }
    }

    private struct SimpResponse: Decodable {
        let type: String?
        let data: [SimpEntry]?
    }

    /// Picks the best SimpMusic entry and cleans up credits / formatting.
    static func parseSimpMusic(_ data: Data, duration: TimeInterval) throws -> (text: String, videoId: String?, contributor: String?)? {
        let reply = try JSONDecoder().decode(SimpResponse.self, from: data)
        guard reply.type == "success", let items = reply.data, !items.isEmpty else { return nil }
        let pool: [SimpEntry]
        if duration > 0 {
            let near = items.filter { ($0.durationSeconds.map { abs($0 - duration) <= 10 }) ?? false }
            pool = near.isEmpty ? items : near
        } else {
            pool = items
        }
        let best: SimpEntry? = duration > 0
            ? pool.min { abs(($0.durationSeconds ?? 0) - duration) < abs(($1.durationSeconds ?? 0) - duration) }
            : pool.first
        guard let entry = best else { return nil }
        let raw = [entry.richSyncLyrics, entry.syncedLyrics, entry.plainLyric]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let raw else { return nil }
        let cleaned = stripSimpMusicCredit(raw)
        guard !cleaned.isEmpty else { return nil }
        return (cleaned, entry.videoId, entry.contributor)
    }

    /// Picks the best matching videoId from SimpMusic `/v1/search` results.
    static func bestSimpSearch(_ data: Data, for track: Track) throws -> String? {
        let reply = try JSONDecoder().decode(SimpResponse.self, from: data)
        guard reply.type == "success", let items = reply.data else { return nil }
        let title = bare(track.title), artist = bare(track.artist)
        guard !title.isEmpty else { return nil }
        return items.first { item in
            guard let vid = item.videoId, !vid.isEmpty else { return false }
            let itemTitle = bare(item.songTitle ?? "")
            let itemArtist = bare(item.artistName ?? "")
            let titleMatch = itemTitle == title || (!itemTitle.isEmpty && (itemTitle.contains(title) || title.contains(itemTitle)))
            let artistMatch = artist.isEmpty || (!itemArtist.isEmpty && (itemArtist.contains(artist) || artist.contains(itemArtist)))
            let durationMatch = track.duration <= 0 || item.durationSeconds.map { abs($0 - track.duration) <= 10 } ?? true
            return titleMatch && artistMatch && durationMatch
        }?.videoId
    }

    /// Removes the "Synced by Noob.exe" tag lines injected into some SimpMusic entries.
    static func stripSimpMusicCredit(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .filter { line in
                let stripped = String(line).trimmingCharacters(in: .whitespaces)
                    .replacing(/^(?:\[\d{1,2}:\d{2}\.\d{2,3}\])+/, with: "")
                    .trimmingCharacters(in: .whitespaces)
                return stripped.caseInsensitiveCompare("Synced by Noob.exe") != .orderedSame
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func askSimpMusic(_ track: Track) async throws -> (text: String, videoId: String?, contributor: String?)? {
        let videoId: String
        if (track.source == .tube || track.source == .youtube),
           track.location.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil {
            videoId = track.location
        } else {
            let named = track.artist != "Unknown artist" && !track.artist.isEmpty
            guard named else { return nil }
            let q = "\(track.title) \(track.artist)"
            guard let searchData = try await fetch("https://api-lyrics.simpmusic.org/v1/search", [("q", q)], missing: [400, 404], userAgent: "SimpMusicLyrics/1.0"),
                  let matched = try bestSimpSearch(searchData, for: track) else { return nil }
            videoId = matched
        }
        guard let encoded = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let data = try await fetch("https://api-lyrics.simpmusic.org/v1/\(encoded)", missing: [404], userAgent: "SimpMusicLyrics/1.0") else { return nil }
        return try parseSimpMusic(data, duration: track.duration)
    }

    // MARK: NetEase & KuGou

    private static func askNetEase(_ track: Track) async throws -> String? {
        let q = "\(track.title) \(track.artist.split(separator: ",").first ?? "")"
        guard let searchData = try await fetch("https://music.xianqiao.wang/neteaseapiv2/search", [("keywords", q), ("type", "1"), ("limit", "6")], missing: [400, 404]),
              let root = (try? JSONSerialization.jsonObject(with: searchData)) as? [String: Any],
              let songs = (root["result"] as? [String: Any])?["songs"] as? [[String: Any]] else { return nil }
        let wantTitle = bare(track.title), wantArtist = bare(track.artist)
        guard let match = songs.first(where: { s in
            let t = bare(s["name"] as? String ?? "")
            let arts = (s["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.map(bare)
            let titleOK = !t.isEmpty && (t == wantTitle || t.contains(wantTitle) || wantTitle.contains(t))
            let artistOK = wantArtist.isEmpty || arts.contains { !$0.isEmpty && ($0.contains(wantArtist) || wantArtist.contains($0)) }
            return titleOK && artistOK
        }), let id = (match["id"] as? NSNumber)?.int64Value else { return nil }
        guard let lyrData = try await fetch("https://music.xianqiao.wang/neteaseapiv2/lyric", [("id", String(id))], missing: [404]),
              let lyrObj = (try? JSONSerialization.jsonObject(with: lyrData)) as? [String: Any],
              let lyric = (lyrObj["lrc"] as? [String: Any])?["lyric"] as? String else { return nil }
        let trimmed = lyric.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func askKuGou(_ track: Track) async throws -> String? {
        let firstArtist = track.artist.split(separator: ",").first.map(String.init) ?? track.artist
        let durMs = track.duration > 0 ? String(Int(track.duration * 1000)) : "0"
        guard let searchData = try await fetch(
            "https://krcs.kugou.com/search",
            [("ver", "1"), ("man", "yes"), ("client", "mobi"), ("keyword", "\(firstArtist) - \(track.title)"), ("duration", durMs)],
            missing: [400, 404]
        ),
        let root = (try? JSONSerialization.jsonObject(with: searchData)) as? [String: Any],
        let candidates = root["candidates"] as? [[String: Any]],
        let first = candidates.first,
        let id = first["id"] as? String,
        let key = first["accesskey"] as? String, !id.isEmpty, !key.isEmpty else { return nil }
        guard let dlData = try await fetch(
            "https://lyrics.kugou.com/download",
            [("ver", "1"), ("client", "pc"), ("id", id), ("accesskey", key), ("fmt", "lrc"), ("charset", "utf8")],
            missing: [404]
        ),
        let dlObj = (try? JSONSerialization.jsonObject(with: dlData)) as? [String: Any],
        let b64 = dlObj["content"] as? String,
        let decoded = Data(base64Encoded: b64),
        let text = String(data: decoded, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
        !text.isEmpty else { return nil }
        return text
    }

    // MARK: Answers

    struct Hit: Decodable { let isrc: String, title: String, artist: String, duration: Double? }
    private struct Hits: Decodable { let hits: [Hit] }
    private struct Sheet: Decodable { let ttml: String }
    private struct Community: Decodable {
        struct Person: Decodable { let keyId: String, displayName: String? }
        struct Song: Decodable { let videoId: String?, lyrics: String, format: String, submitter: Person? }
        let data: Song
    }

    /// The same song by the same artist, within 4 seconds of its length.
    static func best(_ hits: [Hit], for track: Track) -> Hit? {
        let title = bare(track.title), artist = bare(track.artist)
        return hits.first { hit in
            let other = bare(hit.artist)
            return bare(hit.title) == title && !other.isEmpty && (other.contains(artist) || artist.contains(other))
                && (track.duration <= 0 || hit.duration.map { abs($0 - track.duration) <= 4 } ?? false)
                && hit.isrc.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
    }

    /// Only the letters and digits, without "(Remastered 2011)" and accents.
    private static func bare(_ name: String) -> String {
        let short = name.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
        return String((short.isEmpty ? name : short).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
    }

    /// Nil for the statuses that mean "not here".
    static func fetch(_ address: String, _ query: [(String, String)] = [], missing: Set<Int> = [404], userAgent: String = "MochyIOS/0.1") async throws -> Data? {
        guard var parts = URLComponents(string: address) else { throw URLError(.badURL) }
        if !query.isEmpty { parts.queryItems = query.filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) } }
        // URLComponents leaves "+" alone, and servers read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: Pref.wait)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if missing.contains(status) { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}

/// Where stored lyrics come from: their first line, "[source:name|link|person|link]". LRC readers skip it.
struct LyricsCredit: Equatable {
    var source: String
    var link = "", by = "", byLink = ""

    static let edited = "Your edit"
    private static let start = "[source:"
    private static let nothing = "none"

    var line: String {
        let parts = [source, link, by, byLink].map { $0.replacing(/[|\]\r\n]/, with: " ") }
        return Self.start + parts.joined(separator: "|") + "]"
    }

    /// The credit, and the lyrics without it. No credit for lyrics that weren't found.
    static func split(_ text: String) -> (credit: LyricsCredit?, words: String) {
        guard text.hasPrefix(start) else { return (nil, text) }
        let end = text.firstIndex(where: \.isNewline) ?? text.endIndex
        let parts = text[..<end].dropFirst(start.count).dropLast().split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let words = end < text.endIndex ? String(text[text.index(after: end)...]) : ""
        guard let source = parts.first, source != nothing else { return (nil, words) }
        func part(_ i: Int) -> String { parts.indices.contains(i) ? parts[i] : "" }
        return (LyricsCredit(source: source, link: part(1), by: part(2), byLink: part(3)), words)
    }

    /// Stored for a song no service has.
    static func miss(_ now: Date = .now) -> String { "\(start)\(nothing)|\(Int(now.timeIntervalSince1970 / 86400))]" }

    /// Whether to look again: nothing is known, or it wasn't found a week ago. Mochy waits as long.
    static func isStale(_ text: String, _ now: Date = .now) -> Bool {
        if text.isEmpty { return true }
        guard text.hasPrefix(start + nothing), let day = Double(text.dropLast().split(separator: "|").last ?? "") else { return false }
        return now.timeIntervalSince1970 / 86400 - day >= 7
    }
}

/// Reads TTML, the format with a time for every syllable, and writes it as LRC.
final class TTML: NSObject, XMLParserDelegate {
    static func lrc(_ data: Data) -> String? {
        let reader = TTML(), parser = XMLParser(data: data)
        parser.delegate = reader
        // A document that breaks off keeps the lines read so far.
        parser.parse()
        return reader.lines.isEmpty ? nil : reader.lines.joined(separator: "\n")
    }

    private var lines: [String] = []
    /// The line being read. Nil outside of one, as in the list of translations.
    private var line: String?
    private var begin: TimeInterval?
    /// When the last syllable ended.
    private var end: TimeInterval?
    /// How deep inside backing vocals, translations or readings. They are left out.
    private var skipped = 0

    private static func time(_ text: String?) -> TimeInterval? {
        guard let parts = text?.trimmingCharacters(in: CharacterSet(charactersIn: "s ")).split(separator: ":").map({ Double($0) }), !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }
    private static func stamp(_ time: TimeInterval) -> String {
        // Whole numbers only: "%06.3f" wrote seconds below ten in a way LRC can't read.
        let ms = Int((time * 1000).rounded())
        return String(format: "%02d:%02d.%03d", ms / 60000, ms / 1000 % 60, ms % 1000)
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if skipped > 0 { skipped += 1; return }
        switch name {
        case "p":
            line = ""; begin = Self.time(attributes["begin"]); end = nil
        case "span" where line != nil:
            if attributes["ttm:role"]?.hasPrefix("x-") == true { skipped = 1; return }
            guard let start = Self.time(attributes["begin"]) else { return }
            // The singer took a breath.
            if let end, start - end > 0.05 { line? += "<\(Self.stamp(end))>" }
            line? += "<\(Self.stamp(start))>"
            end = Self.time(attributes["end"])
        case "br": line? += " "
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) {
        if skipped == 0 { line? += text.replacing(/\s/, with: " ") }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if skipped > 0 { skipped -= 1; return }
        guard name == "p", let text = line?.trimmingCharacters(in: .whitespaces) else { return }
        line = nil
        guard !text.isEmpty else { return }
        lines.append((begin.map { "[\(Self.stamp($0))]" } ?? "") + text + (end.map { "<\(Self.stamp($0))>" } ?? ""))
    }
}
