import Foundation

/// The free lyrics service at lrclib.net. Needs no key.
struct LRCLIB {
    struct Song: Decodable {
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?

        var text: String? { [syncedLyrics, plainLyrics].compactMap { $0 }.first { !$0.isEmpty } }
    }

    /// Returns synced lyrics when there are any, plain ones otherwise, and nil when the song is unknown.
    static func lyrics(for track: Track) async throws -> String? {
        var query = [("track_name", track.title), ("artist_name", track.artist)]
        // Without an album the exact lookup can't match, so go straight to the search.
        if !track.album.isEmpty, track.duration > 0 {
            let exact = query + [("album_name", track.album), ("duration", String(Int(track.duration.rounded())))]
            if let song: Song = try await get("get", exact) { return song.text }
        }
        if track.artist == "Unknown artist" { query.removeLast() }
        let songs: [Song] = try await get("search", query) ?? []
        return best(songs, duration: track.duration)?.text
    }

    /// The closest recording: within 4 seconds of the song's length, synced before plain.
    static func best(_ songs: [Song], duration: TimeInterval) -> Song? {
        let fits = songs.filter { song in
            song.text != nil && (duration <= 0 || song.duration.map { abs($0 - duration) <= 4 } ?? false)
        }
        return fits.first { $0.syncedLyrics?.isEmpty == false } ?? fits.first
    }

    private static func get<T: Decodable>(_ path: String, _ query: [(String, String)]) async throws -> T? {
        try await LyricsSource.fetch("https://lrclib.net/api/" + path, query).map { try JSONDecoder().decode(T.self, from: $0) }
    }
}
