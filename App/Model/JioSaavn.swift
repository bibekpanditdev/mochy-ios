import CommonCrypto
import Foundation

/// Built-in JioSaavn streaming & search module: plain AAC up to 320 kbps, no account, no API key, no DRM.
/// Strongest on Indian, Bollywood, Hindi, Punjabi, and South Asian catalogs, and acts as an instant fallback
/// whenever YouTube Music InnerTube rate-limits a logged-out IP.
/// Ported from `modules/jiosaavn/.../JioSaavnModule.kt` in `realidkroo/Mochy-Music`.
enum JioSaavn {
    struct StreamResult {
        let url: URL
        let headers: [String: String]
        let kbps: Int
        var formatLabel: String { "AAC \(kbps)" }
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct CachedSong {
        let track: Track
        let encryptedURL: String
        let has320: Bool
    }

    private static let apiBase = "https://www.jiosaavn.com/api.php"
    private static let desKey = "38346591"
    private static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"
    static let streamHeaders: [String: String] = ["User-Agent": userAgent]
    private static let apiHeaders: [String: String] = [
        "Accept": "application/json",
        "User-Agent": userAgent,
        "Cookie": "explicit_content=1; L=hindi%2Cenglish",
    ]

    private static let cacheLock = NSLock()
    private static var songCache: [String: CachedSong] = [:]

    static var allowed: Bool { Pref.nodeJioSaavn.on && !Pref.offline.on }

    // MARK: Search

    static func songs(_ query: String, limit: Int = 20) async throws -> [Track] {
        guard allowed else { throw Failure(message: Pref.offline.on ? "Offline mode is on." : "JioSaavn is switched off in App Manager.") }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        let primaryURL = URL(string: "\(apiBase)?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=android&p=1&n=\(limit)&q=\(encoded)")!
        var items: [CachedSong] = []

        if let data = try? await get(primaryURL) {
            items = parseSearchResults(data)
        }

        // Global fallback: on non-Indian IPs where search.getResults returns empty, resolve song_pids via autocomplete.get + song.getDetails.
        if items.isEmpty {
            let acURL = URL(string: "\(apiBase)?__call=autocomplete.get&_format=json&_marker=0&cc=in&includeMetaTags=1&query=\(encoded)")!
            if let acData = try? await get(acURL) {
                let pids = extractAutocompletePIDs(from: acData, limit: min(limit, 12))
                if !pids.isEmpty,
                   let detURL = URL(string: "\(apiBase)?__call=song.getDetails&cc=in&_marker=0&_format=json&pids=\(pids.joined(separator: ","))"),
                   let detData = try? await get(detURL) {
                    items = parseSongDetails(detData)
                }
            }
        }

        cache(items)
        return items.map(\.track).filter { !Pref.hides($0.artist) }
    }

    // MARK: Stream Resolution

    static func stream(for track: Track, quality: String? = nil) async throws -> StreamResult {
        guard allowed else { throw Failure(message: "JioSaavn is switched off or offline.") }

        var cached: CachedSong?
        if track.source == .jioSaavn {
            cacheLock.lock()
            cached = songCache[track.location]
            cacheLock.unlock()
            if cached == nil,
               let detURL = URL(string: "\(apiBase)?__call=song.getDetails&cc=in&_marker=0&_format=json&pids=\(track.location)"),
               let detData = try? await get(detURL) {
                let parsed = parseSongDetails(detData)
                cache(parsed)
                cached = parsed.first
            }
        }

        if cached == nil {
            let primaryArtist = track.artist == "Unknown artist" ? "" : (track.artist.split(separator: ",").first.map(String.init) ?? track.artist)
            let q = "\(track.title) \(primaryArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
            let hits = try await songs(q, limit: 10)
            let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
            if let pick = SongList.match(wanted, in: hits) ?? hits.first {
                cacheLock.lock()
                cached = songCache[pick.location]
                cacheLock.unlock()
            }
        }

        guard let song = cached else {
            throw Failure(message: "No matching song found on JioSaavn.")
        }
        guard let decrypted = decryptMediaURL(song.encryptedURL), let baseURL = URL(string: decrypted) else {
            throw Failure(message: "JioSaavn's media link could not be decoded.")
        }

        let pick = quality ?? Pref.jioSaavnQuality.text
        let wantedKbps: Int
        switch pick {
        case "AAC 96": wantedKbps = 96
        case "AAC 160": wantedKbps = 160
        default: wantedKbps = song.has320 ? 320 : 160
        }

        let (candidate, offered) = renditionURL(from: decrypted, targetKbps: wantedKbps)
        if candidate != decrypted, let candURL = URL(string: candidate), await probeReachable(candURL) {
            return StreamResult(url: candURL, headers: streamHeaders, kbps: wantedKbps)
        }
        return StreamResult(url: baseURL, headers: streamHeaders, kbps: offered ?? (song.has320 ? 320 : 160))
    }

