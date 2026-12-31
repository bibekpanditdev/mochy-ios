import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Everything the user keeps except the songs' own files: likes, playlists, listens and settings.
struct Backup: Codable, FileDocument {
    struct Song: Codable {
        var id, title, artist, album, genre, source, location, artistID, artwork, format: String
        var number: Int
        var duration: Double
        var liked: Bool
        var saved: Bool?
        var plays: Int
        var lastPlayed: Date?
        var added: Date
    }
    struct List: Codable { var id: UUID; var name: String; var tracks: [String]; var pinned: Bool; var created: Date }

    var version = 1
    var songs: [Song] = []
    var playlists: [List] = []
    var listens: [Listen] = []
    /// Property lists hold a setting of any kind.
    var settings = Data()

    static let readableContentTypes = [UTType.json]
    /// Never carried to another phone: this one's lock and card.
    private static let own: Set<Pref> = [.passcodeLock, .cardNumber]

    @MainActor init(_ library: Library) throws {
        songs = library.tracks.filter { $0.source != .demo }.map {
            Song(id: $0.id, title: $0.title, artist: $0.artist, album: $0.album, genre: $0.genre, source: $0.source.rawValue, location: $0.location, artistID: $0.artistID,
                 artwork: $0.artwork, format: $0.format, number: $0.number, duration: $0.duration, liked: $0.liked, saved: $0.saved, plays: $0.plays, lastPlayed: $0.lastPlayed, added: $0.added)
        }
        playlists = library.playlists.map { List(id: $0.id, name: $0.name, tracks: $0.trackIDs, pinned: $0.pinned, created: $0.created) }
        listens = library.listens
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
        let kept = domain.filter { key, _ in Pref(rawValue: key).map { !Self.own.contains($0) } ?? false }
        settings = try PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0)
    }

    init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(Backup.self, from: data)
        guard version == 1 else { throw CocoaError(.fileReadUnknown) }
    }

    init(configuration: ReadConfiguration) throws { try self.init(data: configuration.file.regularFileContents ?? Data()) }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: try data()) }

    /// Adds what this phone doesn't have yet. Returns the number of imported songs whose files are missing here.
    @MainActor func restore(into library: Library) -> Int {
        var missing = 0
        let tracks: [Track] = songs.compactMap { song in
            guard let source = SourceKind(rawValue: song.source) else { return nil }
            if source == .file, song.location.contains("/") || !FileManager.default.fileExists(atPath: ImportedMusic.folder.appending(path: song.location).path) { missing += 1; return nil }
            return Track(id: song.id, title: song.title, artist: song.artist, album: song.album, genre: song.genre, number: song.number, duration: song.duration, source: source,
                         location: song.location, artistID: song.artistID, artwork: song.artwork.contains("..") ? "" : song.artwork, format: song.format, liked: song.liked, saved: song.saved ?? false, plays: song.plays, lastPlayed: song.lastPlayed, added: song.added)
        }
        library.add(tracks)
        for track in tracks where track.liked && !library.isLiked(track.id) { library.toggleLike(track) }
        for list in playlists.reversed() where library.playlist(list.id) == nil {
            library.insert(Playlist(id: list.id, name: list.name, trackIDs: list.tracks.filter { library.track($0) != nil }, pinned: list.pinned, created: list.created))
        }
        library.add(listens: listens)
        if let kept = try? PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any] {
            for (key, value) in kept { if let pref = Pref(rawValue: key), !Self.own.contains(pref) { UserDefaults.standard.set(value, forKey: key) } }
            Prefs.shared.reload()
        }
        return missing
    }
}
