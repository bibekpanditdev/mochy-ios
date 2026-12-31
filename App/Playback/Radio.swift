import Foundation

extension PlayerModel {
    /// An endless-feeling mix around a song or a list: more by the same artists and from the same genres.
    /// A song that is already playing goes on, and only what comes after it changes.
    func startRadio(_ seeds: [Track], name: String, library: Library) async {
        guard let first = seeds.first else { return }
        let artists = Set(seeds.map(\.artist)), genres = Set(seeds.map(\.genre)).subtracting([""])
        // YouTube songs can't go on in the background, so a mix leaves them out.
        let own = library.tracks.filter { $0.source != .youtube && !Pref.hides($0.artist) && (artists.contains($0.artist) || genres.contains($0.genre)) }
        var online: [Track] = []
        if first.source != .demo, !Pref.offline.on {
            let artist = seeds.first { !$0.artistID.isEmpty }?.artistID, genre = genres.first { Audius.genres.contains($0) }
            async let more = Self.songs(by: artist)
            async let trending = Self.songs(in: genre)
            online = await Array(more.prefix(12)) + trending
        }
        var seen = Set(seeds.count == 1 ? [first.id] : [])
        let mix = Array((own + online + (seeds.count > 1 ? seeds : [])).filter { seen.insert($0.id).inserted }.shuffled().prefix(60))
        guard !mix.isEmpty else { notice = "No similar songs found"; return }
        let title = "\(name) radio"
        if seeds.count > 1 { play(mix, title: title) }
        else if current?.id == first.id { editQueue { $0.follow(with: mix, title: title) } }
        else { play([first] + mix, title: title) }
        notice = "Radio started"
    }

    private static func songs(by artist: String?) async -> [Track] {
        guard let artist else { return [] }
        return (try? await Audius.songs(byArtist: artist)) ?? []
    }

    private static func songs(in genre: String?) async -> [Track] {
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
