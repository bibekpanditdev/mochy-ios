import Foundation

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: TimeInterval
    /// Empty for a break in the singing.
    let text: String
    /// The same line in the other script, set small below it.
    var under: String?
}

enum LRC {
    /// Reads synced lyrics: one or more [mm:ss.xx] stamps, then the words. Other lines are skipped.
    static func parse(_ text: String) -> [LyricLine] {
        let stamp = /\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/
        var found: [(TimeInterval, String)] = []
        for line in text.split(whereSeparator: \.isNewline) {
            var rest = line[...]
            var times: [TimeInterval] = []
            while let match = rest.prefixMatch(of: stamp) {
                let seconds = Double(match.2.replacingOccurrences(of: ":", with: ".")) ?? 0
                times.append((Double(match.1) ?? 0) * 60 + seconds)
                rest = rest[match.range.upperBound...]
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            found += times.map { ($0, words) }
        }
        return found.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0, time: $1.0, text: $1.1) }
    }

    /// The line being sung, or nil before the first one.
    static func index(at time: TimeInterval, in lines: [LyricLine]) -> Int? {
        lines.lastIndex { $0.time <= time + 0.15 }
    }
}

enum SongTitle {
    /// Turns "Artist - Song (Official Video)" from a video's name into an artist and a title.
    static func clean(_ title: String, channel: String) -> (artist: String, title: String) {
        let noise = /(?i)\s*[\(\[][^\)\]]*\b(official|video|audio|lyrics?|visuali[sz]er|mv|hd|4k|remaster(ed)?)\b[^\)\]]*[\)\]]/
        let name = title.replacing(noise, with: "").trimmingCharacters(in: .whitespaces)
        for dash in [" - ", " – ", " — "] {
            if let range = name.range(of: dash) {
                return (String(name[..<range.lowerBound]), String(name[range.upperBound...]))
            }
        }
        let artist = channel.replacing(#/ - Topic$|VEVO$/#, with: "")
        return (artist, name.isEmpty ? title : name)
    }
}
