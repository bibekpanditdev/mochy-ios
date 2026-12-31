import Foundation
import Observation

/// Direct Spotify web-session integration (playlists, liked songs, and saved albums import + link resolution).
/// Ported from `modules/spotify/.../SpotifyModule.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class SpotifyIntegration {
    static let shared = SpotifyIntegration()

    private(set) var signedIn = false
    private(set) var accountName = ""

    private init() { refresh() }

    func refresh() {
        if let spDc = APIKey.spotifySpDc.read(), !spDc.isEmpty {
            signedIn = true
            accountName = APIKey.spotifyUser.read() ?? "Spotify Account"
        } else {
            signedIn = false
            accountName = ""
        }
    }

    @discardableResult
    func saveCookies(_ cookies: [HTTPCookie]) -> Bool {
        guard let spDc = cookies.first(where: { $0.name == "sp_dc" && !$0.value.isEmpty })?.value else { return false }
        APIKey.spotifySpDc.save(spDc)
        refresh()
        return true
    }

    func signOut() {
        APIKey.spotifySpDc.save("")
        APIKey.spotifyUser.save("")
        refresh()
    }

    /// Exchanges the user's `sp_dc` cookie for a short-lived Spotify Web API access token and imports playlists + liked songs.
    func importLibrary(into library: Library) async throws -> Int {
        guard let spDc = APIKey.spotifySpDc.read(), !spDc.isEmpty else {
            throw NSError(domain: "Spotify", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sign in to Spotify first."])
        }
        let token = try await fetchWebAccessToken(spDc: spDc)
        if let me = try? await apiGet("https://api.spotify.com/v1/me", token: token),
           let display = me["display_name"] as? String, !display.isEmpty {
            APIKey.spotifyUser.save(display)
            refresh()
        }

        var wanted: [SongList.Wanted] = []

        // Liked songs (first 200)
        var nextLiked: String? = "https://api.spotify.com/v1/me/tracks?limit=50"
        var pages = 0
        while let url = nextLiked, pages < 4 {
            pages += 1
            guard let page = try? await apiGet(url, token: token),
                  let items = page["items"] as? [[String: Any]] else { break }
            for item in items {
                if let track = item["track"] as? [String: Any], let w = parseTrack(track, listName: "Spotify Liked Songs") {
                    wanted.append(w)
                }
            }
            nextLiked = page["next"] as? String
        }

        // User playlists (first 20 playlists, up to 100 tracks each)
        if let pls = try? await apiGet("https://api.spotify.com/v1/me/playlists?limit=20", token: token),
           let items = pls["items"] as? [[String: Any]] {
            for pl in items {
                guard let pid = pl["id"] as? String, let name = pl["name"] as? String, !name.isEmpty else { continue }
                if let trackPage = try? await apiGet("https://api.spotify.com/v1/playlists/\(pid)/tracks?limit=100", token: token),
                   let trackItems = trackPage["items"] as? [[String: Any]] {
                    for row in trackItems {
                        if let track = row["track"] as? [String: Any], let w = parseTrack(track, listName: name) {
                            wanted.append(w)
                        }
                    }
                }
            }
        }

        guard !wanted.isEmpty else {
            throw NSError(domain: "Spotify", code: 404, userInfo: [NSLocalizedDescriptionKey: "No Spotify tracks found in this account (or session expired — sign in again)."])
        }
        PlaylistImport.shared.start(wanted, from: "Spotify", library: library)
        return wanted.count
    }

    private func fetchWebAccessToken(spDc: String) async throws -> String {
        var req = URLRequest(url: URL(string: "https://open.spotify.com/get_access_token?reason=transport&productType=web_player")!, timeoutInterval: 15)
        req.setValue("sp_dc=\(spDc)", forHTTPHeaderField: "Cookie")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let token = obj["accessToken"] as? String, !token.isEmpty else {
            throw NSError(domain: "Spotify", code: status, userInfo: [NSLocalizedDescriptionKey: "Spotify session expired (\(status)). Sign in again."])
        }
        return token
    }

    private func apiGet(_ urlStr: String, token: String) async throws -> [String: Any] {
        guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw NSError(domain: "Spotify", code: status, userInfo: [NSLocalizedDescriptionKey: "Spotify API answered HTTP \(status)."])
        }
        return obj
    }

    private func parseTrack(_ dict: [String: Any], listName: String) -> SongList.Wanted? {
        guard let name = dict["name"] as? String, !name.isEmpty else { return nil }
        let artists = (dict["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: ", ")
        return SongList.Wanted(title: name, artist: artists, list: listName)
    }
}

/// Direct Apple Music web-session integration (imports playlists & library songs from `amp-api.music.apple.com`).
/// Ported from `modules/applemusic/.../AppleMusicModule.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class AppleMusicIntegration {
    static let shared = AppleMusicIntegration()

    private(set) var signedIn = false
    private(set) var statusLabel = "Not connected"

    private init() { refresh() }

    func refresh() {
        if let token = APIKey.appleMusicUserToken.read(), !token.isEmpty {
            signedIn = true
            statusLabel = "Apple Music Connected"
        } else {
            signedIn = false
            statusLabel = "Not connected"
        }
    }

    @discardableResult
    func saveCookies(_ cookies: [HTTPCookie]) -> Bool {
        guard let tok = cookies.first(where: { $0.name == "media-user-token" && !$0.value.isEmpty })?.value else { return false }
        APIKey.appleMusicUserToken.save(tok)
        refresh()
        return true
    }

    func signOut() {
        APIKey.appleMusicUserToken.save("")
        refresh()
    }

    func importLibrary(into library: Library) async throws -> Int {
        guard let userToken = APIKey.appleMusicUserToken.read(), !userToken.isEmpty else {
            throw NSError(domain: "AppleMusic", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sign in to Apple Music first."])
        }
        let devToken = try await fetchDeveloperToken()
        var wanted: [SongList.Wanted] = []

        // 1. Library Playlists
        if let pls = try? await ampGet("https://amp-api.music.apple.com/v1/me/library/playlists?limit=25", devToken: devToken, userToken: userToken),
           let list = pls["data"] as? [[String: Any]] {
            for pl in list {
                guard let pid = pl["id"] as? String,
                      let name = (pl["attributes"] as? [String: Any])?["name"] as? String, !name.isEmpty else { continue }
                if let tracksResp = try? await ampGet("https://amp-api.music.apple.com/v1/me/library/playlists/\(pid)/tracks?limit=100", devToken: devToken, userToken: userToken),
                   let tracks = tracksResp["data"] as? [[String: Any]] {
                    for row in tracks {
                        if let attrs = row["attributes"] as? [String: Any],
                           let title = attrs["name"] as? String, !title.isEmpty {
                            let artist = attrs["artistName"] as? String ?? ""
                            wanted.append(SongList.Wanted(title: title, artist: artist, list: name))
                        }
                    }
                }
            }
        }

        // 2. Library Songs
        if let songsResp = try? await ampGet("https://amp-api.music.apple.com/v1/me/library/songs?limit=100", devToken: devToken, userToken: userToken),
           let rows = songsResp["data"] as? [[String: Any]] {
            for row in rows {
                if let attrs = row["attributes"] as? [String: Any],
                   let title = attrs["name"] as? String, !title.isEmpty {
                    let artist = attrs["artistName"] as? String ?? ""
                    wanted.append(SongList.Wanted(title: title, artist: artist, list: "Apple Music Library"))
                }
            }
        }

        guard !wanted.isEmpty else {
            throw NSError(domain: "AppleMusic", code: 404, userInfo: [NSLocalizedDescriptionKey: "No Apple Music library songs found (or session expired — sign in again)."])
        }
        PlaylistImport.shared.start(wanted, from: "Apple Music", library: library)
        return wanted.count
    }

    private func fetchDeveloperToken() async throws -> String {
        var req = URLRequest(url: URL(string: "https://music.apple.com/us/browse")!, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let html = String(decoding: data, as: UTF8.self)
        if let hit = MovingCovers.extractAMPWebPlayToken(from: html)?.token { return hit }
        // Scan main JS bundle reference from the HTML page.
        for match in html.matches(of: /src="(\/assets\/index[^"]+\.js)"/) {
            let jsURL = URL(string: "https://music.apple.com\(match.1)")!
            if let (jsData, _) = try? await URLSession.shared.data(from: jsURL) {
                let jsText = String(decoding: jsData, as: UTF8.self)
                if let hit = MovingCovers.extractAMPWebPlayToken(from: jsText)?.token { return hit }
            }
        }
        throw NSError(domain: "AppleMusic", code: 500, userInfo: [NSLocalizedDescriptionKey: "Could not read Apple Music web token."])
    }

    private func ampGet(_ urlStr: String, devToken: String, userToken: String) async throws -> [String: Any] {
        guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bearer \(devToken)", forHTTPHeaderField: "Authorization")
        req.setValue(userToken, forHTTPHeaderField: "Music-User-Token")
        req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        req.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw NSError(domain: "AppleMusic", code: status, userInfo: [NSLocalizedDescriptionKey: "Apple Music API answered HTTP \(status)."])
        }
        return obj
    }
}
