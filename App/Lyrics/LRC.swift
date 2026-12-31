import Foundation

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: TimeInterval
    /// Empty for a break in the singing.
    let text: String
    /// The same line in the other script, set small below it.
    var under: String?
    /// The time of every word, where the lyrics have them.
    var words: [TimedWord] = []

    /// The line cut between words into parts for the small island, each with the moment it is sung. Chinese and Japanese characters are twice as wide.
    func pieces(until end: TimeInterval, room: Int = 12) -> [(time: TimeInterval, text: String)] {
        func width(_ text: Substring) -> Int { text.reduce(0) { $0 + ($1.unicodeScalars.first!.value >= 0x2E80 ? 2 : 1) } }
        // Languages without spaces are cut where the system sees a word end.
        let parts = text.split(separator: " ").flatMap { part -> [Substring] in
            guard width(part) > room else { return [part] }
            var words: [Substring] = []
            part.enumerateSubstrings(in: part.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, whole, _ in words.append(part[whole]) }
            return words.isEmpty ? [part] : words
        }
        guard let first = parts.first else { return [] }
        var pieces: [(time: TimeInterval, text: String)] = [], from = first.startIndex, begins = time
        for part in parts.dropFirst() where width(text[from..<part.endIndex]) > room {
            pieces.append((begins, String(text[from..<part.startIndex])))
            from = part.startIndex
            begins = max(starts(text.distance(from: text.startIndex, to: from), end), begins)
        }
        pieces.append((begins, String(text[from...])))
        return pieces
    }

    /// When the singing reaches this character: by the word's own time, or by how far into the line it is.
    private func starts(_ place: Int, _ end: TimeInterval) -> TimeInterval {
        var reached = 0
        for word in words {
            reached += word.text.count + 1
            if reached > place { return word.start }
        }
        return time + (end - time) * Double(place) / Double(max(text.count, 1))
    }
}

enum LRC {
    /// Reads synced lyrics: one or more [mm:ss.xx] stamps, then the words, each with a <mm:ss.xx> of its own or none. Other lines are skipped.
    static func parse(_ text: String) -> [LyricLine] {
        let stamp = /\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/
        var found: [(time: TimeInterval, text: String, words: [TimedWord])] = []
        for line in text.split(whereSeparator: \.isNewline) {
            var rest = line[...]
            var times: [TimeInterval] = []
            while let match = rest.prefixMatch(of: stamp) {
                let seconds = Double(match.2.replacingOccurrences(of: ":", with: ".")) ?? 0
                times.append((Double(match.1) ?? 0) * 60 + seconds)
                rest = rest[match.range.upperBound...]
            }
            guard let first = times.first else { continue }
            let timed = words(rest, from: first)
            let text = timed.isEmpty ? rest.trimmingCharacters(in: .whitespaces) : timed.map(\.text).joined(separator: " ")
            // A line that comes again has its words' times for the first round only.
            found += times.map { (time: $0, text: text, words: $0 == first ? timed : []) }
        }
        found.sort { $0.time < $1.time }
        // With timed words it is known when the singing stops, so long breaks get their empty line.
        var lines: [LyricLine] = []
        for (i, line) in found.enumerated() {
            lines.append(LyricLine(id: lines.count, time: line.time, text: line.text, words: line.words))
            if let end = line.words.last?.end, i + 1 < found.count, !found[i + 1].text.isEmpty, found[i + 1].time - end >= LyricScript.longBreak {
                lines.append(LyricLine(id: lines.count, time: end, text: ""))
            }
        }
        return lines
    }

    /// Reads "<00:01.20>Two <00:01.80>words<00:02.40>". Syllables without a space between them make one word, and a time with nothing behind it ends the word before.
    private static func words(_ text: Substring, from start: TimeInterval) -> [TimedWord] {
        let marks = text.matches(of: /<(\d{1,3}):(\d{1,2}(?:\.\d{1,3})?)>/)
        guard let first = marks.first else { return [] }
        let times = marks.map { (Double($0.1) ?? 0) * 60 + (Double($0.2) ?? 0) }
        var words: [TimedWord] = []
        let lead = text[..<first.range.lowerBound].trimmingCharacters(in: .whitespaces)
        if !lead.isEmpty { words.append(TimedWord(text: lead, start: start, end: max(times[0], start))) }
        var goesOn = false
        for (i, mark) in marks.enumerated() {
            let last = i + 1 == marks.count
            let from = times[i], to = last ? from + 0.4 : max(times[i + 1], from)
            let piece = text[mark.range.upperBound..<(last ? text.endIndex : marks[i + 1].range.lowerBound)]
            let parts = piece.split(separator: " ")
            if parts.isEmpty {
                if !piece.isEmpty { goesOn = false }
                continue
            }
            for (k, part) in parts.enumerated() {
                let begins = from + (to - from) * Double(k) / Double(parts.count), ends = from + (to - from) * Double(k + 1) / Double(parts.count)
                if k == 0, goesOn, !piece.hasPrefix(" "), let word = words.popLast() {
                    words.append(TimedWord(text: word.text + part, start: word.start, end: ends))
                } else {
                    words.append(TimedWord(text: String(part), start: begins, end: ends))
                }
            }
            goesOn = !piece.hasSuffix(" ")
        }
        return words
    }

    /// Stored lyrics as they are read, for searching in them.
    static func text(_ stored: String) -> String {
        LyricsCredit.split(stored).words.replacingOccurrences(of: #"[<\[]\d+:[\d.:]+[>\]]"#, with: "", options: .regularExpression)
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
