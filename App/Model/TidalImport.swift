import Foundation

/// Connects to a user's TIDAL library (`api.tidal.com/v1`) to import Favorites and playlists into Mochy.
/// Ported from `importer/account/TidalAccount.kt` in `realidkroo/Mochy-Music`.
/// Full lossless playback of matched TIDAL tracks runs through Monochrome FLAC.
enum TidalAccount {
    struct Session: Equatable {
        let token: String
        let userId: String
        let country: String
        let accountName: String?
    }

    struct RemotePlaylist: Identifiable, Hashable {
        let id: String
        let name: String
        let trackCount: Int?
        let subtitle: String?
        let coverURL: URL?
        let isLiked: Bool
    }

    enum Failure: LocalizedError {
        case invalidToken
        case retryLater(Int)
        case server(Int)

        var errorDescription: String? {
            switch self {
            case .invalidToken: "TIDAL did not accept this sign-in token. Sign in again or paste a fresh Bearer token."
            case .retryLater(let s): "TIDAL asked to slow down. Retry in \(s)s."
            case .server(let code): "TIDAL answered with an error (\(code))."
            }
        }
    }

    private static let api = "https://api.tidal.com/v1"
    private static let fallbackCountries = ["US", "GB", "DE", "NO"]
    private static let maxPages = 400
    static let likedID = "tidal:favorites"

    /// Validates a TIDAL web-player Bearer token and resolves userId, countryCode, and display name.
    static func connect(token rawToken: String) async throws -> Session {
        let token = rawToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "Bearer ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw Failure.invalidToken }

        let (data, status, retry) = try await get("\(api)/sessions", token: token)
        if status == 429 { throw Failure.retryLater(min(max(retry ?? 5, 2), 30)) }

        var userId: String?
        var country: String?
        if status == 200, let obj = jsonObject(data) {
            userId = idString(obj["userId"]) ?? jwtUser(token)?.userId
            country = (obj["countryCode"] as? String) ?? jwtUser(token)?.country
            if let uid = userId {
                if country == nil { country = await probeCountry(token: token, userId: uid) }
                if let cc = country {
                    let name = await fetchAccountName(token: token, userId: uid, country: cc)
                    APIKey.tidalToken.save(token)
                    return Session(token: token, userId: uid, country: cc, accountName: name)
                }
            }
        }

        // Some tokens are refused by /sessions but carry claims in the JWT or answer on /users/me.
        let jwt = jwtUser(token)
        userId = jwt?.userId
        country = jwt?.country
        if userId == nil, let (meData, meStatus, _) = try? await get("\(api)/users/me", token: token),
           meStatus == 200, let obj = jsonObject(meData) {
            userId = idString(obj["id"]) ?? idString(obj["userId"])
            country = (obj["countryCode"] as? String) ?? country
        }
        if let uid = userId {
            let validCountry: String?
            if let cc = country, await probeValid(token: token, userId: uid, country: cc) {
                validCountry = cc
            } else {
                validCountry = await probeCountry(token: token, userId: uid)
            }
            if let cc = validCountry {
                let name = await fetchAccountName(token: token, userId: uid, country: cc)
                APIKey.tidalToken.save(token)
                return Session(token: token, userId: uid, country: cc, accountName: name)
            }
        }
        throw Failure.invalidToken
    }

    static func playlists(for session: Session) async throws -> [RemotePlaylist] {
        let favURL = "\(api)/users/\(session.userId)/favorites/tracks?limit=1&countryCode=\(session.country)"
        let likedTotal = (try? await getJSON(favURL, token: session.token))
            .flatMap { ($0["totalNumberOfItems"] as? NSNumber)?.intValue }

        var result: [RemotePlaylist] = [
            RemotePlaylist(id: likedID, name: "TIDAL Favorites", trackCount: likedTotal, subtitle: "Favorite tracks", coverURL: nil, isLiked: true)
        ]
        var seen: Set<String> = []

        try await forEachPage(baseURL: "\(api)/users/\(session.userId)/playlists?countryCode=\(session.country)", pageSize: 50, token: session.token) { item in
            if let list = parsePlaylist(item, subtitle: nil), seen.insert(list.id).inserted {
                result.append(list)
            }
        }
        try await forEachPage(baseURL: "\(api)/users/\(session.userId)/favorites/playlists?countryCode=\(session.country)", pageSize: 50, token: session.token) { entry in
            if let item = entry["item"] as? [String: Any],
               let list = parsePlaylist(item, subtitle: "Saved playlist"), seen.insert(list.id).inserted {
                result.append(list)
            }
        }
        return result
    }

