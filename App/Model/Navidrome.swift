import Foundation
import Observation

/// Standalone Navidrome / OpenSubsonic (Subsonic REST API v1.16.1) source & library integration module.
/// Supports raw lossless streaming, transcoding, search3, playlists, and starred tracks.
/// Ported from `modules/navidrome/.../NavidromeModule.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class NavidromeStore {
    static let shared = NavidromeStore()

    private(set) var configured = false
    private(set) var statusLabel = "Not connected"

    private init() {
        refresh()
    }

    func refresh() {
        let url = Pref.navidromeUrl.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = Pref.navidromeUser.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = APIKey.navidromePassword.read() ?? ""
        configured = !url.isEmpty && !user.isEmpty && !pass.isEmpty
        if configured {
            statusLabel = "\(user) @ \(URL(string: url)?.host() ?? url)"
        } else {
            statusLabel = "Not connected"
        }
    }

    func save(url: String, username: String, password: String, authMode: String, quality: String) {
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Prefs.shared.set(.navidromeUrl, cleanURL)
        Prefs.shared.set(.navidromeUser, username.trimmingCharacters(in: .whitespacesAndNewlines))
        Prefs.shared.set(.navidromeAuthMode, authMode)
        Prefs.shared.set(.navidromeQuality, quality)
        if !password.isEmpty { APIKey.navidromePassword.save(password) }
        refresh()
    }

    func disconnect() {
        Prefs.shared.set(.navidromeUrl, "")
        Prefs.shared.set(.navidromeUser, "")
        APIKey.navidromePassword.save("")
        refresh()
    }
}

enum Navidrome {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static var isConfigured: Bool {
        let url = Pref.navidromeUrl.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = Pref.navidromeUser.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = APIKey.navidromePassword.read() ?? ""
        return !url.isEmpty && !user.isEmpty && !pass.isEmpty
    }

    static var allowed: Bool { Pref.nodeNavidrome.on && !Pref.offline.on && isConfigured }

    // MARK: Auth & URL Builder

