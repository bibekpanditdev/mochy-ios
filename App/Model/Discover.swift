import Foundation
import Observation

/// The online songs and playlists on Home.
@MainActor @Observable
final class Discover {
    private(set) var trending: [Track] = []
    private(set) var month: [Track] = []
    private(set) var playlists: [Audius.Playlist] = []
    private(set) var genre: (name: String, tracks: [Track])?
    /// Mochy's rows by genre.
    private(set) var rows: [Row] = []
    private(set) var loading = false
    private(set) var problem: String?
    /// Off for the `-demo` and `-empty` runs, so their screens never depend on the network.
    let enabled: Bool
    @ObservationIgnored private var loaded = Date.distantPast

    init(enabled: Bool) { self.enabled = enabled }

    struct Row: Identifiable { var id: String { title }; let small: String; let title: String; let genre: String; let tracks: [Track] }
    /// The headings Mochy shows a new user, over the nearest Audius genre.
    private static let shelves = [("Try something new", "Indie & alternative", "Alternative"), ("Try something new", "Dance & electronic", "Electronic"),
                                  ("Try something new", "Folk & Americana", "Folk"), ("Try something new", "Music from around the world", "World")]

    var heroes: [HomeFeed.Hero] {
        trending.prefix(4).enumerated().map { i, song in
            HomeFeed.Hero(id: song.id, label: "Trending now", title: song.title, cover: song.cover,
                          tracks: Array(trending.dropFirst(i)), route: song.artistRoute)
        }
    }

    /// Loads again after six hours, or sooner when nothing came. `favourite` is the genre the user plays most.
    func load(favourite: String?) async {
        guard enabled, Audius.allowed, !loading, trending.isEmpty || loaded.timeIntervalSinceNow < -6 * 3600 else { return }
        loading = true
        defer { loading = false }
        async let popular = try? Audius.playlists()
        async let best = try? Audius.trending(month: true)
        async let similar = Self.songs(favourite)
        do {
            trending = try await Audius.trending()
            loaded = Date()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        playlists = await popular ?? playlists
        let known = Set(trending.map(\.id))
        month = (await best)?.filter { !known.contains($0.id) } ?? month
        genre = await similar ?? genre
        for (small, title, name) in Self.shelves where !rows.contains(where: { $0.title == title }) {
            if let songs = try? await Audius.trending(genre: name), !songs.isEmpty { rows.append(Row(small: small, title: title, genre: name, tracks: songs)) }
        }
    }

    /// Offline mode or the Audius node was switched. Home loads again when it is next shown.
    func sourceChanged() {
        guard !Audius.allowed else { return }
        trending = []; month = []; playlists = []; genre = nil; rows = []
        problem = nil
    }

    private static func songs(_ genre: String?) async -> (name: String, tracks: [Track])? {
        guard let genre, Audius.genres.contains(genre), let songs = try? await Audius.trending(genre: genre), !songs.isEmpty else { return nil }
        return (genre, songs)
    }
}