    static func tracks(in playlist: RemotePlaylist, session: Session) async throws -> [SongList.Wanted] {
        let baseURL = playlist.isLiked
            ? "\(api)/users/\(session.userId)/favorites/tracks?countryCode=\(session.country)&order=DATE&orderDirection=DESC"
            : "\(api)/playlists/\(playlist.id)/items?countryCode=\(session.country)"

        var wanted: [SongList.Wanted] = []
        try await forEachPage(baseURL: baseURL, pageSize: 100, token: session.token) { entry in
            if let type = entry["type"] as? String, type != "track" { return }
            guard let track = entry["item"] as? [String: Any],
                  let title = track["title"] as? String, !title.isEmpty else { return }
            let version = track["version"] as? String
            let fullTitle = (version != nil && !version!.isEmpty && !title.localizedCaseInsensitiveContains(version!))
                ? "\(title) (\(version!))"
                : title
            var artist = ""
            if let artists = track["artists"] as? [[String: Any]] {
                artist = artists.compactMap { $0["name"] as? String }.joined(separator: ", ")
            }
            if artist.isEmpty, let primary = track["artist"] as? [String: Any] {
                artist = primary["name"] as? String ?? ""
            }
            wanted.append(SongList.Wanted(title: fullTitle, artist: artist, list: playlist.name))
        }
        return wanted
    }

    /// Decodes a JWT payload (`uid`/`sub` and `cc`) without verifying signature (server validates).
    static func jwtUser(_ token: String) -> (userId: String, country: String?)? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let claims = jsonObject(data),
              let uid = idString(claims["uid"]) ?? idString(claims["sub"]) else { return nil }
        return (uid, claims["cc"] as? String)
    }

    // MARK: Internals

    private static func parsePlaylist(_ obj: [String: Any], subtitle: String?) -> RemotePlaylist? {
        guard let id = obj["uuid"] as? String, !id.isEmpty else { return nil }
        let name = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = (obj["numberOfTracks"] as? NSNumber)?.intValue
        var cover: URL?
        if let sq = obj["squareImage"] as? String, !sq.isEmpty {
            cover = URL(string: "https://resources.tidal.com/images/\(sq.replacingOccurrences(of: "-", with: "/"))/640x640.jpg")
        } else if let img = obj["image"] as? String, !img.isEmpty {
            cover = URL(string: "https://resources.tidal.com/images/\(img.replacingOccurrences(of: "-", with: "/"))/750x500.jpg")
        }
        return RemotePlaylist(id: id, name: (name?.isEmpty == false ? name! : "Untitled playlist"), trackCount: count, subtitle: subtitle, coverURL: cover, isLiked: false)
    }

    private static func forEachPage(baseURL: String, pageSize: Int, token: String, body: ([String: Any]) -> Void) async throws {
        var offset = 0
        for _ in 0..<maxPages {
            let url = "\(baseURL)&limit=\(pageSize)&offset=\(offset)"
            guard let page = try await getJSON(url, token: token, notFoundAsNil: true) else { return }
            let items = page["items"] as? [[String: Any]] ?? []
            for item in items { body(item) }
            offset += items.count
            let total = (page["totalNumberOfItems"] as? NSNumber)?.intValue
            if items.isEmpty || (total != nil && offset >= total!) { return }
        }
    }

    private static func probeValid(token: String, userId: String, country: String) async -> Bool {
        let url = "\(api)/users/\(userId)/playlists?limit=1&countryCode=\(country)"
        return (try? await get(url, token: token))?.status == 200
    }

    private static func probeCountry(token: String, userId: String) async -> String? {
        for cc in fallbackCountries {
            if await probeValid(token: token, userId: userId, country: cc) { return cc }
        }
        return nil
    }

    private static func fetchAccountName(token: String, userId: String, country: String) async -> String? {
        guard let (data, status, _) = try? await get("\(api)/users/\(userId)?countryCode=\(country)", token: token),
              status == 200, let obj = jsonObject(data) else { return nil }
        let first = (obj["firstName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let last = (obj["lastName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let full = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        if !full.isEmpty { return full }
        return (obj["username"] as? String) ?? (obj["nickname"] as? String)
    }

    private static func getJSON(_ urlString: String, token: String, notFoundAsNil: Bool = false) async throws -> [String: Any]? {
        let (data, status, retry) = try await get(urlString, token: token)
        if status == 404 && notFoundAsNil { return nil }
        if status == 429 { throw Failure.retryLater(min(max(retry ?? 5, 2), 30)) }
        guard (200...299).contains(status) else { throw Failure.server(status) }
        return jsonObject(data)
    }

    private static func get(_ urlString: String, token: String) async throws -> (data: Data, status: Int, retryAfter: Int?) {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: max(Pref.wait, 15))
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("MochyIOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        let http = response as? HTTPURLResponse
        let retry = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
        return (data, http?.statusCode ?? 0, retry)
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func idString(_ value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }
}
