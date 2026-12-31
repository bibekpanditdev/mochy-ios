import CryptoKit
import Foundation
import Observation

/// Last.fm & Libre.fm Audioscrobbler 2.0 client with MD5 request signing, Now Playing, offline retry queue, and Love sync.
/// Ported from `providers/lastfm/.../Audioscrobbler.kt` in `realidkroo/Mochy-Music`.
enum ScrobbleService: String, CaseIterable, Identifiable {
    case lastFm = "Last.fm"
    case libreFm = "Libre.fm"

    var id: String { rawValue }
    var apiRoot: URL { URL(string: self == .lastFm ? "https://ws.audioscrobbler.com/2.0/" : "https://libre.fm/2.0/")! }
    var signsInWithToken: Bool { self == .libreFm }
    var enabledPref: Pref { self == .lastFm ? .lastFmEnabled : .libreFmEnabled }
    var sessionKeyStorage: APIKey { self == .lastFm ? .lastFmSession : .libreFmSession }
    var userStorage: APIKey { self == .lastFm ? .lastFmUser : .libreFmUser }
    var registerURL: URL { URL(string: self == .lastFm ? "https://www.last.fm/api/account/create" : "https://libre.fm/register.php")! }
}

struct AudioscrobblerError: LocalizedError {
    let code: Int
    let message: String
    var errorDescription: String? { message }

    var isSignedOut: Bool { code == 9 }
    var isWrongLogin: Bool { code == 4 }
    var isRejected: Bool { code == 6 || code == 7 }
    var isTemporary: Bool { [-1, 8, 11, 16, 29].contains(code) }
}

struct PendingScrobble: Codable, Equatable {
    let service: String
    let artist: String
    let track: String
    let album: String?
    let durationSeconds: Int?
    let startedAt: Int64
}

@MainActor @Observable
final class ScrobbleManager {
    static let shared = ScrobbleManager()

    private(set) var lastFmUser: String?
    private(set) var libreFmUser: String?
    private(set) var pendingCount = 0

    private static let queueKey = "pendingAudioscrobbles"
    /// GNU FM / Libre.fm does not enforce key registration, only requires non-empty key/secret for MD5 signature.
    private static let libreFmDefaultKey = "mochy-ios-audioscrobbler-client"
    private static let libreFmDefaultSecret = "mochy-ios-audioscrobbler-secret"

    private init() {
        refreshState()
    }

    func refreshState() {
        lastFmUser = APIKey.lastFmUser.read()
        libreFmUser = APIKey.libreFmUser.read()
        pendingCount = loadQueue().count
    }

    func isConnected(_ service: ScrobbleService) -> Bool {
        service.sessionKeyStorage.read()?.isEmpty == false
    }

    func username(for service: ScrobbleService) -> String? {
        service == .lastFm ? lastFmUser : libreFmUser
    }

