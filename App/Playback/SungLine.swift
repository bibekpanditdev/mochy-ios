import ActivityKit
import Foundation

/// What the Dynamic Island and the lock screen show while a song plays. The app fills it in and the extension in Island/ draws it.
struct SungLine: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        /// When the song began, by the phone's clock.
        var start: Date
        /// Every line from here to the song's end, packed. The system takes no more than 4 KB for everything here.
        var words: Data
        /// A tiny picture.
        var cover: Data?
        /// Lock screen Live Activity look ("Flagship" or "Turntable").
        var style: String = "Flagship"
    }

    /// A piece of a line, short enough for the small island.
    struct Part: Hashable {
        /// Seconds after `start`.
        var at: TimeInterval
        /// Empty for a break in the singing. The title stands there then.
        var text: String
        /// The first piece of its line.
        var opens: Bool
    }

    /// As many parts as fit in `limit` bytes, and whether that is all of them. The last line that fits is cleared when it has been sung.
    ///
    /// iOS leaves the island empty when its drawing takes longer than 10 seconds or weighs more than 2 MB. Every part and every line has a timer of its own,
    /// and on GitHub's slow Macs one takes up to 75 ms and 13 KB. shortcut: at most 100 of them, raise it when real iPhones turn out to have room.
    static func pack(_ parts: [Part], limit: Int) -> (words: Data, whole: Bool) {
        for share in stride(from: 1.0, through: 0, by: -0.05) {
            let count = Int(Double(parts.count) * share)
            var some = Array(parts.prefix(count))
            if count < parts.count { some.append(Part(at: parts[count].at, text: "", opens: true)) }
            guard some.count + some.filter(\.opens).count <= 100 else { continue }
            let rows = some.map { part in
                "\(part.opens ? "=" : "+")\(Int((part.at * 10).rounded())) " + part.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            }
            guard let data = try? (Data(rows.joined(separator: "\n").utf8) as NSData).compressed(using: .zlib) as Data else { break }
            if data.count <= limit { return (data, count == parts.count) }
        }
        return (Data(), true)
    }

    static func unpack(_ words: Data) -> [Part] {
        guard !words.isEmpty, let data = try? (words as NSData).decompressed(using: .zlib) as Data else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { row in
            guard let space = row.firstIndex(of: UInt8(ascii: " ")), let tenths = Double(String(decoding: row[(row.startIndex + 1)..<space], as: UTF8.self)) else { return nil }
            return Part(at: tenths / 10, text: String(decoding: row[(space + 1)...], as: UTF8.self), opens: row.first == UInt8(ascii: "="))
        }
    }

    /// The parts put back together into whole lines.
    static func lines(_ parts: [Part]) -> [Part] {
        parts.reduce(into: []) { lines, part in
            if part.opens || lines.isEmpty { lines.append(part) } else { lines[lines.count - 1].text += part.text }
        }
    }
}