    /// Builds Subsonic REST API v1.16.1 authentication query items (`Token` = MD5+salt, `Legacy` = `enc:<hex>`).
    static func authItems(username: String, password: String, mode: String, salt: String = String(UUID().uuidString.prefix(12)).lowercased()) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "u", value: username),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "MochyIOS"),
            URLQueryItem(name: "f", value: "json"),
        ]
        if mode == "Legacy" {
            let hex = Data(password.utf8).map { String(format: "%02x", $0) }.joined()
            items.append(URLQueryItem(name: "p", value: "enc:\(hex)"))
        } else {
            let token = AudioscrobblerClient.md5(password + salt)
            items.append(URLQueryItem(name: "t", value: token))
            items.append(URLQueryItem(name: "s", value: salt))
        }
        return items
    }

    static func endpointURL(_ path: String, extra: [URLQueryItem] = []) throws -> URL {
        let rawBase = Pref.navidromeUrl.text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let user = Pref.navidromeUser.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = APIKey.navidromePassword.read() ?? ""
        guard !rawBase.isEmpty, !user.isEmpty, !pass.isEmpty else {
            throw Failure(message: "Enter your Navidrome server URL, username, and password first.")
        }
        let fullStr = "\(rawBase)/rest/\(path)"
        guard ModuleSecurity.isSafeURL(fullStr, allowHTTP: Pref.allowHttp.on, allowLocal: Pref.allowLocalNetwork.on) else {
            throw Failure(message: "Blocked by Security settings. Enable HTTP or Local network in Settings › Security & privacy for LAN/Tailscale servers.")
        }
        guard var comps = URLComponents(string: fullStr) else {
            throw Failure(message: "Invalid Navidrome server URL.")
        }
        comps.queryItems = authItems(username: user, password: pass, mode: Pref.navidromeAuthMode.text) + extra
        guard let url = comps.url else { throw Failure(message: "Could not build Subsonic URL.") }
        return url
    }

    // MARK: API Calls

    static func ping() async throws -> String {
        let url = try endpointURL("ping.view")
        let root = try await callJSON(url)
        let type = root["type"] as? String ?? "Subsonic"
        let ver = root["serverVersion"] as? String ?? (root["version"] as? String ?? "1.16.1")
        return "\(type) \(ver)"
    }

    static func songs(_ query: String, limit: Int = 25) async throws -> [Track] {
        guard allowed else { return [] }
        let url = try endpointURL("search3.view", extra: [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "songCount", value: String(limit)),
            URLQueryItem(name: "albumCount", value: "0"),
            URLQueryItem(name: "artistCount", value: "0"),
        ])
        let root = try await callJSON(url)
        let list = ((root["searchResult3"] as? [String: Any])?["song"] as? [[String: Any]]) ?? []
        return list.compactMap(parseSong)
    }

    static func streamURL(for songId: String) throws -> URL {
        var extra = [URLQueryItem(name: "id", value: songId)]
        switch Pref.navidromeQuality.text {
        case "MP3 320":
            extra.append(URLQueryItem(name: "format", value: "mp3"))
            extra.append(URLQueryItem(name: "maxBitRate", value: "320"))
        case "MP3 192":
            extra.append(URLQueryItem(name: "format", value: "mp3"))
            extra.append(URLQueryItem(name: "maxBitRate", value: "192"))
        case "Opus 128":
            extra.append(URLQueryItem(name: "format", value: "opus"))
            extra.append(URLQueryItem(name: "maxBitRate", value: "128"))
        default: // Raw Lossless
            extra.append(URLQueryItem(name: "format", value: "raw"))
        }
        return try endpointURL("stream.view", extra: extra)
    }

    static func fallbackStream(for track: Track) async -> (url: URL, length: TimeInterval)? {
        guard allowed else { return nil }
        let firstArtist = track.artist == "Unknown artist" ? "" : (track.artist.split(separator: ",").first.map(String.init) ?? track.artist)
        let q = "\(track.title) \(firstArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard let hits = try? await songs(q, limit: 8) else { return nil }
        let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
        guard let pick = SongList.match(wanted, in: hits),
              let url = try? streamURL(for: pick.location) else { return nil }
        return (url, pick.duration)
    }

    @MainActor
    static func importLibrary(into library: Library) async throws -> (playlists: Int, songs: Int) {
        guard isConfigured else { throw Failure(message: "Configure Navidrome first.") }
        var playlistsAdded = 0
        var songsAdded = 0

        // Starred songs
        if let starURL = try? endpointURL("getStarred2.view"),
           let starRoot = try? await callJSON(starURL),
           let rawStarred = (starRoot["starred2"] as? [String: Any])?["song"] as? [[String: Any]] {
            let starred = rawStarred.compactMap(parseSong).map { var t = $0; t.liked = true; t.saved = true; return t }
            if !starred.isEmpty {
                library.add(starred)
                for t in starred where !library.isLiked(t.id) { library.toggleLike(t) }
                songsAdded += starred.count
            }
        }

        // Playlists
        let listsURL = try endpointURL("getPlaylists.view")
        let listsRoot = try await callJSON(listsURL)
        let lists = ((listsRoot["playlists"] as? [String: Any])?["playlist"] as? [[String: Any]]) ?? []
        for listObj in lists {
            guard let pid = listObj["id"] as? String,
                  let name = listObj["name"] as? String, !name.isEmpty,
                  let plURL = try? endpointURL("getPlaylist.view", extra: [URLQueryItem(name: "id", value: pid)]),
                  let plRoot = try? await callJSON(plURL),
                  let entries = (plRoot["playlist"] as? [String: Any])?["entry"] as? [[String: Any]] else { continue }
            let tracks = entries.compactMap(parseSong)
            if !tracks.isEmpty {
                let pl = library.createPlaylist(name, tracks: tracks)
                Prefs.shared.set(.importedFrom, Pref.importedFrom.text + "\(pl.id.uuidString)|Navidrome\n")
                playlistsAdded += 1
                songsAdded += tracks.count
            }
        }
        return (playlistsAdded, songsAdded)
    }

    // MARK: Parsing

    private static func parseSong(_ dict: [String: Any]) -> Track? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let title = dict["title"] as? String, !title.isEmpty else { return nil }
        let artist = (dict["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown artist"
        let album = (dict["album"] as? String) ?? ""
        let genre = (dict["genre"] as? String) ?? ""
        let duration = (dict["duration"] as? NSNumber)?.doubleValue ?? 0
        let suffix = (dict["suffix"] as? String)?.uppercased() ?? ""
        let coverId = dict["coverArt"] as? String
        let artwork = coverId.flatMap { try? endpointURL("getCoverArt.view", extra: [URLQueryItem(name: "id", value: $0), URLQueryItem(name: "size", value: "512")]).absoluteString } ?? ""
        return Track(
            id: "nd-\(id)",
            title: title,
            artist: artist.isEmpty ? "Unknown artist" : artist,
            album: album,
            genre: genre,
            duration: duration,
            source: .navidrome,
            location: id,
            artwork: artwork,
            format: suffix.isEmpty ? "FLAC" : suffix
        )
    }

    private static func callJSON(_ url: URL) async throws -> [String: Any] {
        var req = URLRequest(url: url, timeoutInterval: max(Pref.wait, 12))
        req.setValue("MochyIOS/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw Failure(message: "Navidrome answered with HTTP \(status).") }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sub = obj["subsonic-response"] as? [String: Any] else {
            throw Failure(message: "Invalid Subsonic JSON response.")
        }
        if (sub["status"] as? String) != "ok" {
            let errMsg = (sub["error"] as? [String: Any])?["message"] as? String ?? "Authentication failed."
            throw Failure(message: errMsg)
        }
        return sub
    }
}
