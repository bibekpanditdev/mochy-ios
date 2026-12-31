import Foundation
import Security

/// Search through the official YouTube Data API, with the user's own key. Used when InnerTubeX is switched off.
struct YouTubeSearch {
    enum Failure: LocalizedError {
        case noKey, refused(String), server(Int)
        var errorDescription: String? {
            switch self {
            case .noKey: "Add your YouTube API key under Settings › Sources to search YouTube."
            case .refused(let reason): reason
            case .server(let code): "YouTube answered with an error (\(code))."
            }
        }
    }

    private struct Page: Decodable {
        struct Item: Decodable {
            struct ID: Decodable { var videoId: String? }
            struct Snippet: Decodable { var title: String; var channelTitle: String }
            var id: ID
            var snippet: Snippet
        }
        var items: [Item]
    }

    private struct Details: Decodable {
        struct Item: Decodable {
            struct Content: Decodable { var duration: String }
            var id: String
            var contentDetails: Content
        }
        var items: [Item]
    }

    private struct Problem: Decodable {
        struct Body: Decodable { var message: String }
        var error: Body
    }

    /// Costs about 101 of the key's 10,000 free daily units, so call it only when the user presses Search.
    static func songs(_ text: String) async throws -> [Track] {
        guard Pref.nodeYouTube.on, !Pref.offline.on else { throw Failure.refused(Pref.offline.on ? "Offline mode is on." : "YouTube is switched off in App Manager.") }
        guard let key = APIKey.youTube.read() else { throw Failure.noKey }
        let found = try await get("search", key, [
            "part": "snippet", "type": "video", "videoCategoryId": "10", "videoEmbeddable": "true",
            "maxResults": "20", "q": text,
        ])
        var tracks = try self.tracks(from: found)
        guard !tracks.isEmpty else { return [] }
        let details = try await get("videos", key, ["part": "contentDetails", "id": tracks.map(\.location).joined(separator: ",")])
        let lengths = try durations(from: details)
        for i in tracks.indices { tracks[i].duration = lengths[tracks[i].location] ?? 0 }
        return tracks
    }

    static func tracks(from data: Data) throws -> [Track] {
        try JSONDecoder().decode(Page.self, from: data).items.compactMap { item in
            guard let id = item.id.videoId else { return nil }
            let name = SongTitle.clean(plain(item.snippet.title), channel: plain(item.snippet.channelTitle))
            return Track(id: "yt-\(id)", title: name.title, artist: name.artist, source: .youtube, location: id,
                         artwork: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")
        }
    }

    static func durations(from data: Data) throws -> [String: TimeInterval] {
        let items = try JSONDecoder().decode(Details.self, from: data).items
        return Dictionary(items.map { ($0.id, seconds($0.contentDetails.duration)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reads ISO 8601 lengths such as PT1H2M3S.
    static func seconds(_ text: String) -> TimeInterval {
        guard let match = text.wholeMatch(of: /P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?/) else { return 0 }
        func number(_ part: Substring?) -> Double { part.flatMap { Double($0) } ?? 0 }
        return number(match.1) * 86_400 + number(match.2) * 3600 + number(match.3) * 60 + number(match.4)
    }

    /// The API escapes a few characters in titles.
    private static func plain(_ text: String) -> String {
        [("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private static func get(_ path: String, _ key: String, _ query: [String: String]) async throws -> Data {
        var parts = URLComponents(string: "https://www.googleapis.com/youtube/v3/\(path)")!
        parts.queryItems = query.map { URLQueryItem(name: $0, value: $1) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: 20)
        // In a header, so the key stays out of addresses and logs.
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if let problem = try? JSONDecoder().decode(Problem.self, from: data) {
                throw Failure.refused(problem.error.message.replacing(/<[^>]+>/, with: ""))
            }
            throw Failure.server(status)
        }
        return data
    }
}

/// The keys and tokens the user saved, kept in this iPhone's Keychain only.
enum APIKey: String {
    case youTube = "youtube-data-api"
    case listenBrainz = "listenbrainz"
    case discordToken = "discord-token"
    case discordRefresh = "discord-refresh"
    case discordClientId = "discord-client-id"
    case lastFmKey = "lastfm-api-key"
    case lastFmSecret = "lastfm-api-secret"
    case lastFmSession = "lastfm-session"
    case lastFmUser = "lastfm-user"
    case libreFmSession = "librefm-session"
    case libreFmUser = "librefm-user"
    case tidalToken = "tidal-token"
    case monochromeSession = "monochrome-session"
    case monochromeSessionExpires = "monochrome-session-expires"
    case youTubeCookie = "youtube-cookie"
    case youTubeAccountName = "youtube-account-name"
    case navidromePassword = "navidrome-password"
    case spotifySpDc = "spotify-sp-dc"
    case spotifyUser = "spotify-user"
    case appleMusicUserToken = "apple-music-user-token"

    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: rawValue, kSecAttrAccount: "key"] }

    func read() -> String? {
        var item: CFTypeRef?
        let search = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the key, or removes it when it is empty. Returns false when the Keychain refuses.
    @discardableResult
    func save(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return true }
        let item = query.merging([kSecValueData: Data(key.utf8),
                                  kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
