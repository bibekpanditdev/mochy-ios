import Foundation

struct TimedWord: Hashable {
    let text: String
    let start: TimeInterval
    let end: TimeInterval

    /// How far the singing is through the word, 0 to 1.
    func sung(_ time: TimeInterval) -> Double { min(max((time - start) / max(end - start, 0.001), 0), 1) }
}

/// When each line of the Poster player comes and goes.
/// Lyrics timed by whole lines share out a line's time over its words by length, as Mochy does.
struct LyricScript {
    struct Line: Identifiable {
        /// The same id as the `LyricLine` it was made from.
        let id: Int
        let words: [TimedWord]
        let enter: TimeInterval
        /// Nil for the last line, which stays.
        let exit: TimeInterval?
        /// Still being sung when the next line comes in, so the two are stacked.
        let overlaps: Bool

        /// Gone once its last word has flown off.
        var gone: TimeInterval { (exit ?? .infinity) + 1.06 }
    }

    let lines: [Line]
    /// A line starts coming in this long before it is sung.
    static let lead = 0.42
    /// A break this long gets the three dots.
    static let longBreak = 4.0

    init(_ lyrics: [LyricLine] = []) {
        let sung = lyrics.filter { !$0.text.isEmpty }
        let words = sung.map { line in
            Self.words(line, next: lyrics.indices.contains(line.id + 1) ? lyrics[line.id + 1].time : nil)
        }
        let enters = sung.indices.map { i in
            i == 0 ? max(sung[0].time - Self.lead, 0) : max(sung[i].time - Self.lead, sung[i - 1].time)
        }
        lines = sung.indices.map { i in
            guard i + 1 < sung.count else {
                return Line(id: sung[i].id, words: words[i], enter: enters[i], exit: nil, overlaps: false)
            }
            let end = words[i].last?.end ?? sung[i].time
            let next = enters[i + 1]
            let overlaps = end - 0.1 > next
            let exit: TimeInterval
            if sung[i + 1].time - end >= Self.longBreak {
                exit = min(end + 0.45, next)
            } else if overlaps {
                exit = end + 0.15
            } else {
                exit = min(max(end - 0.1, next), max(next, sung[i + 1].time))
            }
            return Line(id: sung[i].id, words: words[i], enter: enters[i], exit: exit, overlaps: overlaps)
        }
    }

    func words(of id: Int) -> [TimedWord] { lines.first { $0.id == id }?.words ?? [] }

    /// The lines on screen: the one being sung, and those still flying off.
    func visible(at time: TimeInterval) -> [Line] { lines.filter { $0.enter <= time && time < $0.gone } }

    private static func words(_ line: LyricLine, next: TimeInterval?) -> [TimedWord] {
        if !line.words.isEmpty { return line.words }
        let words = line.text.split(separator: " ").map(String.init)
        let end = max(next ?? line.time + 4, line.time + 0.6)
        // The rest of the line's time is for breathing.
        let singing = min((end - line.time) * 0.86, Double(words.count) * 0.9)
        let weights = words.map { Double($0.count) + 1.5 }
        let total = weights.reduce(0, +)
        var cursor = line.time
        return zip(words, weights).map { word, weight in
            let start = cursor
            cursor += singing * weight / total
            return TimedWord(text: word, start: start, end: cursor)
        }
    }
}
