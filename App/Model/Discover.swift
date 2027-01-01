import Foundation
import Observation

/// Online Home feed & personalized recommendation shelves powered by YouTube Music (`next` / `Related` / `artistRadio`)
/// and Mochy's exponential time-decay `TasteEngine`, with Audius as fallback when YouTube is switched off.
@MainActor @Observable
final class Discover {
    struct RecommendationShelf: Identifiable {
        let id: String
        let eyebrow: String
        let title: String
        let tracks: [Track]
        let collections: [YouTubeMusic.YTMCollection]
    }

    /// Personalized recommendations from YouTube Music's algorithm seeded by what you listen to.
    private(set) var picks: [Track] = []
    /// "Because you like <Song>" shelves grown from YouTube Music's `Related` (`MPTRt...`) tab.
    private(set) var becauseYouLike: [RecommendationShelf] = []
    /// "More like <Artist>" shelves grown from YouTube Music's artist radio (minus the seed artist, 1 song per similar artist).
    private(set) var moreLikeArtists: [RecommendationShelf] = []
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
        return pool.prefix(4).map { song in
            HomeFeed.Hero(
                id: song.id,
                label: !picks.isEmpty ? "Picked for you" : "Trending now",
                title: song.title,
                cover: song.cover,
                tracks: [song],
                route: song.artistRoute
            )
        }
    }

    /// Loads Home & personalized recommendations from YouTube Music using the user's time-decayed `TasteEngine.Profile`.
    func load(favourite: String?, library: Library? = nil, seeds: [Track] = []) async {
        guard enabled, !Pref.offline.on, !loading else { return }

        let profile: TasteEngine.Profile
        if let library {
            profile = TasteEngine.buildProfile(from: library)
        } else {
            profile = TasteEngine.buildProfile(tracks: seeds, listens: [])
        }
        let activeSeeds = !profile.songSeeds.isEmpty ? profile.songSeeds : seeds.filter { $0.source != .demo }
        let seedKey = activeSeeds.prefix(4).map(\.id).joined(separator: "|") + "::" + profile.topArtists.prefix(2).map(\.name).joined(separator: "|")
        let needsMain = trending.isEmpty || loaded.timeIntervalSinceNow < -6 * 3600
        let needsPicks = YouTubeMusic.allowed && (!activeSeeds.isEmpty || !profile.topArtists.isEmpty) && seedKey != lastSeedKey
        guard needsMain || needsPicks else { return }

        loading = true
        defer { loading = false }

        if YouTubeMusic.allowed {
            if needsPicks {
                await loadPersonalizedShelves(profile: profile, seeds: activeSeeds)
                if !picks.isEmpty || !becauseYouLike.isEmpty || !moreLikeArtists.isEmpty {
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
            if !trending.isEmpty || !ytPlaylists.isEmpty || !picks.isEmpty || !becauseYouLike.isEmpty { return }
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

    private func loadPersonalizedShelves(profile: TasteEngine.Profile, seeds: [Track]) async {
        // 1. Resolve video IDs for top 4 distinct-artist song seeds.
        var resolvedSeeds: [(track: Track, videoId: String)] = []
        for seed in seeds.prefix(4) {
            if let vid = await YouTubeMusic.resolveVideoId(for: seed),
               !resolvedSeeds.contains(where: { $0.videoId == vid }) {
                resolvedSeeds.append((seed, vid))
            }
        }

        // 2. Fetch Up Next (`RDAMVM`) + Related (`MPTRt...`) in parallel across seeds.
        var radioBuckets: [[Track]] = []
        var becauseShelves: [RecommendationShelf] = []

        await withTaskGroup(of: (Int, Track, YouTubeMusic.UpNextResult?, YouTubeMusic.RelatedPage?).self) { group in
            for (idx, item) in resolvedSeeds.enumerated() {
                group.addTask {
                    let up = try? await YouTubeMusic.upNext(videoId: item.videoId)
                    var rel: YouTubeMusic.RelatedPage? = nil
                    if idx < 2, let relId = up?.relatedBrowseId {
                        rel = try? await YouTubeMusic.related(browseId: relId)
                    }
                    return (idx, item.track, up, rel)
                }
            }
            var orderedResults: [(Int, Track, YouTubeMusic.UpNextResult?, YouTubeMusic.RelatedPage?)] = []
            for await entry in group { orderedResults.append(entry) }
            orderedResults.sort { $0.0 < $1.0 }

            for (_, seedTrack, up, rel) in orderedResults {
                if let up, !up.tracks.isEmpty {
                    let filtered = up.tracks.filter { $0.id != seedTrack.id && $0.location != seedTrack.location }
                    if !filtered.isEmpty { radioBuckets.append(filtered) }
                }
                if let rel {
                    let relTracks = TasteEngine.pickHomeTracks(
                        candidates: rel.songs.filter { $0.id != seedTrack.id && $0.location != seedTrack.location },
                        profile: profile,
                        limit: 12,
                        perArtist: 2
                    )
                    if !relTracks.isEmpty || !rel.playlists.isEmpty {
                        becauseShelves.append(RecommendationShelf(
                            id: "because-\(seedTrack.id)",
                            eyebrow: "Because you like",
                            title: seedTrack.title,
                            tracks: relTracks,
                            collections: Array(rel.playlists.prefix(4))
                        ))
                    }
                }
            }
        }

        // Interleave radio buckets across seeds and rank with 75% fresh / 25% familiar + artist diversity cap.
        var interleaved: [Track] = []
        let maxLen = radioBuckets.map(\.count).max() ?? 0
        for i in 0..<maxLen {
            for bucket in radioBuckets where i < bucket.count {
                interleaved.append(bucket[i])
            }
        }
        let picked = TasteEngine.pickHomeTracks(candidates: interleaved, profile: profile, limit: 24, perArtist: 2)
        if !picked.isEmpty { picks = picked }
        if !becauseShelves.isEmpty { becauseYouLike = becauseShelves }

        // 3. "More like <Artist>" shelves (artist radio minus the seed artist, 1 song per similar artist).
        var artistShelves: [RecommendationShelf] = []
        for artistSeed in profile.topArtists.prefix(2) {
            var channelID = artistSeed.channelID
            if !channelID.hasPrefix("UC") {
                if let found = (try? await YouTubeMusic.artists(artistSeed.name))?.first {
                    channelID = found.id
                }
            }
            guard channelID.hasPrefix("UC") else { continue }
            if let radio = try? await YouTubeMusic.artistRadio(browseId: channelID), !radio.isEmpty {
                let similar = TasteEngine.pickHomeTracks(
                    candidates: radio,
                    profile: profile,
                    excludeArtist: artistSeed.name,
                    limit: 12,
                    perArtist: 1
                )
                if similar.count >= 3 {
                    artistShelves.append(RecommendationShelf(
                        id: "more-like-\(channelID)",
                        eyebrow: "More like",
                        title: artistSeed.name,
                        tracks: similar,
                        collections: []
                    ))
                }
            }
        }
        if !artistShelves.isEmpty { moreLikeArtists = artistShelves }
    }

    /// Offline mode, YouTube, or Audius node was switched. Home reloads when shown next.
    func sourceChanged() {
        picks = []; becauseYouLike = []; moreLikeArtists = []
        trending = []; month = []; ytShelves = []; ytPlaylists = []; newReleases = []
        playlists = []; genre = nil; rows = []; problem = nil; loaded = .distantPast; lastSeedKey = ""
    }

    private static func audiusGenre(_ genre: String?) async -> (name: String, tracks: [Track])? {
        guard let genre, Audius.genres.contains(genre), let songs = try? await Audius.trending(genre: genre), !songs.isEmpty else { return nil }
        return (genre, songs)
    }
}
