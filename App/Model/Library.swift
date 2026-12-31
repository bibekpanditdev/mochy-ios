import Foundation
import Observation
import SwiftData

/// Everything the user keeps: songs, likes, playlists and lyrics.
/// shortcut: holds all songs in memory, move to fetches with limits past ~10,000 songs.
@MainActor @Observable
final class Library {
    private(set) var tracks: [Track] = []
    private(set) var playlists: [Playlist] = []
    /// Oldest first.
    private(set) var listens: [Listen] = []
    /// Shown to the user as an alert.
    var problem: String?

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private var storedTracks: [String: StoredTrack] = [:]
    @ObservationIgnored private var storedPlaylists: [UUID: StoredPlaylist] = [:]
    private var context: ModelContext { container.mainContext }
    let inMemory: Bool

    init(inMemory: Bool = false) {
        self.inMemory = inMemory
        let schema = Schema([StoredTrack.self, StoredPlaylist.self, StoredListen.self])
        func open(_ memoryOnly: Bool) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: memoryOnly)])
        }
        var failure: String?
        do {
            container = try open(inMemory)
        } catch {
            failure = "Your library could not be opened, so changes made now will not be saved. \(error.localizedDescription)"
            // An in-memory store has nothing on disk that can fail.
            container = try! open(true)
        }
        do {
            for item in try context.fetch(FetchDescriptor<StoredTrack>()) { storedTracks[item.id] = item }
            for item in try context.fetch(FetchDescriptor<StoredPlaylist>()) { storedPlaylists[item.id] = item }
            listens = try context.fetch(FetchDescriptor<StoredListen>(sortBy: [SortDescriptor(\.date)])).map(\.listen)
        } catch {
            failure = "Your library could not be read. \(error.localizedDescription)"
        }
        problem = failure
        tracks = storedTracks.values.map(\.track).sorted { $0.added > $1.added }
        playlists = storedPlaylists.values.map(\.playlist).sorted { $0.created > $1.created }
    }

    private func save() {
        do { try context.save() } catch { problem = "Could not save. \(error.localizedDescription)" }
    }

    // MARK: Songs

    func track(_ id: String) -> Track? { storedTracks[id]?.track }
    func isLiked(_ id: String) -> Bool { tracks.first { $0.id == id }?.liked ?? false }

    /// Adds songs that are not in the library yet and returns how many were new.
    @discardableResult
    func add(_ new: [Track]) -> Int {
        var added = 0
        for track in new where storedTracks[track.id] == nil {
            let stored = StoredTrack(track)
            context.insert(stored)
            storedTracks[track.id] = stored
            tracks.append(track)
            added += 1
        }
        guard added > 0 else { return 0 }
        tracks.sort { $0.added > $1.added }
        save()
        return added
    }

    /// Changes a song, adding it first if it came from a search.
    func change(_ track: Track, _ edit: (inout Track) -> Void) {
        add([track])
        guard let i = tracks.firstIndex(where: { $0.id == track.id }) else { return }
        edit(&tracks[i])
        storedTracks[track.id]?.write(tracks[i])
        save()
    }

    func toggleLike(_ track: Track) {
        change(track) { $0.liked.toggle() }
        if let updated = self.track(track.id) {
            ScrobbleManager.shared.syncLove(updated, loved: updated.liked)
        }
    }

    func recordPlay(_ track: Track) {
        change(track) { $0.plays += 1; $0.lastPlayed = Date() }
    }

    func recordListening(_ track: Track, seconds: TimeInterval, at date: Date = Date()) {
        let listen = Listen(track: track.id, date: date, seconds: seconds)
        listens.append(listen)
        context.insert(StoredListen(listen))
        save()
    }

    /// Listens from a backup, without the ones already here.
    func add(listens new: [Listen]) {
        let known = Set(listens)
        for listen in new where !known.contains(listen) { context.insert(StoredListen(listen)); listens.append(listen) }
        listens.sort { $0.date < $1.date }
        save()
    }

    func setDuration(_ seconds: TimeInterval, for track: Track) {
        guard storedTracks[track.id] != nil, abs(track.duration - seconds) > 1 else { return }
        change(track) { $0.duration = seconds }
    }

    /// Removes the song everywhere, along with the copy made at import.
    func delete(_ track: Track) {
        guard let stored = storedTracks.removeValue(forKey: track.id) else { return }
        context.delete(stored)
        Downloads.shared.remove(track.id)
        tracks.removeAll { $0.id == track.id }
        for playlist in playlists where playlist.trackIDs.contains(track.id) {
            edit(playlist) { $0.trackIDs.removeAll { $0 == track.id } }
        }
        save()
        if track.source == .file {
            try? FileManager.default.removeItem(at: ImportedMusic.folder.appending(path: track.location))
            if !track.artwork.isEmpty, !tracks.contains(where: { $0.artwork == track.artwork }) {
                try? FileManager.default.removeItem(at: Artwork.folder.appending(path: track.artwork))
            }
        }
    }

    /// The covers of the user's own songs are gone from the disk.
    func forgetCovers() {
        for i in tracks.indices where tracks[i].source == .file && !tracks[i].artwork.isEmpty {
            tracks[i].artwork = ""
            storedTracks[tracks[i].id]?.write(tracks[i])
        }
        save()
    }

    // MARK: Lyrics

    func lyrics(for id: String) -> String? { storedTracks[id]?.lyrics }

    func setLyrics(_ text: String?, for id: String) {
        guard let stored = storedTracks[id] else { return }
        stored.lyrics = text
        save()
    }

    func lyricsOffset(for id: String) -> Double { storedTracks[id]?.lyricsOffset ?? 0 }

    func setLyricsOffset(_ seconds: Double, for id: String) {
        guard let stored = storedTracks[id] else { return }
        stored.lyricsOffset = seconds
        save()
    }

    // MARK: Playlists

    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }

    func tracks(in playlist: Playlist) -> [Track] {
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        return playlist.trackIDs.compactMap { byID[$0] }
    }

    @discardableResult
    func createPlaylist(_ name: String, tracks: [Track] = [], pinned: Bool = false) -> Playlist {
        add(tracks)
        let playlist = Playlist(id: UUID(), name: name, trackIDs: tracks.map(\.id), pinned: pinned, created: Date())
        insert(playlist)
        return playlist
    }

    func insert(_ playlist: Playlist) {
        let stored = StoredPlaylist(playlist)
        context.insert(stored)
        storedPlaylists[playlist.id] = stored
        playlists.insert(playlist, at: 0)
        save()
    }

    func edit(_ playlist: Playlist, _ change: (inout Playlist) -> Void) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        change(&playlists[i])
        storedPlaylists[playlist.id]?.write(playlists[i])
        save()
    }

    func add(_ track: Track, to playlist: Playlist) {
        add([track])
        edit(playlist) { if !$0.trackIDs.contains(track.id) { $0.trackIDs.append(track.id) } }
    }

    func delete(_ playlist: Playlist) {
        guard let stored = storedPlaylists.removeValue(forKey: playlist.id) else { return }
        context.delete(stored)
        playlists.removeAll { $0.id == playlist.id }
        save()
    }

    // MARK: Views of the songs

    var liked: [Track] { tracks.filter(\.liked) }
    /// Without the online songs that were only played once in passing.
    var kept: [Track] {
        let listed = Set(playlists.flatMap(\.trackIDs))
        return tracks.filter { $0.source == .file || $0.source == .demo || $0.liked || $0.saved || listed.contains($0.id) }
    }
    var recent: [Track] {
        tracks.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }
    }
    var mostPlayed: [Track] { tracks.filter { $0.plays > 0 }.sorted { $0.plays > $1.plays } }

    var albums: [Album] {
        Dictionary(grouping: tracks.filter { $0.albumID != nil }) { $0.albumID! }
            .filter { !Pref.albumsFromLikes.on || $1.contains(where: \.liked) }
            .map { id, songs in
                Album(id: id, title: songs[0].album, artist: songs[0].artist, tracks: songs.sorted { $0.number < $1.number })
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var artists: [Artist] {
        Dictionary(grouping: tracks.filter { !$0.artist.isEmpty }, by: \.artist)
            .map { Artist(name: $0, tracks: $1.sorted { $0.plays > $1.plays }) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var genres: [(name: String, tracks: [Track])] {
        Dictionary(grouping: tracks.filter { !$0.genre.isEmpty }, by: \.genre)
            .map { (name: $0, tracks: $1) }
            .sorted { $0.name < $1.name }
    }

    func search(_ text: String) -> [Track] {
        let words = text.split(separator: " ")
        guard !words.isEmpty else { return [] }
        let named = tracks.filter { track in
            let haystack = "\(track.title) \(track.artist) \(track.album)"
            return words.allSatisfy { haystack.localizedStandardContains($0) }
        }
        // Then the songs that sing these words. Three letters are in every song.
        guard text.count > 3 else { return named }
        let known = Set(named.map(\.id))
        return named + tracks.filter { track in
            guard !known.contains(track.id), let stored = lyrics(for: track.id) else { return false }
            // The times between the words are only taken out of lyrics that have all the words.
            return words.allSatisfy { stored.localizedStandardContains($0) } && LRC.text(stored).localizedStandardContains(text)
        }
    }
}
