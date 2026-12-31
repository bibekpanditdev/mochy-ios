import Foundation

extension PlayerModel {
    /// An endless mix around a song or list powered by YouTube Music's own Up Next / Radio algorithm (`RDAMVM`),
    /// blended with matching songs from Your Library, falling back to Audius when YouTube is off.
    func startRadio(_ seeds: [Track], name: String, library: Library) async {
        guard let first = seeds.first else { return }
        let artists = Set(seeds.map(\.artist)), genres = Set(seeds.map(\.genre)).subtracting([""])
        let own = library.tracks.filter { $0.source != .youtube && !Pref.hides($0.artist) && (artists.contains($0.artist) || genres.contains($0.genre)) }
        var online: [Track] = []
        if first.source != .demo, !Pref.offline.on {
            if YouTubeMusic.allowed {
                if let vid = await YouTubeMusic.resolveVideoId(for: first),
                   let ytmRadio = try? await YouTubeMusic.radio(videoId: vid), !ytmRadio.isEmpty {
                    online = ytmRadio
                }
            }
            if online.isEmpty, Audius.allowed {
                let artist = seeds.first { !$0.artistID.isEmpty && !$0.artistID.hasPrefix("UC") }?.artistID
                let genre = genres.first { Audius.genres.contains($0) }
                async let more = Self.audiusByArtist(artist)
                async let trending = Self.audiusInGenre(genre)
                online = await Array(more.prefix(12)) + trending
            }
        }
        var seen = Set(seeds.count == 1 ? [first.id] : [])
        // Preserve YouTube Music's ranked recommendation order first, then sprinkle library matches.
        let ordered = online + own.shuffled() + (seeds.count > 1 ? seeds : [])
        let mix = Array(ordered.filter { seen.insert($0.id).inserted }.prefix(60))
        guard !mix.isEmpty else { notice = "No similar songs found"; return }
        let title = "\(name) radio"
        if seeds.count > 1 { play(mix, title: title) }
        else if current?.id == first.id { editQueue { $0.follow(with: mix, title: title) } }
        else { play([first] + mix, title: title) }
        notice = "Radio started"
    }

    /// Automatically appends YouTube Music Up Next recommendations when the queue ends, just like YouTube Music / Android Mochy.
    func autoQueueUpNext(after finished: Track, library: Library) async -> Bool {
        guard Pref.autoplayRadio.on, !Pref.offline.on, finished.source != .demo else { return false }
        var nextTracks: [Track] = []
        if YouTubeMusic.allowed, let vid = await YouTubeMusic.resolveVideoId(for: finished),
           let radio = try? await YouTubeMusic.radio(videoId: vid) {
            nextTracks = radio
        }
        if nextTracks.isEmpty {
            let own = library.tracks.filter { $0.id != finished.id && $0.source != .youtube && $0.source != .demo && !Pref.hides($0.artist) }.shuffled()
            nextTracks = Array(own.prefix(20))
        }
        var played = Set(queue.items.map(\.track.id))
        played.insert(finished.id)
        let fresh = nextTracks.filter { played.insert($0.id).inserted }
        guard !fresh.isEmpty, current?.id == finished.id, !isPlaying else { return false }
        var advanced = false
        editQueue {
            $0.follow(with: Array(fresh.prefix(25)), title: "Up Next Radio")
            advanced = $0.advance(ended: true)
        }
        return advanced
    }

    private static func audiusByArtist(_ artist: String?) async -> [Track] {
        guard let artist else { return [] }
        return (try? await Audius.songs(byArtist: artist)) ?? []
    }

    private static func audiusInGenre(_ genre: String?) async -> [Track] {
        guard let genre else { return [] }
        return (try? await Audius.trending(genre: genre)) ?? []
    }

    /// A song's name was changed.
    func rename(_ track: Track) {
        editQueue { $0.update(track) }
        nowPlaying.update(self)
        if current?.id == track.id, !lyrics.isSynced { lyrics.load(track) }
    }
}
