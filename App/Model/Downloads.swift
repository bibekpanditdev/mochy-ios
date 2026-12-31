import AVFoundation
import Foundation
import Observation

/// Songs kept on the iPhone for offline playback: YouTube Music audio, Monochrome lossless FLAC,
/// custom module streams, and Audius downloads offered by their artists.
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
        case .demo: "This is a made-up song."
        case .youtube: YouTubeMusic.allowed ? nil : "Turn on InnerTubeX in Modules › YouTube to save YouTube songs."
        case .tube, .audius, .monochrome, .jioSaavn, .navidrome, .webModule: nil
        }
    }

    /// Saves songs for offline playback and puts them in the library. Returns what to tell the user.
    func save(_ tracks: [Track], in library: Library) async -> String {
        let wanted = tracks.filter { Self.never($0) == nil && files[$0.id] == nil && !busy.contains($0.id) }
        guard !wanted.isEmpty else { return tracks.first.flatMap(Self.never) ?? "Already downloaded" }
        busy.formUnion(wanted.map(\.id))
        var saved = 0, problem: Error?
        for track in wanted {
            do {
                if let file = try await fetch(track) {
                    files[track.id] = file
                    let ext = file.pathExtension.uppercased()
                    library.change(track) {
                        $0.saved = true
                        if !ext.isEmpty { $0.format = ext }
                    }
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

    /// Nil when the source doesn't offer the song as a download.
    private func fetch(_ track: Track) async throws -> URL? {
        // Optional Monochrome FLAC upgrade when download order prioritizes Monochrome first and Monochrome is ready.
        if track.source != .monochrome,
           Pref.monochromeAutoSwap.on,
           Pref.downloadOrder.list.first == "Monochrome",
           Monochrome.isReadyToPlay,
           let upgraded = try? await Monochrome.bestMatch(for: track),
           let stream = try? await Monochrome.stream(for: upgraded) {
            return try await downloadFile(from: stream.url, headers: [:], trackID: track.id, fallbackExtension: stream.isFlac ? "flac" : "m4a")
        }

        switch track.source {
        case .audius:
            guard try await Audius.about(song: track.location).download, let address = Audius.download(track.location) else { return nil }
            return try await downloadFile(from: address, headers: [:], trackID: track.id, fallbackExtension: "mp3")
        case .tube, .youtube:
            do {
                let sound = try await YouTubeMusic.sound(for: track, quality: Pref.ytDownloadQuality.text, allowHLS: false)
                return try await downloadFile(from: sound.url, headers: sound.headers, trackID: track.id, fallbackExtension: "m4a")
            } catch let ytError {
                if let js = await JioSaavn.fallbackStream(for: track) {
                    return try await downloadFile(from: js.url, headers: js.headers, trackID: track.id, fallbackExtension: "m4a")
                }
                throw ytError
            }
        case .jioSaavn:
            let stream = try await JioSaavn.stream(for: track)
            return try await downloadFile(from: stream.url, headers: stream.headers, trackID: track.id, fallbackExtension: "m4a")
        case .navidrome:
            let url = try Navidrome.streamURL(for: track.location)
            let ext = track.format.isEmpty ? "flac" : track.format.lowercased()
            return try await downloadFile(from: url, headers: [:], trackID: track.id, fallbackExtension: ext)
        case .monochrome:
            do {
                let stream = try await Monochrome.stream(for: track)
                return try await downloadFile(from: stream.url, headers: [:], trackID: track.id, fallbackExtension: stream.isFlac ? "flac" : "m4a")
            } catch let mcError {
                if let fallback = await Monochrome.fallbackSound(for: track, allowHLS: false) {
                    let ext = fallback.source == "Audius" ? "mp3" : "m4a"
                    return try await downloadFile(from: fallback.url, headers: fallback.headers, trackID: track.id, fallbackExtension: ext)
                }
                throw mcError
            }
        case .webModule:
            let stream = try await CustomModules.shared.stream(for: track)
            return try await downloadFile(from: stream.url, headers: stream.headers, trackID: track.id, fallbackExtension: stream.fileExtension)
        case .file, .demo:
            return nil
        }
    }

    private func downloadFile(from address: URL, headers: [String: String], trackID: String, fallbackExtension: String) async throws -> URL {
        var request = URLRequest(url: address, timeoutInterval: max(Pref.wait * 4, 45))
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let (loaded, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: loaded) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw Audius.Failure(code: status) }
        let suggestedExt = ((response.suggestedFilename ?? "") as NSString).pathExtension.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let allowedExts: Set<String> = ["flac", "m4a", "mp3", "wav", "aac", "aiff", "alac", "mp4", "ogg", "opus"]
        let ext = allowedExts.contains(suggestedExt) ? suggestedExt : fallbackExtension
        let safeID = trackID.replacingOccurrences(of: "/", with: "_")
        let file = Self.folder.appending(path: "\(safeID).\(ext.isEmpty ? "m4a" : ext)")
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: loaded, to: file)
        // Fails here, not at play time, when iOS can't decode the file.
        let asset = AVURLAsset(url: file)
        let playable = (try? await asset.load(.isPlayable)) ?? false
        if !playable {
            do { _ = try AVAudioPlayer(contentsOf: file) } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        }
        return file
    }

    /// The song itself stays in the library and streams again.
    func remove(_ id: String) {
        guard let file = files.removeValue(forKey: id) else { return }
        try? FileManager.default.removeItem(at: file)
    }
}
