import AVFoundation
import Foundation
import Observation

/// Songs kept on the iPhone as the file the artist uploaded, often a WAV without any loss.
/// Only Audius songs whose artist offers the download. YouTube's songs are never saved.
@Observable @MainActor
final class Downloads {
    static let shared = Downloads()
    nonisolated static let folder = ImportedMusic.folder.appending(path: "Downloads", directoryHint: .isDirectory)

    /// The file of every downloaded song, by the song's id.
    private(set) var files: [String: URL] = [:]
    private(set) var busy: Set<String> = []

    private init() {
        let found = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        files = Dictionary(found.map { ($0.deletingPathExtension().lastPathComponent, $0) }) { first, _ in first }
    }

    /// Why a song can't be downloaded, before anyone is asked. Nil when it may be possible.
    nonisolated static func never(_ track: Track) -> String? {
        switch track.source {
        case .file: "This song is already on your iPhone."
        case .youtube, .tube: "YouTube songs are streamed, not saved."
        case .demo: "This is a made-up song."
        case .audius: nil
        }
    }

    /// Saves what the artists offer and puts it in the library. Returns what to tell the user.
    /// shortcut: stops when iOS closes the app, move to a background URLSession when long lists get cut off.
    func save(_ tracks: [Track], in library: Library) async -> String {
        let wanted = tracks.filter { Self.never($0) == nil && files[$0.id] == nil && !busy.contains($0.id) }
        guard !wanted.isEmpty else { return tracks.first.flatMap(Self.never) ?? "Already downloaded" }
        busy.formUnion(wanted.map(\.id))
        var saved = 0, problem: Error?
        for track in wanted {
            do {
                if let file = try await fetch(track) {
                    files[track.id] = file
                    library.change(track) { $0.saved = true }
                    saved += 1
                }
            } catch { problem = error }
            busy.remove(track.id)
        }
        let have = tracks.filter { files[$0.id] != nil }.count
        if let problem { return wanted.count == 1 ? "Not downloaded. \(problem.localizedDescription)" : "\(have) of \(tracks.count) songs downloaded. \(problem.localizedDescription)" }
        if tracks.count == 1 { return saved == 1 ? "Downloaded" : "The artist doesn't offer this song as a download." }
        return have == tracks.count ? "\(have) songs downloaded" : "\(have) of \(tracks.count) songs downloaded. Only some artists on Audius offer that."
    }

    /// Nil when the artist doesn't offer the song.
    private func fetch(_ track: Track) async throws -> URL? {
        guard try await Audius.about(song: track.location).download, let address = Audius.download(track.location) else { return nil }
        let (loaded, response) = try await URLSession.shared.download(from: address)
        defer { try? FileManager.default.removeItem(at: loaded) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Audius.Failure(code: status) }
        let ext = ((response.suggestedFilename ?? "") as NSString).pathExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let file = Self.folder.appending(path: "\(track.id).\(ext.isEmpty ? "mp3" : ext)")
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: loaded, to: file)
        // Fails here, not at play time, when iOS can't decode the file.
        do { _ = try AVAudioPlayer(contentsOf: file) } catch { try? FileManager.default.removeItem(at: file); throw error }
        return file
    }

    /// The song itself stays in the library and streams again.
    func remove(_ id: String) {
        guard let file = files.removeValue(forKey: id) else { return }
        try? FileManager.default.removeItem(at: file)
    }
}
