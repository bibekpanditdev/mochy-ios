import AVFoundation
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Copies audio files picked in the Files app into the app and reads their tags.
enum ImportedMusic {
    static let folder = URL.applicationSupportDirectory.appending(path: "Music", directoryHint: .isDirectory)

    struct Result {
        var tracks: [Track] = []
        var failed: [String] = []
    }

    static func read(_ urls: [URL]) async -> Result {
        var result = Result()
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            for song in songs(at: url) {
                do { result.tracks.append(try await read(song)) } catch { result.failed.append(song.lastPathComponent) }
            }
        }
        return result
    }

    /// The file itself, or every song in a folder and the folders in it.
    static func songs(at url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return [url] }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.contentTypeKey], options: [.skipsHiddenFiles])
        return (files?.compactMap { $0 as? URL } ?? []).filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .audio) == true }
    }

    private static func read(_ url: URL) async throws -> Track {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        // Named after its contents, so importing the same file twice gives one song.
        let digest = SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe))
        let id = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        let ext = url.pathExtension.lowercased()
        let copy = folder.appending(path: "\(id).\(ext)")
        let isNew = !files.fileExists(atPath: copy.path)
        if isNew { try files.copyItem(at: url, to: copy) }

        do {
            // Fails here, not at play time, when iOS can't decode the file.
            let player = try AVAudioPlayer(contentsOf: copy)
            var track = Track(id: id, title: url.deletingPathExtension().lastPathComponent, artist: "Unknown artist",
                              duration: player.duration, source: .file, location: copy.lastPathComponent,
                              format: ext.uppercased())
            try await readTags(AVURLAsset(url: copy), into: &track)
            if Pref.autoMetadata.on, track.artist == "Unknown artist", let named = named(track.title) { (track.artist, track.title) = named }
            return track
        } catch {
            if isNew { try? files.removeItem(at: copy) }
            throw error
        }
    }

    /// Files without tags are often called "Artist - Title".
    static func named(_ file: String) -> (artist: String, title: String)? {
        guard let dash = file.range(of: " - ") else { return nil }
        let artist = file[..<dash.lowerBound].trimmingCharacters(in: .whitespaces), title = file[dash.upperBound...].trimmingCharacters(in: .whitespaces)
        // "01 - Title" has a number in front, not a name.
        return artist.isEmpty || title.isEmpty || Int(artist) != nil ? nil : (artist, title)
    }

    private static func readTags(_ asset: AVURLAsset, into track: inout Track) async throws {
        for item in try await asset.load(.metadata) {
            let text = try? await item.load(.stringValue)
            switch item.commonKey {
            case .commonKeyTitle?: if let text, !text.isEmpty { track.title = text }
            case .commonKeyArtist?: if let text, !text.isEmpty { track.artist = text }
            case .commonKeyAlbumName?: if let text { track.album = text }
            case .commonKeyType?: if let text { track.genre = text }
            case .commonKeyArtwork?:
                if let data = try? await item.load(.dataValue) {
                    // One image per album, named after its contents.
                    let name = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
                    try FileManager.default.createDirectory(at: Artwork.folder, withIntermediateDirectories: true)
                    try data.write(to: Artwork.folder.appending(path: name))
                    track.artwork = name
                }
            default:
                switch item.identifier {
                case .id3MetadataTrackNumber?:
                    if let text { track.number = Int(text.prefix { $0.isNumber }) ?? 0 }
                case .iTunesMetadataTrackNumber?:
                    // Four big-endian 16-bit numbers; the second is the track.
                    if let data = try? await item.load(.dataValue), data.count >= 4 {
                        track.number = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
                    }
                case .id3MetadataContentType?, .iTunesMetadataUserGenre?:
                    if let text { track.genre = text }
                default: break
                }
            }
        }
    }

    /// Bytes used by the imported songs and their covers.
    static func size() -> Int64 {
        [folder, Artwork.folder].reduce(0) { total, folder in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return total + files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
    }
}
