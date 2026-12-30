import Foundation
import Observation

/// The online songs and playlists on Home.
@MainActor @Observable
final class Discover {
    private(set) var trending: [Track] = []
    private(set) var month: [Track] = []
    private(set) var playlists: [Audius.Playlist] = []
    private(set) var genre: (name: String, tracks: [Track])?
    private(set) var loading = false
    private(set) var problem: String?
    /// Off for the `-demo` and `-empty` runs, so their screens never depend on the network.
    let enabled: Bool
    @ObservationIgnored private var loaded = Date.distantPast

    init(enabled: Bool) { self.enabled = enabled }

    var heroes: [HomeFeed.Hero] {
        trending.prefix(4).enumerated().map { i, song in
            HomeFeed.Hero(id: song.id, label: "Trending now", title: song.title, cover: song.cover,
                          tracks: Array(trending.dropFirst(i)), route: song.artistRoute)
        }
    }

    /// Loads again after six hours, or sooner when nothing came. `favourite` is the genre the user plays most.
    func load(favourite: String?) async {
        guard enabled, !loading, trending.isEmpty || loaded.timeIntervalSinceNow < -6 * 3600 else { return }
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
    }

    private static func songs(_ genre: String?) async -> (name: String, tracks: [Track])? {
        guard let genre, Audius.genres.contains(genre), let songs = try? await Audius.trending(genre: genre), !songs.isEmpty else { return nil }
        return (genre, songs)
    }
}