    /// Best-effort fallback resolver for any track when YouTube Music or Monochrome is unavailable.
    static func fallbackStream(for track: Track) async -> (url: URL, headers: [String: String], length: TimeInterval, format: String)? {
        guard allowed else { return nil }
        guard let res = try? await stream(for: track) else { return nil }
        return (res.url, res.headers, track.duration, res.formatLabel)
    }

    // MARK: Pure Parsing & DES-ECB Decryption

    /// Decrypts JioSaavn's `encrypted_media_url` using DES/ECB/PKCS7Padding with the standard 8-byte key `"38346591"`.
    static func decryptMediaURL(_ encrypted: String) -> String? {
        let cleaned = encrypted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cipherData = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters),
              !cipherData.isEmpty,
              let keyData = desKey.data(using: .utf8), keyData.count == kCCKeySizeDES else { return nil }

        let outCap = cipherData.count + kCCBlockSizeDES
        var outBytes = [UInt8](repeating: 0, count: outCap)
        var outMoved = 0

        let status = cipherData.withUnsafeBytes { inPtr in
            keyData.withUnsafeBytes { keyPtr in
                CCCrypt(
                    CCOperation(kCCDecrypt),
                    CCAlgorithm(kCCAlgorithmDES),
                    CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                    keyPtr.baseAddress, kCCKeySizeDES,
                    nil,
                    inPtr.baseAddress, cipherData.count,
                    &outBytes, outCap,
                    &outMoved
                )
            }
        }
        guard status == CCCryptorStatus(kCCSuccess), outMoved > 0 else { return nil }
        let plain = String(decoding: outBytes.prefix(outMoved), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard plain.hasPrefix("https://") || plain.hasPrefix("http://") else { return nil }
        return plain.replacingOccurrences(of: "http://", with: "https://")
    }

