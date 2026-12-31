import Foundation
import Observation

/// Reads the playlists other apps export as .csv.
enum SongList {
    struct Wanted: Hashable { var title: String; var artist: String; var list: String }

    /// Rows of cells. Quoted cells may hold commas, line breaks and doubled quotes.
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
        var rest = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "")[...]
        while let c = rest.popFirst() {
            if quoted {
                if c != "\"" { cell.append(c) } else if rest.first == "\"" { cell.append(c); rest.removeFirst() } else { quoted = false }
            } else if c == "\"" { quoted = true }
            else if c == "," { row.append(cell); cell = "" }
            else if c == "\n" { row.append(cell); rows.append(row); row = []; cell = "" }
            else { cell.append(c) }
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    /// Knows the headings of Exportify, TuneMyMusic and Soundiiz. Nil when there is no title column.
    static func read(_ text: String, name: String) -> [Wanted]? {
        let rows = rows(text)
        guard let head = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else { return nil }
        func column(_ names: String...) -> Int? { names.lazy.compactMap { head.firstIndex(of: $0) }.first }
        guard let title = column("track name", "title", "track", "song", "name") else { return nil }
        let artist = column("artist name(s)", "artist name", "artist", "artists"), list = column("playlist name", "playlist")
        func cell(_ row: [String], _ i: Int?) -> String { i.flatMap { row.indices.contains($0) ? row[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? "" }
        return rows.dropFirst().compactMap { row in
            let song = cell(row, title), from = cell(row, list)
            return song.isEmpty ? nil : Wanted(title: song, artist: cell(row, artist), list: from.isEmpty ? name : from)
        }
    }

    /// Letters and digits only, without what stands in brackets.
    static func plain(_ text: String) -> String {
        String(text.replacing(/[(\[].*?[)\]]/, with: "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
    }

    /// The first song that is really the wanted one, not just near it.
    static func match(_ wanted: Wanted, in found: [Track]) -> Track? {
        let title = plain(wanted.title), artists = wanted.artist.split(whereSeparator: { ",;&".contains($0) }).map { plain(String($0)) }.filter { !$0.isEmpty }
        guard !title.isEmpty else { return nil }
        return found.first { track in
            let song = plain(track.title), by = plain(track.artist)
            return (song == title || song.contains(title)) && (artists.isEmpty || artists.contains { by.contains($0) || song.contains($0) || (by.count > 3 && $0.contains(by)) })
        }
    }
}

/// Looks up every song of a list on Audius and makes playlists of the ones it has.
@MainActor @Observable
final class PlaylistImport {
    static let shared = PlaylistImport()
    private(set) var total = 0
    private(set) var done = 0
    private(set) var found = 0
    private(set) var missing: [String] = []
    private(set) var lists: [String] = []
    private(set) var running = false
    private(set) var stopped = false
    @ObservationIgnored private var job: Task<Void, Never>?

    /// Playlist id to app, one pair a line.
    private static var origins: [String: String] {
        Dictionary(Pref.importedFrom.text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { $1 })
    }

    static func playlists(from service: String, in library: Library) -> [Playlist] {
        let origins = origins
        return library.playlists.filter { origins[$0.id.uuidString] == service }
    }

    static func songs(from service: String, in library: Library) -> [Track] {
        playlists(from: service, in: library).flatMap { library.tracks(in: $0) }.uniqued()
    }

    func start(_ wanted: [SongList.Wanted], from service: String, library: Library) {
        guard !running else { return }
        total = wanted.count; done = 0; found = 0; missing = []; lists = []; running = true; stopped = false
        job = Task {
            var songs: [String: [Track]] = [:], order: [String] = []
            for want in wanted {
                if !order.contains(want.list) { order.append(want.list) }
                let own = SongList.match(want, in: library.search(want.title))
                var hit = own
                let words = "\(want.title) \(want.artist.split(separator: ",").first ?? "")"
                if hit == nil, Monochrome.isReadyToPlay { hit = SongList.match(want, in: (try? await Monochrome.songs(words, limit: 8)) ?? []) }
                if hit == nil, YouTubeMusic.allowed { hit = SongList.match(want, in: (try? await YouTubeMusic.songs(words)) ?? []) }
                if hit == nil, JioSaavn.allowed { hit = SongList.match(want, in: (try? await JioSaavn.songs(words, limit: 8)) ?? []) }
                if hit == nil, Navidrome.allowed { hit = SongList.match(want, in: (try? await Navidrome.songs(words, limit: 8)) ?? []) }
                if hit == nil { hit = SongList.match(want, in: (try? await Audius.songs(words)) ?? []) }
                if hit == nil, Monochrome.allowed, !Monochrome.isReadyToPlay { hit = SongList.match(want, in: (try? await Monochrome.songs(words, limit: 8)) ?? []) }
                if Task.isCancelled { break }
                if let hit { found += 1; songs[want.list, default: []].append(hit) } else { missing.append(want.artist.isEmpty ? want.title : "\(want.artist) - \(want.title)") }
                done += 1
            }
            for name in order { if let tracks = songs[name] {
                let list = library.createPlaylist(name, tracks: tracks.uniqued())
                Prefs.shared.set(.importedFrom, Pref.importedFrom.text + "\(list.id.uuidString)|\(service)\n")
                lists.append(name)
            } }
            stopped = done < total
            running = false
        }
    }

    func stop() { job?.cancel() }
}

private extension Array where Element == Track {
    func uniqued() -> [Track] { var seen: Set<String> = []; return filter { seen.insert($0.id).inserted } }
}
