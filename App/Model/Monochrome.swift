import Foundation
import Observation

/// Lossless FLAC streaming from Monochrome's Conductor v2 API, legacy Track Streamer, and Audio Relay servers.
/// Ported from `modules/monochrome/.../MonochromeModule.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class MonochromeStore {
    static let shared = MonochromeStore()

    private(set) var customServers: [Monochrome.Server] = []
    private(set) var hasSession = false
    private(set) var sessionExpiry: Date?

    var allServers: [Monochrome.Server] { customServers + [Monochrome.defaultServer] }

    private init() {
        customServers = Monochrome.loadCustomServers()
        refreshSessionState()
    }

    func refreshSessionState() {
        if let s = Monochrome.liveSession() {
            hasSession = true
            sessionExpiry = Date(timeIntervalSince1970: TimeInterval(s.expiresAt))
        } else {
            hasSession = false
            sessionExpiry = nil
        }
    }

    func addServer(link: String) async -> String? {
        let problem = await Monochrome.addServer(link: link)
        customServers = Monochrome.loadCustomServers()
        return problem
    }

    func removeServer(url: String) {
        Monochrome.removeServer(url: url)
        customServers = Monochrome.loadCustomServers()
    }

    func clearSession() {
        Monochrome.forgetSession()
        refreshSessionState()
    }
}

enum Monochrome {
    enum Kind: String, Codable, CaseIterable {
        case conductor = "Conductor"
        case streamer = "Streamer"
        case relay = "Relay"
    }

    struct Server: Codable, Hashable, Identifiable {
        var id: String { url }
        let url: String
        let kind: Kind
        let name: String
    }