    static func renditionURL(from baseURL: String, targetKbps: Int) -> (url: String, offeredKbps: Int?) {
        guard let match = baseURL.firstMatch(of: /_(12|48|96|160|320)\.(mp4|m4a|aac|mp3)(?=[?#]|$)/) else {
            return (baseURL, nil)
        }
        let offered = Int(match.1)
        let ext = String(match.2)
        if offered == targetKbps { return (baseURL, offered) }
        var upgraded = baseURL
        upgraded.replaceSubrange(match.range, with: "_\(targetKbps).\(ext)")
        return (upgraded, offered)
    }

    static func unescape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseSearchResults(_ data: Data) -> [CachedSong] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { row -> CachedSong? in
            guard let id = row["id"] as? String, !id.isEmpty,
                  let rawTitle = row["title"] as? String, !rawTitle.isEmpty,
                  let more = row["more_info"] as? [String: Any],
                  let enc = more["encrypted_media_url"] as? String, !enc.isEmpty else { return nil }
            let primaryArtists = ((more["artistMap"] as? [String: Any])?["primary_artists"] as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
                .map(unescape)
                .filter { !$0.isEmpty }
            let artistStr = primaryArtists.isEmpty ? unescape(row["subtitle"] as? String ?? "Unknown artist") : primaryArtists.joined(separator: ", ")
            let album = unescape(more["album"] as? String ?? "")
            let duration = Double("\(more["duration"] ?? "")") ?? 0
            let has320 = "\(more["320kbps"] ?? "")".lowercased() == "true"
            let rawArt = (row["image"] as? String ?? "").replacingOccurrences(of: "150x150", with: "500x500").replacingOccurrences(of: "50x50", with: "500x500")
            let track = Track(
                id: "js-\(id)",
                title: unescape(rawTitle),
                artist: artistStr,
                album: album,
                duration: duration,
                source: .jioSaavn,
                location: id,
                artwork: rawArt.replacingOccurrences(of: "http://", with: "https://"),
                format: has320 ? "AAC 320" : "AAC 160"
            )
            return CachedSong(track: track, encryptedURL: enc, has320: has320)
        }
    }

    private static func parseSongDetails(_ data: Data) -> [CachedSong] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        var out: [CachedSong] = []
        for (key, value) in root {
            guard key != "modules", let row = value as? [String: Any],
                  let id = row["id"] as? String, !id.isEmpty,
                  let rawTitle = row["song"] as? String, !rawTitle.isEmpty,
                  let enc = row["encrypted_media_url"] as? String, !enc.isEmpty else { continue }
            let artist = unescape(row["primary_artists"] as? String ?? row["singers"] as? String ?? "Unknown artist")
            let album = unescape(row["album"] as? String ?? "")
            let duration = Double("\(row["duration"] ?? "")") ?? 0
            let has320 = "\(row["320kbps"] ?? "")".lowercased() == "true"
            let rawArt = (row["image"] as? String ?? "").replacingOccurrences(of: "150x150", with: "500x500").replacingOccurrences(of: "50x50", with: "500x500")
            let track = Track(
                id: "js-\(id)",
                title: unescape(rawTitle),
                artist: artist.isEmpty ? "Unknown artist" : artist,
                album: album,
                duration: duration,
                source: .jioSaavn,
                location: id,
                artwork: rawArt.replacingOccurrences(of: "http://", with: "https://"),
                format: has320 ? "AAC 320" : "AAC 160"
            )
            out.append(CachedSong(track: track, encryptedURL: enc, has320: has320))
        }
        return out
    }

    private static func extractAutocompletePIDs(from data: Data, limit: Int) -> [String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        var pids: [String] = []
        var seen: Set<String> = []
        func push(_ raw: String) {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, clean.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }), seen.insert(clean).inserted {
                pids.append(clean)
            }
        }
        for section in ["topquery", "songs"] {
            if let list = (root[section] as? [String: Any])?["data"] as? [[String: Any]] {
                for item in list where (item["type"] as? String) == "song" {
                    if let id = item["id"] as? String { push(id) }
                }
            }
        }
        if let albums = (root["albums"] as? [String: Any])?["data"] as? [[String: Any]] {
            for alb in albums {
                if let raw = (alb["more_info"] as? [String: Any])?["song_pids"] as? String {
                    for p in raw.split(separator: ",") { push(String(p)) }
                }
            }
        }
        return Array(pids.prefix(limit))
    }

    private static func cache(_ items: [CachedSong]) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        for item in items { songCache[item.track.location] = item }
        if songCache.count > 256 {
            for k in Array(songCache.keys.prefix(64)) { songCache.removeValue(forKey: k) }
        }
    }

    private static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: max(Pref.wait, 10))
        for (k, v) in apiHeaders { req.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw Failure(message: "JioSaavn answered with HTTP \(status).") }
        return data
    }

    private static func probeReachable(_ url: URL) async -> Bool {
        var req = URLRequest(url: url, timeoutInterval: 6)
        for (k, v) in streamHeaders { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }
}
