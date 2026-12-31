import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import UIKit

/// Discord Rich Presence over Discord Gateway v9 + OAuth2 PKCE (and manual token fallback).
/// Ported from `discord/{DiscordGateway,DiscordAuth,DiscordPresence,PresenceActivity}.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class DiscordRPC {
    static let shared = DiscordRPC()

    enum ConnectionState: String {
        case off = "Off"
        case idle = "Idle"
        case connecting = "Connecting…"
        case live = "Live"
        case retrying = "Reconnecting…"
    }

    struct Profile: Codable, Equatable {
        let id: String
        let username: String
        let globalName: String?
        let avatar: String?

        var displayName: String { (globalName?.isEmpty == false ? globalName! : username) }
        var avatarURL: URL? {
            guard let avatar, !avatar.isEmpty else { return nil }
            return URL(string: "https://cdn.discordapp.com/avatars/\(id)/\(avatar).png?size=128")
        }
    }

    struct Activity: Equatable {
        let kind: String // "Listening" (type 2) or "Playing" (type 0)
        let name: String
        let details: String?
        let detailsURL: String?
        let state: String?
        let largeImageURL: String?
        let largeText: String?
        let startMs: Int64?
        let endMs: Int64?
        let buttons: [(label: String, url: String)]

        var discordType: Int { kind == "Playing" ? 0 : 2 }

        static func == (lhs: Activity, rhs: Activity) -> Bool {
            lhs.kind == rhs.kind && lhs.name == rhs.name && lhs.details == rhs.details &&
            lhs.detailsURL == rhs.detailsURL && lhs.state == rhs.state &&
            lhs.largeImageURL == rhs.largeImageURL && lhs.largeText == rhs.largeText &&
            lhs.startMs == rhs.startMs && lhs.endMs == rhs.endMs &&
            lhs.buttons.count == rhs.buttons.count &&
            zip(lhs.buttons, rhs.buttons).allSatisfy { $0.label == $1.label && $0.url == $1.url }
        }

        func looksLike(_ other: Activity?) -> Bool {
            guard let other else { return false }
            func near(_ a: Int64?, _ b: Int64?) -> Bool {
                if a == nil && b == nil { return true }
                guard let a, let b else { return false }
                return abs(a - b) < 2_500
            }
            return kind == other.kind && name == other.name && details == other.details &&
                   detailsURL == other.detailsURL && state == other.state &&
                   largeImageURL == other.largeImageURL && largeText == other.largeText &&
                   near(startMs, other.startMs) && near(endMs, other.endMs) &&
                   buttons.count == other.buttons.count &&
                   zip(buttons, other.buttons).allSatisfy { $0.label == $1.label && $0.url == $1.url }
        }

        func toJSON(applicationID: String, largeAsset: String?) -> [String: Any] {
            var obj: [String: Any] = [
                "name": name,
                "type": discordType,
            ]
            if !applicationID.isEmpty { obj["application_id"] = applicationID }
            if let details { obj["details"] = details }
            if let detailsURL { obj["details_url"] = detailsURL }
            if let state { obj["state"] = state }
            if let startMs {
                var ts: [String: Any] = ["start": startMs]
                if let endMs { ts["end"] = endMs }
                obj["timestamps"] = ts
            }
            if let largeAsset {
                var assets: [String: Any] = ["large_image": largeAsset]
                if let largeText { assets["large_text"] = largeText }
                obj["assets"] = assets
            }
            if !buttons.isEmpty {
                obj["buttons"] = buttons.map(\.label)
                obj["metadata"] = ["button_urls": buttons.map(\.url)]
            }
            return obj
        }

        /// Substitutes `{title}`, `{artist}`, `{album}`, `{format}` tokens cleanly and clamps to Discord's 128-char limit.
        static func renderTemplate(_ template: String, track: Track, maxLength: Int = 128) -> String? {
            let rendered = template
                .replacingOccurrences(of: "{title}", with: track.title)
                .replacingOccurrences(of: "{artist}", with: track.artist)
                .replacingOccurrences(of: "{album}", with: track.album)
                .replacingOccurrences(of: "{format}", with: track.format.isEmpty ? "Audio" : track.format)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rendered.isEmpty else { return nil }
            if rendered.count <= maxLength { return rendered }
            return String(rendered.prefix(maxLength - 1)) + "…"
        }

        static func build(track: Track, isPlaying: Bool, position: TimeInterval, rate: Float, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Activity {
            let kind = Pref.discordKind.text.isEmpty ? "Listening" : Pref.discordKind.text
            let detailsTpl = Pref.discordDetails.text.isEmpty ? "{title}" : Pref.discordDetails.text
            let stateTpl = Pref.discordState.text.isEmpty ? "by {artist}" : Pref.discordState.text
            let showTimes = Pref.discordTimestamps.on && isPlaying && track.duration > 0
            let speed = Double(max(rate, 0.1))
            let startMs: Int64? = showTimes ? nowMs - Int64((position / speed) * 1000.0) : nil
            let endMs: Int64? = (showTimes && kind == "Listening") ? startMs.map { $0 + Int64((track.duration / speed) * 1000.0) } : nil
            let detailsURL: String? = switch track.source {
            case .tube, .youtube: "https://music.youtube.com/watch?v=\(track.location)"
            case .monochrome: "https://tidal.com/browse/track/\(track.location)"
            case .jioSaavn: "https://www.jiosaavn.com/song/_/\(track.location)"
            default: nil
            }
            var buttons: [(label: String, url: String)] = []
            if Pref.discordButtons.on {
                if let url = detailsURL {
                    let label = switch track.source {
                    case .monochrome: "Listen on TIDAL"
                    case .jioSaavn: "Listen on JioSaavn"
                    default: "Listen on YouTube Music"
                    }
                    buttons.append((label: label, url: url))
                }
                buttons.append((label: "Get Mochy", url: "https://github.com/realidkroo/Mochy-Music"))
            }
            let art = track.artwork.hasPrefix("https://") ? track.artwork : nil
            return Activity(
                kind: kind,
                name: "Mochy",
                details: renderTemplate(detailsTpl, track: track),
                detailsURL: detailsURL,
                state: renderTemplate(stateTpl, track: track),
                largeImageURL: art,
                largeText: track.album.isEmpty ? track.title : track.album,
                startMs: startMs,
                endMs: endMs,
                buttons: buttons
            )
        }
    }

    private(set) var connection = ConnectionState.off
    private(set) var profile: Profile?
    private(set) var signedIn = false
    private(set) var lastError: String?
    private(set) var currentPreview: Activity?

    @ObservationIgnored private var gateway: DiscordGatewayClient?
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var currentTrack: Track?
    @ObservationIgnored private var currentPlaying = false
    @ObservationIgnored private var currentPosition: TimeInterval = 0
    @ObservationIgnored private var currentRate: Float = 1
    @ObservationIgnored private var pausedSince: Date?
    @ObservationIgnored private var lastSent: Activity?
    @ObservationIgnored private var recentSends: [Date] = []
    @ObservationIgnored private var externalAssets: [String: String] = [:]
    @ObservationIgnored private var refusedAssets: Set<String> = []
    @ObservationIgnored private var authSession: ASWebAuthenticationSession?
    @ObservationIgnored private let anchor = WebAuthAnchor()

    static let redirectURI = "mochy-socials://signed-in"
    static let scopes = "openid identify sdk.social_layer_presence"
    private static let keepPausedSeconds: TimeInterval = 10 * 60
    private static let burstLimit = 5
    private static let burstWindow: TimeInterval = 20

    private init() {
        signedIn = (APIKey.discordToken.read()?.isEmpty == false)
        if let raw = UserDefaults.standard.data(forKey: "discordProfileCache"),
           let cached = try? JSONDecoder().decode(Profile.self, from: raw) {
            profile = cached
        }
    }

    // MARK: Auth (OAuth2 PKCE + manual token)

    func saveClientID(_ id: String) {
        APIKey.discordClientId.save(id.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static var bundledClientID: String {
        (Bundle.main.infoDictionary?["MochyDiscordClientId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func clientID() -> String {
        if let saved = APIKey.discordClientId.read(), !saved.isEmpty { return saved }
        return Self.bundledClientID
    }

    func signInWithOAuth() async {
        let cid = clientID()
        guard !cid.isEmpty else {
            lastError = "Enter your Discord Application Client ID first (from Discord Developer Portal › OAuth2)."
            return
        }
        lastError = nil
        let state = Self.randomBase64URL(24)
        let verifier = Self.randomBase64URL(64)
        let challenge = Self.pkceChallenge(verifier)

        var comps = URLComponents(string: "https://discord.com/oauth2/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let url = comps.url else { return }

        do {
            let callbackURL: URL = try await withCheckedThrowingContinuation { cont in
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "mochy-socials") { url, err in
                    if let url { cont.resume(returning: url) }
                    else { cont.resume(throwing: err ?? URLError(.cancelled)) }
                }
                session.presentationContextProvider = self.anchor
                session.prefersEphemeralWebBrowserSession = false
                self.authSession = session
                session.start()
            }
            let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let returnedState = items.first { $0.name == "state" }?.value
            guard returnedState == state else { lastError = "Discord OAuth state mismatch."; return }
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                lastError = "Discord sign-in was denied."
                return
            }
            try await exchangeCode(code, verifier: verifier, clientID: cid)
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
                lastError = error.localizedDescription
            }
        }
    }

    func signInWithToken(_ raw: String) async {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        lastError = nil
        do {
            let fetched = try await fetchProfile(token: token)
            APIKey.discordToken.save(token)
            signedIn = true
            profile = fetched
            if let data = try? JSONEncoder().encode(fetched) {
                UserDefaults.standard.set(data, forKey: "discordProfileCache")
            }
            Prefs.shared.set(.discordEnabled, true)
            scheduleSync()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() {
        Task { await disconnect() }
        let cid = clientID()
        let access = APIKey.discordToken.read()
        let refresh = APIKey.discordRefresh.read()
        APIKey.discordToken.save("")
        APIKey.discordRefresh.save("")
        UserDefaults.standard.removeObject(forKey: "discordProfileCache")
        signedIn = false
        profile = nil
        connection = .off
        if !cid.isEmpty {
            Task.detached {
                if let refresh, !refresh.isEmpty { await Self.revoke(token: refresh, hint: "refresh_token", clientID: cid) }
                if let access, !access.isEmpty { await Self.revoke(token: access, hint: "access_token", clientID: cid) }
            }
        }
    }

    // MARK: Playback Updates

    func update(track: Track?, isPlaying: Bool, position: TimeInterval, rate: Float) {
        currentTrack = track
        if isPlaying {
            pausedSince = nil
        } else if currentPlaying || pausedSince == nil {
            pausedSince = Date()
        }
        currentPlaying = isPlaying
        currentPosition = position
        currentRate = rate

        if let track, track.source != .demo {
            currentPreview = Activity.build(track: track, isPlaying: isPlaying, position: position, rate: rate)
        } else {
            currentPreview = nil
        }
        scheduleSync()
    }

    func settingsChanged() {
        if let track = currentTrack, track.source != .demo {
            currentPreview = Activity.build(track: track, isPlaying: currentPlaying, position: currentPosition, rate: currentRate)
        }
        scheduleSync()
    }

    private func scheduleSync() {
        loopTask?.cancel()
        guard signedIn, Pref.discordEnabled.on else {
            Task { await disconnect() }
            connection = .off
            return
        }
        guard !Pref.offline.on, let track = currentTrack, track.source != .demo else {
            Task { await disconnect() }
            connection = .idle
            return
        }
        if !currentPlaying && Pref.discordClearOnPause.on {
            Task { await disconnect() }
            connection = .idle
            return
        }
        loopTask = Task { [weak self] in
            await self?.runPresenceLoop(track: track)
        }
    }

    private func runPresenceLoop(track: Track) async {
        let refresh = max(Pref.discordRefresh.number, 5)
        if !currentPlaying {
            let elapsed = pausedSince.map { -$0.timeIntervalSinceNow } ?? 0
            let remaining = Self.keepPausedSeconds - elapsed
            guard remaining > 0 else {
                await disconnect()
                connection = .idle
                return
            }
            let activity = Activity.build(track: track, isPlaying: false, position: currentPosition, rate: currentRate)
            await push(activity, refreshSeconds: refresh)
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            await disconnect()
            connection = .idle
            return
        }

        while !Task.isCancelled {
            let activity = Activity.build(track: track, isPlaying: true, position: currentPosition, rate: currentRate)
            await push(activity, refreshSeconds: refresh)
            try? await Task.sleep(for: .seconds(refresh))
        }
    }

    private func push(_ activity: Activity, refreshSeconds: TimeInterval) async {
        if activity.looksLike(lastSent) { return }
        // Enforce burst cap (5 updates per 20s) + refresh spacing.
        let now = Date()
        recentSends.removeAll { now.timeIntervalSince($0) > Self.burstWindow }
        if recentSends.count >= Self.burstLimit, let oldest = recentSends.first {
            let wait = Self.burstWindow - now.timeIntervalSince(oldest)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        guard !Task.isCancelled, let token = APIKey.discordToken.read(), !token.isEmpty else { return }

        if gateway == nil || gateway?.isReady == false {
            connection = .connecting
            let gw = DiscordGatewayClient(token: token) { [weak self] code in
                Task { @MainActor in
                    guard let self else { return }
                    self.gateway = nil
                    self.lastSent = nil
                    if code == 4004 {
                        if await self.tryRefreshToken() { self.scheduleSync() }
                        else { self.connection = .off; self.lastError = "Discord token expired. Sign in again." }
                    } else if Pref.discordEnabled.on {
                        self.connection = .retrying
                    }
                }
            }
            let ready = await gw.connect()
            guard ready, !Task.isCancelled else {
                connection = .retrying
                return
            }
            gateway = gw
        }

        let asset = await resolveExternalAsset(activity.largeImageURL, token: token)
        let payload = activity.toJSON(applicationID: clientID(), largeAsset: asset)
        if await gateway?.sendPresence(payload) == true {
            lastSent = activity
            recentSends.append(Date())
            connection = .live
        }
    }

    private func disconnect() async {
        lastSent = nil
        guard let gw = gateway else { return }
        gateway = nil
        _ = await gw.sendPresence(nil)
        gw.close()
    }

    // MARK: Discord REST Helpers

    private func resolveExternalAsset(_ imageURL: String?, token: String) async -> String? {
        guard let imageURL, imageURL.hasPrefix("https://") else { return nil }
        if let cached = externalAssets[imageURL] { return cached }
        if refusedAssets.contains(imageURL) { return nil }
        let cid = clientID()
        guard !cid.isEmpty, let url = URL(string: "https://discord.com/api/v9/applications/\(cid)/external-assets") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(authHeaderValue(token), forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["urls": [imageURL]])
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let status = (response as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              let path = arr.first?["external_asset_path"] as? String else {
            refusedAssets.insert(imageURL)
            return nil
        }
        let mp = "mp:\(path)"
        externalAssets[imageURL] = mp
        return mp
    }

    private func exchangeCode(_ code: String, verifier: String, clientID: String) async throws {
        let data = try await postForm("https://discord.com/api/v9/oauth2/token", [
            "client_id": clientID,
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "code_verifier": verifier,
        ])
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let access = obj["access_token"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        APIKey.discordToken.save("Bearer \(access)")
        if let refresh = obj["refresh_token"] as? String { APIKey.discordRefresh.save(refresh) }
        signedIn = true
        profile = try? await fetchProfile(token: "Bearer \(access)")
        if let profile, let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: "discordProfileCache")
        }
        Prefs.shared.set(.discordEnabled, true)
        scheduleSync()
    }

    private func tryRefreshToken() async -> Bool {
        let cid = clientID()
        guard !cid.isEmpty, let refresh = APIKey.discordRefresh.read(), !refresh.isEmpty else { return false }
        guard let data = try? await postForm("https://discord.com/api/v9/oauth2/token", [
            "client_id": cid,
            "grant_type": "refresh_token",
            "refresh_token": refresh,
        ]),
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        let access = obj["access_token"] as? String else { return false }
        APIKey.discordToken.save("Bearer \(access)")
        if let newRefresh = obj["refresh_token"] as? String { APIKey.discordRefresh.save(newRefresh) }
        return true
    }

    private func fetchProfile(token: String) async throws -> Profile {
        var req = URLRequest(url: URL(string: "https://discord.com/api/v9/users/@me")!, timeoutInterval: 12)
        req.setValue(authHeaderValue(token), forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw URLError(.userAuthenticationRequired) }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let id = obj["id"] as? String, let username = obj["username"] as? String else { throw URLError(.cannotParseResponse) }
        return Profile(id: id, username: username, globalName: obj["global_name"] as? String, avatar: obj["avatar"] as? String)
    }

    private func authHeaderValue(_ token: String) -> String {
        token
    }

    private func postForm(_ urlString: String, _ params: [String: String]) async throws -> Data {
        var req = URLRequest(url: URL(string: urlString)!, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var comps = URLComponents()
        comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw URLError(.badServerResponse) }
        return data
    }

    private static func revoke(token: String, hint: String, clientID: String) async {
        var req = URLRequest(url: URL(string: "https://discord.com/api/v9/oauth2/token/revoke")!, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let stripped = token.replacingOccurrences(of: "Bearer ", with: "", options: .caseInsensitive)
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "token", value: stripped),
            URLQueryItem(name: "token_type_hint", value: hint),
        ]
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        _ = try? await URLSession.shared.data(for: req)
    }

    static func randomBase64URL(_ byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func pkceChallenge(_ verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Low-level Discord Gateway v9 WebSocket client using native URLSessionWebSocketTask.
private final class DiscordGatewayClient: @unchecked Sendable {
    private let token: String
    private let onClosed: (Int) -> Void
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var readyCont: CheckedContinuation<Bool, Never>?
    private let lock = NSLock()
    private var sequence: Int?
    private var heartbeatAcked = true
    private var closed = false
    private(set) var isReady = false

    private static let gatewayURL = URL(string: "wss://gateway.discord.gg/?v=9&encoding=json")!
    private static let capabilities = (1 << 4) | (1 << 5) | (1 << 12) | (1 << 16)
    private static let intents = (1 << 12) | (1 << 18) | (1 << 19) | (1 << 22) | (1 << 27) | (1 << 28) | (1 << 29)

    init(token: String, onClosed: @escaping (Int) -> Void) {
        self.token = token
        self.onClosed = onClosed
    }

    func connect() async -> Bool {
        let ws = URLSession.shared.webSocketTask(with: Self.gatewayURL)
        task = ws
        ws.resume()
        receiveTask = Task { [weak self] in await self?.receiveLoop() }

        return await withCheckedContinuation { cont in
            lock.lock()
            readyCont = cont
            lock.unlock()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                self?.finishReady(false)
            }
        }
    }

    func sendPresence(_ activity: [String: Any]?) async -> Bool {
        guard isReady else { return false }
        let activities: [Any] = activity.map { [$0] } ?? []
        return await send(op: 3, data: [
            "since": NSNull(),
            "activities": activities,
            "status": "online",
            "afk": false,
        ])
    }

    func close(code: Int = 1000) {
        lock.lock()
        if closed { lock.unlock(); return }
        closed = true
        isReady = false
        let cont = readyCont
        readyCont = nil
        lock.unlock()

        cont?.resume(returning: false)
        heartbeatTask?.cancel()
        receiveTask?.cancel()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        onClosed(code)
    }

    private func finishReady(_ ok: Bool) {
        lock.lock()
        if ok { isReady = true }
        let cont = readyCont
        readyCont = nil
        lock.unlock()
        cont?.resume(returning: ok)
        if !ok { close(code: 4009) }
    }

    private func receiveLoop() async {
        while !Task.isCancelled, let ws = task {
            do {
                let message = try await ws.receive()
                switch message {
                case .string(let text): handleMessage(text)
                case .data(let data): if let text = String(data: data, encoding: .utf8) { handleMessage(text) }
                @unknown default: break
                }
            } catch {
                let code = ws.closeCode.rawValue
                close(code: code == 0 ? 4000 : code)
                return
            }
        }
    }

    private func handleMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if let s = msg["s"] as? Int { sequence = s }
        guard let op = msg["op"] as? Int else { return }
        switch op {
        case 10: // Hello
            let interval = ((msg["d"] as? [String: Any])?["heartbeat_interval"] as? Double) ?? 41_250
            startHeartbeat(intervalMs: interval)
            Task { await self.identify() }
        case 11: // Heartbeat ACK
            heartbeatAcked = true
        case 1: // Heartbeat request
            Task { await self.sendHeartbeat() }
        case 7, 9: // Reconnect / Invalid Session
            close(code: 4000)
        case 0: // Dispatch
            if (msg["t"] as? String) == "READY" { finishReady(true) }
        default:
            break
        }
    }

    private func identify() async {
        _ = await send(op: 2, data: [
            "token": token,
            "capabilities": Self.capabilities,
            "intents": Self.intents,
            "properties": [
                "os": "iOS",
                "browser": "Mochy",
                "device": "iPhone",
            ],
        ])
    }

    private func startHeartbeat(intervalMs: Double) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            let jitter = intervalMs * Double.random(in: 0.1...0.9)
            try? await Task.sleep(for: .milliseconds(Int(jitter)))
            while !Task.isCancelled, let self {
                if !self.heartbeatAcked {
                    self.close(code: 4009)
                    return
                }
                await self.sendHeartbeat()
                try? await Task.sleep(for: .milliseconds(Int(intervalMs)))
            }
        }
    }

    private func sendHeartbeat() async {
        heartbeatAcked = false
        let seq: Any = sequence.map { $0 } ?? NSNull()
        _ = await send(op: 1, data: seq)
    }

    private func send(op: Int, data: Any) async -> Bool {
        guard let ws = task,
              let jsonData = try? JSONSerialization.data(withJSONObject: ["op": op, "d": data]),
              let text = String(data: jsonData, encoding: .utf8) else { return false }
        do {
            try await ws.send(.string(text))
            return true
        } catch {
            return false
        }
    }
}

private final class WebAuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