    struct FlacInfo: Equatable {
        let bitsPerSample: Int
        let sampleRate: Int
        var hiRes: Bool { bitsPerSample > 16 || sampleRate > 48_000 }
        var shortLabel: String { hiRes ? "Hi-Res FLAC" : "FLAC" }
        var label: String {
            let rate = sampleRate % 1000 == 0
                ? "\(sampleRate / 1000)"
                : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), Double(sampleRate) / 1000.0)
            return "\(shortLabel) · \(bitsPerSample)-bit / \(rate) kHz"
        }
    }

    struct StreamResult {
        let url: URL
        let isFlac: Bool
        let flac: FlacInfo?
        let server: Server
    }

    struct Session: Equatable {
        let value: String
        let expiresAt: Int64
    }

    enum Failure: LocalizedError {
        case disabled
        case needsCheck
        case notFound
        case rateLimited(Int)
        case notFlac
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .disabled: "Monochrome is turned off or Offline mode is on."
            case .needsCheck: "Complete Monochrome's quick check in Settings › Modules › Monochrome (or add a custom server)."
            case .notFound: "No lossless stream found on Monochrome."
            case .rateLimited(let s): "Monochrome is busy. Try again in \(s)s."
            case .notFlac: "Monochrome's server did not return a FLAC stream."
            case .unavailable(let msg): msg
            }
        }
    }

    static let defaultServer = Server(url: "https://conductor.monochrome.st", kind: .conductor, name: "conductor.monochrome.st")
    static let checkURL = URL(string: "https://monochrome.st/challenge")!
    static let sessionURL = URL(string: "https://conductor.monochrome.st/session")!
    static let siteURL = URL(string: "https://monochrome.st")!
    static let donateURL = URL(string: "https://conductor.monochrome.st/donate/?message=From%20Mochy")!

    static let sessionHosts: Set<String> = [
        "conductor.monochrome.st",
        "apiv2.monochrome.st",
        "apiv2n2.monochrome.st",
        "search-api.monochrome.st",
        "tracks.monochrome.st",
        "senl.monochrome.st",
    ]

    private static let userAgent = "MochyIOS/1.0"
    private static let maxPlayAttempts = 3
    private static let noSessionSeconds: Int64 = 40 * 60
    private static let unreachableRetrySeconds: TimeInterval = 10 * 60

    private static let stateLock = NSLock()
    private static var rateLimitedUntil: [String: Date] = [:]
    private static var downUntil: [String: (reason: String, until: Date)] = [:]

    static var allowed: Bool { Pref.nodeMonochrome.on && !Pref.offline.on }

    /// True when Monochrome can immediately stream audio (either a live session exists or a custom server is configured).
    static var isReadyToPlay: Bool { allowed && (liveSession() != nil || !loadCustomServers().isEmpty) }

    static var allServers: [Server] { loadCustomServers() + [defaultServer] }

    /// Falls back to YouTube Music (no API key), JioSaavn (320 kbps AAC), or Audius (no API key) when a Monochrome track cannot open yet.
    static func fallbackSound(for track: Track, allowHLS: Bool = true) async -> (url: URL, length: TimeInterval, source: String, headers: [String: String], isHLS: Bool, contentLength: Int64?)? {
        let query = "\(track.title) \(track.artist.split(separator: ",").first ?? "")".trimmingCharacters(in: .whitespaces)
        let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
        if YouTubeMusic.allowed, let sound = try? await YouTubeMusic.sound(for: track, allowHLS: allowHLS) {
            return (sound.url, sound.length > 0 ? sound.length : track.duration, "YouTube", sound.headers, sound.isHLS, sound.contentLength)
        }
        if let js = await JioSaavn.fallbackStream(for: track) {
            return (js.url, js.length > 0 ? js.length : track.duration, "JioSaavn", js.headers, false, nil)
        }
        if Audius.allowed, let hits = try? await Audius.songs(query) {
            let pick = SongList.match(wanted, in: hits) ?? hits.first
            if let pick, let url = Audius.stream(pick.location) {
                return (url, pick.duration, "Audius", [:], false, nil)
            }
        }
        return nil
    }

    // MARK: Persistence

    static func loadCustomServers() -> [Server] {
        let raw = Pref.monochromeServers.text
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([Server].self, from: data) else { return [] }
        return list
    }

    static func saveCustomServers(_ servers: [Server]) {
        guard let data = try? JSONEncoder().encode(servers),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: Pref.monochromeServers.rawValue)
    }

    static func liveSession(now: Int64 = Int64(Date().timeIntervalSince1970)) -> Session? {
        guard let value = APIKey.monochromeSession.read(),
              let expStr = APIKey.monochromeSessionExpires.read(),
              let exp = Int64(expStr), exp > now else { return nil }
        return Session(value: value, expiresAt: exp)
    }

    static func saveSession(value: String, expiresAt: Int64) {
        APIKey.monochromeSession.save(value)
        APIKey.monochromeSessionExpires.save(String(expiresAt))
    }

    static func forgetSession() {
        APIKey.monochromeSession.save("")
        APIKey.monochromeSessionExpires.save("")
    }

    /// Trades a user-completed Turnstile token from the visible Monochrome check page for a Conductor session.
    static func exchangeCheckToken(_ token: String) async throws -> Session {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw Failure.needsCheck }
        var req = URLRequest(url: sessionURL, timeoutInterval: max(Pref.wait, 12))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["token": cleaned])
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 {
            let wait = recordRateLimit(defaultServer.url, response: response, data: data)
            throw Failure.rateLimited(wait)
        }
        guard (200...299).contains(status) else {
            throw Failure.unavailable("Monochrome declined the session check (\(status)).")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let value = obj?["session"] as? String ?? ""
        let now = Int64(Date().timeIntervalSince1970)
        let exp = (obj?["expires"] as? NSNumber)?.int64Value
        let expiresAt = (exp != nil && !value.isEmpty && exp! > now) ? exp! : (now + noSessionSeconds)
        saveSession(value: value, expiresAt: expiresAt)
        await MainActor.run { MonochromeStore.shared.refreshSessionState() }
        return Session(value: value, expiresAt: expiresAt)
    }

    // MARK: Search & Stream

    static func songs(_ query: String, limit: Int = 25) async throws -> [Track] {
        guard allowed else { throw Failure.disabled }
        let usable = usableServers()
        var sawNeedsCheck = false
        var lastError: Error?
        for server in usable {
            if rateLimitRemaining(server.url) > 0 { continue }
            do {
                let sessionValue = needsSession(server) ? liveSession()?.value : nil
                let req = try searchRequest(server: server, query: query, limit: limit, session: sessionValue)
                let (data, response) = try await URLSession.shared.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 401 && needsSession(server) {
                    forgetSession()
                    sawNeedsCheck = true
                    continue
                }
                if status == 429 {
                    _ = recordRateLimit(server.url, response: response, data: data)
                    continue
                }
                guard (200...299).contains(status) else {
                    lastError = Failure.unavailable("\(server.name) answered \(status)")
                    continue
                }
                clearDown(server.url)
                let found = parseTracks(kind: server.kind, data: data)
                return found.filter { !Pref.hides($0.artist) }
            } catch {
                markDown(server.url, reason: error.localizedDescription)
                lastError = error
            }
        }
        if sawNeedsCheck { throw Failure.needsCheck }
        throw lastError ?? Failure.unavailable("No Monochrome server answered.")
    }

    static func bestMatch(for track: Track) async throws -> Track? {
        let query = "\(track.artist.split(separator: ",").first ?? "") \(track.title)".trimmingCharacters(in: .whitespaces)
        let results = try await songs(query, limit: 10)
        return SongList.match(.init(title: track.title, artist: track.artist, list: ""), in: results)
    }

    static func stream(for track: Track) async throws -> StreamResult {
        guard allowed else { throw Failure.disabled }
        let usable = usableServers()
        var sawNeedsCheck = false
        var sawRateLimit = 0
        var sawNotFlac = false
        var sawNotFound = false

        for server in usable {
            let wait = rateLimitRemaining(server.url)
            if wait > 0 { sawRateLimit = max(sawRateLimit, wait); continue }
            do {
                let outcome = try await open(server: server, id: track.location)
                clearDown(server.url)
                return outcome
            } catch Failure.needsCheck {
                sawNeedsCheck = true
            } catch Failure.rateLimited(let s) {
                sawRateLimit = max(sawRateLimit, s)
            } catch Failure.notFlac {
                sawNotFlac = true
            } catch Failure.notFound {
                sawNotFound = true
            } catch {
                markDown(server.url, reason: error.localizedDescription)
            }
        }

        if sawNeedsCheck { throw Failure.needsCheck }
        if sawRateLimit > 0 { throw Failure.rateLimited(sawRateLimit) }
        if sawNotFlac { throw Failure.notFlac }
        if sawNotFound { throw Failure.notFound }
        throw Failure.unavailable("Monochrome servers could not open this stream.")
    }

    private static func open(server: Server, id: String) async throws -> StreamResult {
        switch server.kind {
        case .conductor:
            return try await openConductor(server: server, id: id)
        case .streamer:
            return try await openStreamer(server: server, id: id)
        case .relay:
            return try await openRelay(server: server, id: id)
        }
    }

    private static func openConductor(server: Server, id: String) async throws -> StreamResult {
        let gated = needsSession(server)
        let held = gated ? liveSession()?.value : nil
        if gated && held == nil { throw Failure.needsCheck }

        var failedRid: String?
        var sawNonFlac = false
        let wantQuality = Pref.monochromeQuality.text == "AAC" ? "high" : "lossless"

        for _ in 0..<maxPlayAttempts {
            var q = "q=\(wantQuality)"
            if let failedRid, !failedRid.isEmpty { q += "&failed=\(encode(failedRid))" }
            let rawURL = withSession("\(server.url)/v2/play/\(encode(id))?\(q)", session: held)
            guard let url = URL(string: rawURL) else { throw Failure.unavailable("Bad Conductor URL") }
            var req = URLRequest(url: url, timeoutInterval: Pref.wait)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && gated { forgetSession(); throw Failure.needsCheck }
            if status == 429 { throw Failure.rateLimited(recordRateLimit(server.url, response: response, data: data)) }
            if status == 404 { throw Failure.notFound }
            guard (200...299).contains(status),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let rawAudio = obj["url"] as? String, !rawAudio.isEmpty,
                  let audioURL = resolveURL(base: server.url, target: rawAudio) else {
                throw Failure.unavailable("\(server.name) returned \(status)")
            }
            let rid = obj["rid"] as? String
            let started = Date()
            var probe = URLRequest(url: audioURL, timeoutInterval: Pref.wait)
            probe.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            probe.setValue("bytes=0-41", forHTTPHeaderField: "Range")
            let (head, headResponse) = try await URLSession.shared.data(for: probe)
            let elapsedMs = max(Int(-started.timeIntervalSinceNow * 1000), 0)
            let headStatus = (headResponse as? HTTPURLResponse)?.statusCode ?? 0

            if headStatus == 429 {
                let wait = recordRateLimit(server.url, response: headResponse, data: head)
                if let rid { reportPlay(server: server, rid: rid, ok: false, ms: elapsedMs, lossless: false) }
                throw Failure.rateLimited(wait)
            }
            if (200...299).contains(headStatus) {
                if let info = flacInfo(head) {
                    if let rid { reportPlay(server: server, rid: rid, ok: true, ms: elapsedMs, lossless: true) }
                    return StreamResult(url: audioURL, isFlac: true, flac: info, server: server)
                }
                if wantQuality != "lossless" {
                    if let rid { reportPlay(server: server, rid: rid, ok: true, ms: elapsedMs, lossless: false) }
                    return StreamResult(url: audioURL, isFlac: false, flac: nil, server: server)
                }
                sawNonFlac = true
            }
            if let rid {
                reportPlay(server: server, rid: rid, ok: false, ms: elapsedMs, lossless: false)
                failedRid = rid
            } else {
                break
            }
        }
        throw sawNonFlac ? Failure.notFlac : Failure.unavailable("\(server.name) gave no playable stream.")
    }

    private static func openStreamer(server: Server, id: String) async throws -> StreamResult {
        let gated = needsSession(server)
        let held = gated ? liveSession()?.value : nil
        if gated && held == nil { throw Failure.needsCheck }
        let raw = withSession("\(server.url)/track/\(encode(id))", session: held)
        guard let url = URL(string: raw) else { throw Failure.unavailable("Bad Streamer URL") }
        var probe = URLRequest(url: url, timeoutInterval: Pref.wait)
        probe.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        probe.setValue("bytes=0-41", forHTTPHeaderField: "Range")
        let (head, response) = try await URLSession.shared.data(for: probe)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && gated { forgetSession(); throw Failure.needsCheck }
        if status == 429 { throw Failure.rateLimited(recordRateLimit(server.url, response: response, data: head)) }
        guard (200...299).contains(status) else { throw Failure.unavailable("\(server.name) answered \(status)") }
        guard let info = flacInfo(head) else { throw Failure.notFlac }
        return StreamResult(url: url, isFlac: true, flac: info, server: server)
    }

    private static func openRelay(server: Server, id: String) async throws -> StreamResult {
        guard let url = URL(string: "\(server.url)/s/\(encode(id))?q=flac") else { throw Failure.unavailable("Bad Relay URL") }
        var probe = URLRequest(url: url, timeoutInterval: Pref.wait)
        probe.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        probe.setValue("relay/2", forHTTPHeaderField: "X-Relay-Client")
        probe.setValue("bytes=0-41", forHTTPHeaderField: "Range")
        let (head, response) = try await URLSession.shared.data(for: probe)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let streamLink = http.value(forHTTPHeaderField: "X-Relay-Stream"),
              let origin = originOf(server.url),
              streamLink.hasPrefix(origin + "/"),
              let streamURL = URL(string: streamLink) else {
            throw Failure.unavailable("\(server.name) relay gave no stream.")
        }
        guard let info = flacInfo(head) else { throw Failure.notFlac }
        return StreamResult(url: streamURL, isFlac: true, flac: info, server: server)
    }

    private static func reportPlay(server: Server, rid: String, ok: Bool, ms: Int, lossless: Bool) {
        guard let url = URL(string: "\(server.url)/v2/report/\(encode(rid))") else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["ok": ok, "ms": ms, "lossless": lossless])
        Task.detached(priority: .utility) {
            var req = URLRequest(url: url, timeoutInterval: 8)
            req.httpMethod = "POST"
            req.setValue("text/plain", forHTTPHeaderField: "Content-Type")
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.httpBody = body
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    // MARK: Parsing

    static func parseTracks(kind: Kind, data: Data) -> [Track] {
        switch kind {
        case .conductor, .streamer: return parseConductorTracks(data)
        case .relay: return parseRelayTracks(data)
        }
    }

    static func parseConductorTracks(_ data: Data) -> [Track] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["tracks"] as? [[String: Any]] else { return [] }
        var seen: Set<String> = []
        return rows.compactMap { row -> Track? in
            if let playable = row["playable"] as? Bool, !playable { return nil }
            let rawID = stringValue(row["trackId"]) ?? stringValue(row["id"])
            guard let id = rawID, !id.isEmpty, seen.insert(id).inserted,
                  let title = row["title"] as? String, !title.isEmpty else { return nil }
            var artists = (row["artistNames"] as? [String])?.filter { !$0.isEmpty } ?? []
            if artists.isEmpty, let artistObjs = row["artists"] as? [[String: Any]] {
                artists = artistObjs.compactMap { ($0["displayName"] as? String) ?? ($0["name"] as? String) }.filter { !$0.isEmpty }
            }
            if artists.isEmpty, let single = row["artist"] as? String, !single.isEmpty {
                artists = [single]
            }
            let artist = artists.joined(separator: ", ")
            let album = (row["albumTitle"] as? String) ?? (row["releaseTitle"] as? String) ?? (row["album"] as? String) ?? ""
            let rawDur = (row["duration"] as? NSNumber)?.doubleValue ?? 0
            let seconds = rawDur > 10_000 ? rawDur / 1000.0 : rawDur
            let artwork = coverURL(from: row)
            return Track(id: "mc-\(id)", title: title, artist: artist.isEmpty ? "Unknown artist" : artist,
                         album: album, duration: seconds, source: .monochrome, location: id,
                         artwork: artwork, format: "FLAC")
        }
    }

    static func parseRelayTracks(_ data: Data) -> [Track] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else { return [] }
        var seen: Set<String> = []
        return rows.compactMap { row -> Track? in
            guard let id = stringValue(row["id"]), !id.isEmpty, seen.insert(id).inserted,
                  let title = row["title"] as? String, !title.isEmpty else { return nil }
            let rawArtist = (row["artist"] as? String) ?? ""
            // Split bare '&' between artists without breaking "Simon & Garfunkel".
            let artist = rawArtist.replacingOccurrences(of: "(?<! )&(?! )", with: ", ", options: .regularExpression)
            let album = (row["album"] as? String) ?? ""
            let rawDur = (row["duration"] as? NSNumber)?.doubleValue ?? 0
            let seconds = rawDur > 10_000 ? rawDur / 1000.0 : rawDur
            let artwork = coverURL(from: row)
            return Track(id: "mc-\(id)", title: title, artist: artist.isEmpty ? "Unknown artist" : artist,
                         album: album, duration: seconds, source: .monochrome, location: id,
                         artwork: artwork, format: "FLAC")
        }
    }

    private static func coverURL(from row: [String: Any]) -> String {
        if let direct = row["coverUrl"] as? String, direct.hasPrefix("https://") { return direct }
        if let direct = row["artwork"] as? String, direct.hasPrefix("https://") { return direct }
        if let uuid = (row["albumCover"] as? String) ?? (row["cover"] as? String), !uuid.isEmpty {
            if uuid.hasPrefix("https://") { return uuid }
            let path = uuid.replacingOccurrences(of: "-", with: "/")
            return "https://resources.tidal.com/images/\(path)/640x640.jpg"
        }
        return ""
    }

    /// Parses the FLAC header (`fLaC` magic + STREAMINFO block) for bit depth and sample rate.
    static func flacInfo(_ data: Data) -> FlacInfo? {
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43 else { return nil }
        guard bytes.count >= 26 else { return FlacInfo(bitsPerSample: 16, sampleRate: 44_100) }
        // STREAMINFO payload begins at byte 8 (4-byte "fLaC" + 4-byte metadata block header).
        // Bytes 10..13 inside STREAMINFO (bytes 18..21 overall): 20 bits sampleRate, 3 bits channels-1, 5 bits bps-1.
        let b10 = Int(bytes[18]), b11 = Int(bytes[19]), b12 = Int(bytes[20]), b13 = Int(bytes[21])
        let sampleRate = (b10 << 12) | (b11 << 4) | (b12 >> 4)
        let bits = (((b12 & 0x01) << 4) | (b13 >> 4)) + 1
        guard (8_000...768_000).contains(sampleRate), (8...32).contains(bits) else {
            return FlacInfo(bitsPerSample: 16, sampleRate: 44_100)
        }
        return FlacInfo(bitsPerSample: bits, sampleRate: sampleRate)
    }

    // MARK: Custom Server Discovery

    /// Adds a Monochrome server (direct API URL or site URL whose HTML/JS scripts reveal its Conductor/Streamer/Relay).
    /// Returns nil on success or a human-readable error message.
    static func addServer(link: String) async -> String? {
        guard let (base, origin) = linkParts(link) else { return "That doesn't look like a valid link." }
        var found: Server?
        for candidate in Array(Set([base, origin])) {
            if let direct = await identify(base: candidate) { found = direct; break }
        }
        if found == nil {
            if let page = await fetchText(origin) {
                if var discovered = await discoverServer(origin: origin, html: page) {
                    discovered = Server(url: discovered.url, kind: discovered.kind, name: hostOf(origin))
                    found = discovered
                }
            } else {
                return "Could not reach that server."
            }
        }
        guard let server = found else { return "No Monochrome Conductor, Streamer, or Relay API was found there." }
        let existing = allServers
        if existing.contains(where: { $0.url == server.url }) { return "This server is already added." }
        var custom = loadCustomServers()
        custom.append(server)
        saveCustomServers(custom)
        clearDown(server.url)
        return nil
    }

    static func removeServer(url: String) {
        let updated = loadCustomServers().filter { $0.url != url }
        saveCustomServers(updated)
        clearDown(url)
    }

    static func identify(base: String) async -> Server? {
        for kind in Kind.allCases {
            let server = Server(url: base, kind: kind, name: hostOf(base))
            guard let req = try? searchRequest(server: server, query: "test", limit: 1),
                  let (data, response) = try? await URLSession.shared.data(for: req),
                  let status = (response as? HTTPURLResponse)?.statusCode,
                  (200...299).contains(status),
                  answersSearch(kind: kind, data: data) else { continue }
            return server
        }
        return nil
    }

    static func answersSearch(kind: Kind, data: Data) -> Bool {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        switch kind {
        case .conductor, .streamer: return obj["tracks"] is [Any]
        case .relay: return obj["data"] is [Any]
        }
    }

    private static func discoverServer(origin: String, html: String) async -> Server? {
        let linkRegex = /https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)+/
        var candidates = html.matches(of: linkRegex).map { String($0.0) }
        let scriptRegex = /<script[^>]+src=["']([^"']+)["']/
        let preloadRegex = /<link[^>]+rel=["']modulepreload["'][^>]+href=["']([^"']+)["']/
        let refs = html.matches(of: scriptRegex).map { String($0.1) } + html.matches(of: preloadRegex).map { String($0.1) }
        var scriptURLs: [String] = []
        for ref in refs {
            if let resolved = resolveURL(base: origin, target: ref)?.absoluteString,
               resolved.hasPrefix(origin + "/"), !scriptURLs.contains(resolved) {
                scriptURLs.append(resolved)
                if scriptURLs.count >= 8 { break }
            }
        }
        for scriptURL in scriptURLs {
            if let js = await fetchText(scriptURL) {
                candidates += js.matches(of: linkRegex).map { String($0.0) }
            }
        }
        var filtered: [String] = []
        for link in candidates {
            let h = hostOf(link)
            if (h.hasPrefix("conductor.") || h.hasPrefix("tracks.") || h.contains("relay")), !filtered.contains(link) {
                filtered.append(link)
                if filtered.count >= 8 { break }
            }
        }
        for candidate in filtered {
            if let server = await identify(base: candidate) { return server }
        }
        return nil
    }

    static func linkParts(_ raw: String) -> (base: String, origin: String)? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "%20")
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && Pref.allowHttp.on),
              let host = url.host(), !host.isEmpty else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        let origin = "\(scheme)://\(host)\(port)"
        let path = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = path.isEmpty ? origin : "\(origin)/\(path)"
        return (base, origin)
    }

    // MARK: Helpers

    private static func searchRequest(server: Server, query: String, limit: Int, session: String? = nil) throws -> URLRequest {
        let raw: String = switch server.kind {
        case .conductor: withSession("\(server.url)/catalog/search/tracks?q=\(encode(query))&limit=\(limit)", session: session)
        case .streamer: withSession("\(server.url)/search/tracks?q=\(encode(query))&limit=\(limit)", session: session)
        case .relay: "\(server.url)/search?q=\(encode(query))&n=\(limit)"
        }
        guard let url = URL(string: raw) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: Pref.wait)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if server.kind == .relay { req.setValue("relay/2", forHTTPHeaderField: "X-Relay-Client") }
        return req
    }

    private static func fetchText(_ urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: Pref.wait)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let status = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(status) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func needsSession(_ server: Server) -> Bool { sessionHosts.contains(hostOf(server.url)) }

    private static func withSession(_ url: String, session: String?) -> String {
        guard let session, !session.isEmpty else { return url }
        return "\(url)\(url.contains("?") ? "&" : "?")s=\(encode(session))"
    }

    private static func resolveURL(base: String, target: String) -> URL? {
        if let abs = URL(string: target), abs.scheme != nil { return abs }
        guard let baseURL = URL(string: base + "/") else { return nil }
        return URL(string: target, relativeTo: baseURL)?.absoluteURL
    }

    private static func hostOf(_ urlString: String) -> String { URL(string: urlString)?.host() ?? "" }

    private static func originOf(_ urlString: String) -> String? {
        guard let url = URL(string: urlString), let scheme = url.scheme, let host = url.host() else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }

    private static func encode(_ text: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=?/:")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    private static func usableServers() -> [Server] {
        let all = allServers
        let healthy = all.filter { downReason($0.url) == nil }
        return healthy.isEmpty ? all : healthy
    }

    private static func recordRateLimit(_ serverURL: String, response: URLResponse, data: Data) -> Int {
        var wait = 5
        if let http = response as? HTTPURLResponse,
           let header = http.value(forHTTPHeaderField: "Retry-After"),
           let parsed = Int(header.trimmingCharacters(in: .whitespaces)) {
            wait = parsed
        } else if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let parsed = (obj["retryAfter"] as? NSNumber)?.intValue {
            wait = parsed
        }
        wait = min(max(wait, 1), 300)
        stateLock.lock()
        let until = Date().addingTimeInterval(TimeInterval(wait))
        if let prev = rateLimitedUntil[serverURL] { rateLimitedUntil[serverURL] = max(prev, until) }
        else { rateLimitedUntil[serverURL] = until }
        stateLock.unlock()
        return wait
    }

    private static func rateLimitRemaining(_ serverURL: String) -> Int {
        stateLock.lock(); defer { stateLock.unlock() }
        guard let until = rateLimitedUntil[serverURL] else { return 0 }
        let left = until.timeIntervalSinceNow
        if left <= 0 { rateLimitedUntil.removeValue(forKey: serverURL); return 0 }
        return Int(ceil(left))
    }

    private static func markDown(_ serverURL: String, reason: String) {
        stateLock.lock()
        downUntil[serverURL] = (reason, Date().addingTimeInterval(unreachableRetrySeconds))
        stateLock.unlock()
    }

    private static func clearDown(_ serverURL: String) {
        stateLock.lock()
        downUntil.removeValue(forKey: serverURL)
        stateLock.unlock()
    }

    private static func downReason(_ serverURL: String) -> String? {
        stateLock.lock(); defer { stateLock.unlock() }
        guard let entry = downUntil[serverURL] else { return nil }
        if entry.until.timeIntervalSinceNow <= 0 { downUntil.removeValue(forKey: serverURL); return nil }
        return entry.reason
    }
}
