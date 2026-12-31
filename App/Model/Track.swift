import Foundation
import SwiftData

enum SourceKind: String, Codable {
    /// `youtube` plays in YouTube's own player, `tube` is the sound alone.
    /// `monochrome` streams lossless FLAC from a Monochrome Conductor/Streamer/Relay server.
    /// `jioSaavn` streams plain AAC up to 320 kbps from JioSaavn (zero account, zero API key).
    /// `navidrome` streams from the user's self-hosted Navidrome / OpenSubsonic server.
    /// `webModule` streams from a user-installed HTTP manifest or JS script module (`location` = `"<moduleId>|<trackId>"`).
    case demo, file, youtube, audius, tube, monochrome, jioSaavn, navidrome, webModule
}

/// A song as the screens and the player see it. `StoredTrack` is its saved form.
struct Track: Identifiable, Hashable {
    let id: String
    var title: String
    var artist: String
    var album = ""
    var genre = ""
    var number = 0
    var duration: TimeInterval = 0
    var source: SourceKind
    /// The file's name in `ImportedMusic.folder`, the YouTube video id or the Audius song id.
    var location = ""
    /// The artist's Audius id. Empty for other sources.
    var artistID = ""
    /// An image's name in `Artwork.folder`, or a web address. Empty when there is none.
    var artwork = ""
    /// FLAC, MP3…
    var format = ""
    var liked = false
    /// Put in the library by hand. Songs that were only played once in passing are not.
    var saved = false
    var plays = 0
    var lastPlayed: Date?
    var added = Date()

    var cover: Cover {
        if artwork.hasPrefix("https://"), let url = URL(string: artwork) { return .remote(url) }
        if !artwork.isEmpty { return .file(artwork) }
        return .generated(album.isEmpty ? id : "\(album)|\(artist)")
    }

    /// The same song for YouTube's own player.
    var video: Track {
        Track(id: "yt-\(location)", title: title, artist: artist, album: album, genre: genre, duration: duration, source: .youtube, location: location, artwork: artwork)
    }

    var artistRoute: Route { artistID.isEmpty ? .artist(artist) : .onlineArtist(id: artistID, name: artist) }

    var albumID: String? { album.isEmpty ? nil : "\(album)|\(artist)" }
}

struct Playlist: Identifiable, Hashable {
    let id: UUID
    var name: String
    var trackIDs: [String]
    var pinned: Bool
    var created: Date
}

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let tracks: [Track]
    var cover: Cover { tracks.first?.cover ?? .generated(id) }
}

struct Artist: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let tracks: [Track]
    var plays: Int { tracks.reduce(0) { $0 + $1.plays } }
    var cover: Cover { tracks.first?.cover ?? .generated(name) }
}

@Model
final class StoredTrack {
    @Attribute(.unique) var id: String
    var title = ""
    var artist = ""
    var album = ""
    var genre = ""
    var number = 0
    var duration: Double = 0
    var source = SourceKind.file.rawValue
    var location = ""
    var artistID = ""
    var artwork = ""
    var format = ""
    var liked = false
    var saved = false
    var plays = 0
    var lastPlayed: Date?
    var added = Date()
    /// Their first line says where they come from, see `LyricsCredit`. Nil until looked up.
    var lyrics: String?
    /// How many seconds earlier the lyrics are shown than they are timed.
    var lyricsOffset = 0.0

    init(_ track: Track) {
        id = track.id
        write(track)
    }

    func write(_ track: Track) {
        title = track.title; artist = track.artist; album = track.album; genre = track.genre
        number = track.number; duration = track.duration; source = track.source.rawValue
        location = track.location; artistID = track.artistID; artwork = track.artwork; format = track.format
        liked = track.liked; saved = track.saved; plays = track.plays; lastPlayed = track.lastPlayed; added = track.added
    }

    var track: Track {
        Track(id: id, title: title, artist: artist, album: album, genre: genre, number: number, duration: duration,
              source: SourceKind(rawValue: source) ?? .file, location: location, artistID: artistID, artwork: artwork, format: format,
              liked: liked, saved: saved, plays: plays, lastPlayed: lastPlayed, added: added)
    }
}

/// One time a song was heard, for the listening stats.
struct Listen: Codable, Hashable {
    let track: String
    let date: Date
    let seconds: Double
}

@Model
final class StoredListen {
    var track = ""
    var date = Date()
    var seconds = 0.0

    init(_ listen: Listen) { track = listen.track; date = listen.date; seconds = listen.seconds }
    var listen: Listen { Listen(track: track, date: date, seconds: seconds) }
}

@Model
final class StoredPlaylist {
    @Attribute(.unique) var id: UUID
    var name = ""
    /// Kept as ids because a SwiftData relationship does not remember its order.
    var trackIDs: [String] = []
    var pinned = false
    var created = Date()

    init(_ playlist: Playlist) {
        id = playlist.id
        write(playlist)
    }

    func write(_ playlist: Playlist) {
        name = playlist.name; trackIDs = playlist.trackIDs; pinned = playlist.pinned; created = playlist.created
    }

    var playlist: Playlist { Playlist(id: id, name: name, trackIDs: trackIDs, pinned: pinned, created: created) }
}
