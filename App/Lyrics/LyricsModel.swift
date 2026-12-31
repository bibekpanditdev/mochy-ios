import Foundation
import Observation

@MainActor @Observable
final class LyricsModel {
    enum State: Equatable {
        case none, loading, synced([LyricLine]), plain(String), failed
    }

    private(set) var state = State.none
    /// The synced lines with a time for every word.
    private(set) var script = LyricScript()
    /// Where the lyrics come from. Nil for those saved before the app wrote it down.
    private(set) var credit: LyricsCredit?
    var isSynced: Bool { if case .synced = state { true } else { false } }
    /// The line being sung.
    private(set) var current: Int?

    /// Told every new line, for the lock screen.
    @ObservationIgnored var changed: ((String) -> Void)?
    @ObservationIgnored private let library: Library
    @ObservationIgnored private var track: Track?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(library: Library) { self.library = library }

    func load(_ track: Track?) {
        task?.cancel()
        self.track = track
        current = nil
        credit = nil
        guard let track else { state = .none; return }
        if let saved = library.lyrics(for: track.id), !LyricsCredit.isStale(saved) { return show(saved) }
        guard track.source != .demo, !LyricsSource.inUse.isEmpty else {
            state = .none
            return
        }
        state = .loading
        task = Task { [weak self] in
            do {
                let (text, sure) = try await LyricsSource.lyrics(for: track)
                guard !Task.isCancelled, let self else { return }
                // A service that was down may have the song next time.
                if text != nil || sure { self.library.setLyrics(text ?? LyricsCredit.miss(), for: track.id) }
                self.show(text ?? "")
            } catch {
                if !Task.isCancelled { self?.state = .failed }
            }
        }
    }

    /// What is being sung right now.
    var line: String { if case .synced(let lines) = state, let current { lines[current].text } else { "" } }

    /// Everything from the line being sung to the end, in parts that fit on the small island.
    func coming() -> [SungLine.Part] {
        guard case .synced(let lines) = state else { return [] }
        return lines[(current ?? 0)...].enumerated().flatMap { step, line -> [SungLine.Part] in
            let next = (current ?? 0) + step + 1
            let pieces = line.pieces(until: next < lines.count ? lines[next].time : line.time + 5, room: 14)
            guard !pieces.isEmpty else { return [SungLine.Part(at: line.time, text: "", opens: true)] }
            return pieces.enumerated().map { SungLine.Part(at: $1.time, text: $1.text, opens: $0 == 0) }
        }
    }

    func retry() { load(track) }

    /// Takes the lyrics picked by hand.
    func use(_ text: String, for track: Track) {
        library.add([track])
        library.setLyrics(text, for: track.id)
        if self.track?.id == track.id { load(track) }
    }

    private func show(_ stored: String) {
        let (from, text) = LyricsCredit.split(stored)
        credit = from
        let early = track.map { library.lyricsOffset(for: $0.id) } ?? 0
        let japanese = Romanised.isJapanese(text), first = Pref.romanizeMain.on
        let lines = LRC.parse(text).map { line in
            let latin = Pref.romanize.on ? Romanised.line(line.text, japanese: japanese) : nil
            // The times belong to the words as written, not to their reading.
            let words = first && latin != nil ? [] : line.words.map { TimedWord(text: $0.text, start: $0.start - early, end: $0.end - early) }
            return LyricLine(id: line.id, time: line.time - early, text: first ? latin ?? line.text : line.text, under: latin.map { first ? line.text : $0 }, words: words)
        }
        script = LyricScript(lines)
        state = !lines.isEmpty ? .synced(lines) : text.isEmpty ? .none : .plain(text)
    }

    func follow(_ time: TimeInterval) {
        guard case .synced(let lines) = state else { return }
        let index = LRC.index(at: time, in: lines)
        if index != current { current = index; changed?(index.map { lines[$0].text } ?? "") }
    }
}