    /// Optional build-time Last.fm credentials injected from Info.plist / CI secrets (never hardcoded in source).
    static var bundledLastFmKey: String {
        (Bundle.main.infoDictionary?["MochyLastFmApiKey"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var bundledLastFmSecret: String {
        (Bundle.main.infoDictionary?["MochyLastFmSecret"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var hasBundledLastFmCredentials: Bool { !bundledLastFmKey.isEmpty && !bundledLastFmSecret.isEmpty }

    func signIn(service: ScrobbleService, username: String, password: String, apiKey: String = "", secret: String = "") async throws -> String {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !password.isEmpty else {
            throw AudioscrobblerError(code: 4, message: "Enter your username and password.")
        }
        let key: String, sec: String
        if service == .lastFm {
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedSec = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            key = trimmedKey.isEmpty ? Self.bundledLastFmKey : trimmedKey
            sec = trimmedSec.isEmpty ? Self.bundledLastFmSecret : trimmedSec
            guard !key.isEmpty, !sec.isEmpty else {
                throw AudioscrobblerError(code: 6, message: "Last.fm's API requires an API key & shared secret (or use Libre.fm with just username & password).")
            }
            if !trimmedKey.isEmpty && !trimmedSec.isEmpty {
                APIKey.lastFmKey.save(trimmedKey)
                APIKey.lastFmSecret.save(trimmedSec)
            }
        } else {
            key = Self.libreFmDefaultKey
            sec = Self.libreFmDefaultSecret
        }

        let session = try await AudioscrobblerClient.getMobileSession(
            service: service, username: user, password: password, apiKey: key, secret: sec
        )
        service.sessionKeyStorage.save(session.key)
        service.userStorage.save(session.name)
        Prefs.shared.set(service.enabledPref, true)
        refreshState()
        return session.name
    }

    func signOut(_ service: ScrobbleService) {
        service.sessionKeyStorage.save("")
        service.userStorage.save("")
        Prefs.shared.set(service.enabledPref, false)
        refreshState()
    }

    func updateNowPlaying(_ track: Track) {
        guard track.source != .demo, !Pref.offline.on else { return }
        for service in ScrobbleService.allCases {
            guard service.enabledPref.on, let (sk, key, secret) = credentials(for: service) else { continue }
            Task.detached(priority: .utility) {
                try? await AudioscrobblerClient.updateNowPlaying(
                    service: service, sessionKey: sk, apiKey: key, secret: secret, track: track
                )
            }
        }
    }

    func scrobble(_ track: Track, heard seconds: TimeInterval, startedAt: Date) {
        guard track.source != .demo, ListenBrainz.counts(seconds, of: track.duration) else { return }
        let timestamp = Int64(startedAt.timeIntervalSince1970)
        for service in ScrobbleService.allCases {
            guard service.enabledPref.on, let (sk, key, secret) = credentials(for: service) else { continue }
            let item = PendingScrobble(
                service: service.rawValue,
                artist: track.artist,
                track: track.title,
                album: track.album.isEmpty ? nil : track.album,
                durationSeconds: track.duration > 0 ? Int(track.duration.rounded()) : nil,
                startedAt: timestamp
            )
            if Pref.offline.on {
                enqueue(item)
                continue
            }
            Task {
                do {
                    try await AudioscrobblerClient.scrobble(service: service, sessionKey: sk, apiKey: key, secret: secret, batch: [item])
                    await flushPending(for: service)
                } catch let err as AudioscrobblerError {
                    if err.isSignedOut { signOut(service) }
                    else if err.isTemporary { enqueue(item) }
                } catch {
                    enqueue(item)
                }
            }
        }
    }

    func syncLove(_ track: Track, loved: Bool) {
        guard track.source != .demo, !Pref.offline.on, Pref.lastFmLoveSync.on else { return }
        for service in ScrobbleService.allCases {
            guard service.enabledPref.on, let (sk, key, secret) = credentials(for: service) else { continue }
            Task.detached(priority: .utility) {
                try? await AudioscrobblerClient.love(
                    service: service, sessionKey: sk, apiKey: key, secret: secret,
                    artist: track.artist, track: track.title, loved: loved
                )
            }
        }
    }

    func flushPending(for service: ScrobbleService) async {
        guard !Pref.offline.on, let (sk, key, secret) = credentials(for: service) else { return }
        var queue = loadQueue()
        let matching = queue.filter { $0.service == service.rawValue }
        guard !matching.isEmpty else { return }
        let batch = Array(matching.prefix(AudioscrobblerClient.maxBatch))
        do {
            try await AudioscrobblerClient.scrobble(service: service, sessionKey: sk, apiKey: key, secret: secret, batch: batch)
            let sent = Set(batch.map { "\($0.service)|\($0.startedAt)|\($0.track)" })
            queue.removeAll { sent.contains("\($0.service)|\($0.startedAt)|\($0.track)") }
            saveQueue(queue)
        } catch let err as AudioscrobblerError where err.isRejected {
            let bad = Set(batch.map { "\($0.service)|\($0.startedAt)|\($0.track)" })
            queue.removeAll { bad.contains("\($0.service)|\($0.startedAt)|\($0.track)") }
            saveQueue(queue)
        } catch {
            // Keep queued for next opportunity.
        }
    }

    private func credentials(for service: ScrobbleService) -> (sessionKey: String, apiKey: String, secret: String)? {
        guard let sk = service.sessionKeyStorage.read(), !sk.isEmpty else { return nil }
        if service == .lastFm {
            let k = APIKey.lastFmKey.read().flatMap { $0.isEmpty ? nil : $0 } ?? Self.bundledLastFmKey
            let s = APIKey.lastFmSecret.read().flatMap { $0.isEmpty ? nil : $0 } ?? Self.bundledLastFmSecret
            guard !k.isEmpty, !s.isEmpty else { return nil }
            return (sk, k, s)
        }
        return (sk, Self.libreFmDefaultKey, Self.libreFmDefaultSecret)
    }

    private func enqueue(_ item: PendingScrobble) {
        var queue = loadQueue()
        queue.append(item)
        if queue.count > 500 { queue = Array(queue.suffix(500)) }
        saveQueue(queue)
    }

    private func loadQueue() -> [PendingScrobble] {
        guard let data = UserDefaults.standard.data(forKey: Self.queueKey),
              let list = try? JSONDecoder().decode([PendingScrobble].self, from: data) else { return [] }
        return list
    }

    private func saveQueue(_ list: [PendingScrobble]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: Self.queueKey)
        }
        pendingCount = list.count
    }
}

enum AudioscrobblerClient {
    static let maxBatch = 50

    struct Session: Equatable {
        let name: String
        let key: String
    }

    /// Audioscrobbler 2.0 MD5 signature: sorted key+value concatenation + secret, excluding `format` and `callback`.
    static func signature(_ params: [String: String], secret: String) -> String {
        let base = params.keys
            .filter { $0 != "format" && $0 != "callback" }
            .sorted()
            .map { $0 + (params[$0] ?? "") }
            .joined() + secret
        return md5(base)
    }

    static func md5(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func libreAuthToken(username: String, password: String) -> String {
        md5(username.lowercased() + md5(password))
    }

    static func getMobileSession(service: ScrobbleService, username: String, password: String, apiKey: String, secret: String) async throws -> Session {
        var params = ["username": username]
        if service.signsInWithToken {
            params["authToken"] = libreAuthToken(username: username, password: password)
        } else {
            params["password"] = password
        }
        let json = try await call(service: service, method: "auth.getMobileSession", params: params, apiKey: apiKey, secret: secret, sessionKey: nil)
        guard let session = json["session"] as? [String: Any],
              let name = session["name"] as? String,
              let key = session["key"] as? String else {
            throw AudioscrobblerError(code: -1, message: "Unreadable session response from \(service.rawValue).")
        }
        return Session(name: name, key: key)
    }

    static func updateNowPlaying(service: ScrobbleService, sessionKey: String, apiKey: String, secret: String, track: Track) async throws {
        var params: [String: String] = ["artist": track.artist, "track": track.title]
        if !track.album.isEmpty { params["album"] = track.album }
        if track.duration > 0 { params["duration"] = String(Int(track.duration.rounded())) }
        _ = try await call(service: service, method: "track.updateNowPlaying", params: params, apiKey: apiKey, secret: secret, sessionKey: sessionKey)
    }

    static func scrobble(service: ScrobbleService, sessionKey: String, apiKey: String, secret: String, batch: [PendingScrobble]) async throws {
        guard !batch.isEmpty else { return }
        var params: [String: String] = [:]
        for (i, item) in batch.prefix(maxBatch).enumerated() {
            params["artist[\(i)]"] = item.artist
            params["track[\(i)]"] = item.track
            if let album = item.album, !album.isEmpty { params["album[\(i)]"] = album }
            if let dur = item.durationSeconds, dur > 0 { params["duration[\(i)]"] = String(dur) }
            params["timestamp[\(i)]"] = String(item.startedAt)
        }
        _ = try await call(service: service, method: "track.scrobble", params: params, apiKey: apiKey, secret: secret, sessionKey: sessionKey)
    }

    static func love(service: ScrobbleService, sessionKey: String, apiKey: String, secret: String, artist: String, track: String, loved: Bool) async throws {
        _ = try await call(
            service: service,
            method: loved ? "track.love" : "track.unlove",
            params: ["artist": artist, "track": track],
            apiKey: apiKey,
            secret: secret,
            sessionKey: sessionKey
        )
    }

    private static func call(service: ScrobbleService, method: String, params: [String: String], apiKey: String, secret: String, sessionKey: String?) async throws -> [String: Any] {
        var signed = params
        signed["method"] = method
        signed["api_key"] = apiKey
        if let sessionKey { signed["sk"] = sessionKey }
        let sig = signature(signed, secret: secret)

        var bodyParams = signed
        bodyParams["api_sig"] = sig
        bodyParams["format"] = "json"

        var req = URLRequest(url: service.apiRoot, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Mochy", forHTTPHeaderField: "User-Agent")
        req.httpBody = formEncode(bodyParams).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let errVal = obj?["error"] {
            let code = (errVal as? Int) ?? Int("\(errVal)") ?? -1
            let msg = (obj?["message"] as? String) ?? "Error \(code)"
            throw AudioscrobblerError(code: code, message: msg)
        }
        guard (200...299).contains(status), let obj else {
            throw AudioscrobblerError(code: -1, message: "\(service.rawValue) answered \(status).")
        }
        return obj
    }

    private static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}
