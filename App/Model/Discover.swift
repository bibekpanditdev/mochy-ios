import Foundation
import Observation

/// Online Home feed & recommendations: powered by YouTube Music (InnerTube) + personalized "Your picks" radio first,
/// with Audius as fallback when YouTube is switched off.
@MainActor @Observable
final class Discover {
    /// Personalized recommendations from YouTube Music's algorithm seeded by what you listen to.
    private(set) var picks: [Track] = []
    private(set) var trending: [Track] = []
    private(set) var month: [Track] = []
    private(set) var ytShelves: [YouTubeMusic.HomeShelf] = []
    private(set) var ytPlaylists: [YouTubeMusic.YTMCollection] = []
    private(set) var newReleases: [YouTubeMusic.YTMCollection] = []
    private(set) var playlists: [Audius.Playlist] = []
    private(set) var genre: (name: String, tracks: [Track])?
    /// Curated genre rows on Home.
    private(set) var rows: [Row] = []
    private(set) var loading = false
    private(set) var problem: String?
    /// Off for the `-demo` and `-empty` runs, so their screens never depend on the network.
    let enabled: Bool
    @ObservationIgnored private var loaded = Date.distantPast
    @ObservationIgnored private var lastSeedKey = ""

    init(enabled: Bool) { self.enabled = enabled }

    struct Row: Identifiable { var id: String { title }; let small: String; let title: String; let genre: String; let tracks: [Track] }
    static let shelves = [
        ("Try something new", "Pop & hits", "Pop"),
        ("Try something new", "Indie & alternative", "Alternative"),
        ("Try something new", "Dance & electronic", "Electronic"),
        ("Try something new", "Music from around the world", "World"),
    ]

    var heroes: [HomeFeed.Hero] {
        let pool = !picks.isEmpty ? picks : trending
        return pool.prefix(4).enumerated().map { i, song in
            HomeFeed.Hero(
                id: song.id,
                label: !picks.isEmpty ? "Picked for you" : "Trending now",
                title: song.title,
                cover: song.cover,
                tracks: Array(pool.dropFirst(i)),
                route: song.artistRoute
            )
        }
    }

    /// Loads Home & recommendations from YouTube Music (InnerTube) first, refreshing personalized picks when listening history changes.
    func load(favourite: String?, seeds: [Track] = []) async {
        guard enabled, !Pref.offline.on, !loading else { return }
        let seedKey = seeds.prefix(3).map(\.id).joined(separator: "|")
        let needsMain = trending.isEmpty || loaded.timeIntervalSinceNow < -6 * 3600
        let needsPicks = YouTubeMusic.allowed && !seeds.isEmpty && seedKey != lastSeedKey
        guard needsMain || needsPicks else { return }

        loading = true
        defer { loading = false }

        if YouTubeMusic.allowed {
            if needsPicks {
                let rec = await YouTubeMusic.recommendations(from: seeds, limit: 24)
                if !rec.isEmpty {
                    picks = rec
                    lastSeedKey = seedKey
                }
            }
            if needsMain {
                do {
                    let feed = try await YouTubeMusic.home()
                    ytShelves = feed.shelves
                    ytPlaylists = feed.playlists
                    newReleases = feed.newReleases
                    if !feed.trending.isEmpty {
                        trending = feed.trending
                        month = Array(feed.trending.dropFirst(min(10, feed.trending.count)).prefix(16))
                    }
                    loaded = Date()
                    problem = nil
                } catch {
                    if trending.isEmpty { problem = error.localizedDescription }
                }

                if let fav = favourite, !fav.isEmpty,
                   let songs = try? await YouTubeMusic.genreSongs(fav), !songs.isEmpty {
                    genre = (fav, songs)
                }

                if ytShelves.isEmpty {
                    for (small, title, name) in Self.shelves where !rows.contains(where: { $0.title == title }) {
                        if let songs = try? await YouTubeMusic.genreSongs(name), !songs.isEmpty {
                            rows.append(Row(small: small, title: title, genre: name, tracks: songs))
                        }
                    }
                }
            }
            if !trending.isEmpty || !ytPlaylists.isEmpty || !picks.isEmpty { return }
        }

        // Fallback to Audius if YouTube Music is switched off or unreachable.
        guard Audius.allowed, needsMain else { return }
        async let popular = try? Audius.playlists()
        async let best = try? Audius.trending(month: true)
        async let similar = Self.audiusGenre(favourite)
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
            if let songs = try? await Audius.trending(genre: name), !songs.isEmpty {
                rows.append(Row(small: small, title: title, genre: name, tracks: songs))
            }
        }
    }

    /// Offline mode, YouTube, or Audius node was switched. Home reloads when shown next.
    func sourceChanged() {
        picks = []; trending = []; month = []; ytShelves = []; ytPlaylists = []; newReleases = []
        playlists = []; genre = nil; rows = []; problem = nil; loaded = .distantPast; lastSeedKey = ""
    }

    private static func audiusGenre(_ genre: String?) async -> (name: String, tracks: [Track])? {
        guard let genre, Audius.genres.contains(genre), let songs = try? await Audius.trending(genre: genre), !songs.isEmpty else { return nil }
        return (genre, songs)
    }
}
