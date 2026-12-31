import CryptoKit
import Foundation
import Observation

/// Holds the user's own YouTube / YouTube Music sign-in session (from a visible WKWebView login),
/// signs InnerTube requests with standard `SAPISIDHASH` authentication, and imports Liked Songs & Playlists.
/// Ported from `YouTubeMusicAccount.kt` in `realidkroo/Mochy-Music`.
@MainActor @Observable
final class YouTubeAccount {
    static let shared = YouTubeAccount()

    private(set) var signedIn = false
    private(set) var accountName = ""

    private init() {
        refresh()
    }

    func refresh() {
        if let cookie = APIKey.youTubeCookie.read(), Self.extractSapisid(from: cookie) != nil {
            signedIn = true
            accountName = APIKey.youTubeAccountName.read() ?? "YouTube Music Account"
        } else {
            signedIn = false
            accountName = ""
        }
    }

    /// Saves YouTube / Google session cookies captured from the user's own sign-in web view.
    @discardableResult
    func saveCookies(_ cookies: [HTTPCookie], accountName: String? = nil) -> Bool {
        let relevant = cookies.filter { cookie in
            let dom = cookie.domain.lowercased()
            return dom.hasSuffix("youtube.com") || dom.hasSuffix("google.com")
        }
        var byName: [String: String] = [:]
        for c in relevant {
            // Prefer youtube.com cookies over generic google.com ones when names collide.
            if byName[c.name] == nil || c.domain.lowercased().hasSuffix("youtube.com") {
                byName[c.name] = c.value
            }
        }
        let header = byName.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "; ")
        guard Self.extractSapisid(from: header) != nil else { return false }
        APIKey.youTubeCookie.save(header)
        let label = accountName?.trimmingCharacters(in: .whitespacesAndNewlines)
        APIKey.youTubeAccountName.save((label?.isEmpty == false ? label! : "YouTube Music"))
        refresh()
        YouTubeMusic.resetVisitor()
        return true
    }

    func signOut() {
        APIKey.youTubeCookie.save("")
        APIKey.youTubeAccountName.save("")
        refresh()
        YouTubeMusic.resetVisitor()
    }

    // MARK: Pure Auth Helpers

    nonisolated static func extractSapisid(from cookieHeader: String) -> String? {
        let pairs = cookieHeader.split(separator: ";").map { part -> (String, String) in
            let kv = part.split(separator: "=", maxSplits: 1)
            let k = kv.first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            let v = kv.count > 1 ? String(kv[1]).trimmingCharacters(in: .whitespaces) : ""
            return (k, v)
        }
        for preferred in ["SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"] {
            if let found = pairs.first(where: { $0.0 == preferred && !$0.1.isEmpty })?.1 {
                return found
            }
        }
        return nil
    }

    /// Standard YouTube InnerTube `SAPISIDHASH` header: `SAPISIDHASH <unix_seconds>_<sha1_hex>`.
    nonisolated static func sapisidHash(sapisid: String, origin: String = "https://music.youtube.com", timestamp: Int64 = Int64(Date().timeIntervalSince1970)) -> String {
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    /// Returns authenticated headers (`Cookie`, `Authorization`, `X-Origin`, `X-Goog-AuthUser`) when signed in, or `[:]` when signed out.
    nonisolated static func authHeaders(origin: String = "https://music.youtube.com") -> [String: String] {
        guard let cookie = APIKey.youTubeCookie.read(),
              let sapisid = extractSapisid(from: cookie) else { return [:] }
        return [
            "Cookie": cookie,
            "Authorization": sapisidHash(sapisid: sapisid, origin: origin),
            "X-Origin": origin,
            "X-Goog-AuthUser": "0",
        ]
    }

    nonisolated static var hasSession: Bool {
        guard let cookie = APIKey.youTubeCookie.read() else { return false }
        return extractSapisid(from: cookie) != nil
    }

    // MARK: Library & Playlist Import

    func importLibrary(into library: Library) async throws -> (playlists: Int, songs: Int) {
        guard Self.hasSession else {
            throw YouTubeMusic.Refused(reason: "Sign in to YouTube Music first.")
        }
        var totalPlaylists = 0
        var totalSongs = 0

        // 1. Liked Music ("LM")
        if let liked = try? await YouTubeMusic.collection(browseId: "VLLM"), !liked.isEmpty {
            let marked = liked.map { var t = $0; t.liked = true; t.saved = true; return t }
            library.add(marked)
            for t in marked where !library.isLiked(t.id) { library.toggleLike(t) }
            let list = library.createPlaylist("YouTube Liked Music", tracks: marked)
            Prefs.shared.set(.importedFrom, Pref.importedFrom.text + "\(list.id.uuidString)|YouTube Music\n")
            totalPlaylists += 1
            totalSongs += marked.count
        }

        // 2. Saved Playlists ("FEmusic_liked_playlists")
        let playlists = try await YouTubeMusic.accountPlaylists()
        for col in playlists where col.id != "VLLM" && col.id != "LM" && col.id != "VLSE" {
            if let tracks = try? await YouTubeMusic.collection(browseId: col.id), !tracks.isEmpty {
                let list = library.createPlaylist(col.title, tracks: tracks)
                Prefs.shared.set(.importedFrom, Pref.importedFrom.text + "\(list.id.uuidString)|YouTube Music\n")
                totalPlaylists += 1
                totalSongs += tracks.count
            }
        }
        return (totalPlaylists, totalSongs)
    }
}
