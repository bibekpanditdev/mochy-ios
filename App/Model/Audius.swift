import Foundation

/// Audius (audius.co), an open catalogue where artists upload their own songs. Its public API needs no key or account.
enum Audius {
    struct Playlist: Identifiable, Hashable {
        let id: String
        let title: String
        let by: String
        let artwork: String
        var cover: Cover { URL(string: artwork).map(Cover.remote) ?? .generated(title) }
    }

    struct Artist: Identifiable, Hashable {
        let id: String
        let name: String
        let artwork: String
        var cover: Cover { URL(string: artwork).map(Cover.remote) ?? .generated(name) }
    }

    struct Failure: LocalizedError {
        let code: Int
        var errorDescription: String? { "The online catalogue answered with an error (\(code))." }
    }

    struct Off: LocalizedError {
        var errorDescription: String? { Pref.offline.on ? "Offline mode is on." : "Audius is switched off in App Manager." }
    }

    /// The names Audius files its songs under.
    static let genres = ["Pop", "Hip-Hop/Rap", "R&B/Soul", "Electronic", "Lo-Fi", "Rock", "House", "Ambient", "Jazz", "Acoustic",
                         "World", "Latin", "Alternative", "Folk", "Classical", "Metal", "Trap", "Funk", "Devotional", "Soundtrack"]

    /// Mochy's "Moods & moments", over the moods Audius knows.
    static let moods: [(name: String, word: String, tint: UInt32)] = [
        ("Chill", "Peaceful", 0x6F8FC4), ("Commute", "Easygoing", 0xB79A3B), ("Energize", "Energizing", 0xB0A070), ("Feel good", "Upbeat", 0x6FBF78), ("Focus", "Sophisticated", 0x9A9A9A),
        ("Gaming", "Fiery", 0x8C8C8C), ("Party", "Rowdy", 0x9A6BD1), ("Romance", "Romantic", 0xD0454A), ("Sad", "Melancholy", 0x8A8A8A), ("Sleep", "Tender", 0x7A5BD0), ("Workout", "Aggressive", 0xB4714A)]

    // MARK: Asking

    static func trending(genre: String? = nil, month: Bool = false) async throws -> [Track] {
        var query = ["limit": "50", "time": month || genre != nil ? "month" : "week"]
        query["genre"] = genre
        // Hour-long DJ sets top the charts there. They don't belong between songs.
        return try songs(from: await get("tracks/trending", query)).filter { $0.duration < 900 }
    }

    static func songs(_ text: String) async throws -> [Track] {
        try songs(from: await get("tracks/search", ["query": text, "limit": "30"]))
    }

    static func songs(mood: String) async throws -> [Track] {
        // Hour-long mixes don't belong between songs here either.
        try songs(from: await get("tracks/search", ["mood": mood, "sort_method": "popular", "limit": "60"])).filter { $0.duration < 900 }
    }

    static func artists(_ text: String) async throws -> [Artist] {
        try decode([UserReply].self, await get("users/search", ["query": text, "limit": "12"])).filter { ($0.trackCount ?? 0) > 0 }.map(\.artist)
    }

    static func playlists(_ text: String? = nil) async throws -> [Playlist] {
        let data = if let text { try await get("playlists/search", ["query": text, "limit": "12"]) } else { try await get("playlists/trending", ["limit": "20"]) }
        return try decode([PlaylistReply].self, data).map(\.playlist)
    }

    static func songs(inPlaylist id: String) async throws -> [Track] {
        try songs(from: await get("playlists/\(id)/tracks", [:]))
    }

    static func songs(byArtist id: String) async throws -> [Track] {
        try playable(await get("users/\(id)/tracks", ["limit": "50", "sort": "plays"]))
            .sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }.map(\.track)
    }

    static func artist(_ id: String) async throws -> Artist {
        try decode(UserReply.self, await get("users/\(id)", [:])).artist
    }

    private struct Page: Decodable { var permalink: String }

    /// The page of a playlist on audius.co, for sharing.
    static func page(playlist: String) async -> URL? {
        guard let data = try? await get("playlists/\(playlist)", [:]), let page = try? decode([Page].self, data).first else { return nil }
        return URL(string: "https://audius.co" + page.permalink)
    }

    /// The page of a song, and whether its artist offers it as a download.
    static func about(song id: String) async throws -> (page: URL?, download: Bool) {
        let data = try await get("tracks/\(id)", [:])
        return (URL(string: "https://audius.co" + (try decode(Page.self, data)).permalink), try offered(data))
    }

    static func offered(_ data: Data) throws -> Bool {
        let song = try decode(SongReply.self, data)
        // Some may only be downloaded by followers or buyers.
        return song.isDownloadable == true && song.access?.download == true && song.isDownloadGated != true
    }

    /// Where a song's sound is. Nil when the id could not have come from Audius.
    static func stream(_ id: String) -> URL? { address(id, "stream") }
    static func download(_ id: String) -> URL? { address(id, "download") }

    private static func address(_ id: String, _ what: String) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return URL(string: "https://api.audius.co/v1/tracks/\(id)/\(what)")
    }

    // MARK: Reading

    static func songs(from data: Data) throws -> [Track] { try playable(data).map(\.track).filter { !Pref.hides($0.artist) } }

    /// Leaves out songs that are sold or only for followers.
    private static func playable(_ data: Data) throws -> [SongReply] {
        try decode([SongReply].self, data).filter { $0.isStreamable != false && $0.access?.stream != false && $0.isDelete != true }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Reply<T>.self, from: data).data
    }

    private struct Reply<T: Decodable>: Decodable { var data: T }

    private struct Art: Decodable {
        var medium: String?
        enum CodingKeys: String, CodingKey { case medium = "480x480" }
    }

    private struct UserReply: Decodable {
        var id: String
        var name: String
        var trackCount: Int?
        var profilePicture: Art?
        var artist: Artist { Artist(id: id, name: name, artwork: profilePicture?.medium ?? "") }
    }

    private struct SongReply: Decodable {
        struct Access: Decodable { var stream: Bool?; var download: Bool? }
        var id: String
        var title: String
        var duration: Double?
        var genre: String?
        var playCount: Int?
        var isStreamable: Bool?
        var isDelete: Bool?
        var isDownloadable: Bool?
        var isDownloadGated: Bool?
        var access: Access?
        var artwork: Art?
        var user: UserReply

        var track: Track {
            Track(id: "au-\(id)", title: title.trimmingCharacters(in: .whitespaces), artist: user.name.trimmingCharacters(in: .whitespaces), genre: genre ?? "",
                  duration: duration ?? 0, source: .audius, location: id, artistID: user.id, artwork: artwork?.medium ?? "")
        }
    }

    private struct PlaylistReply: Decodable {
        var id: String
        var playlistName: String
        var artwork: Art?
        var user: UserReply
        var playlist: Playlist { Playlist(id: id, title: playlistName, by: user.name, artwork: artwork?.medium ?? "") }
    }

    /// Whether the settings let the app ask.
    static var allowed: Bool { Pref.nodeAudius.on && !Pref.offline.on }

    private static func get(_ path: String, _ query: [String: String]) async throws -> Data {
        guard allowed else { throw Off() }
        var parts = URLComponents(string: "https://api.audius.co/v1/\(path)")!
        if !query.isEmpty {
            parts.queryItems = query.map { URLQueryItem(name: $0, value: $1) }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: parts.url!, timeoutInterval: Pref.wait))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(code: status) }
        return data
    }
}
