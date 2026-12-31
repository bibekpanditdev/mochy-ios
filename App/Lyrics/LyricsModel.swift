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
        guard let track else { state = .none; return }
        if let saved = library.lyrics(for: track.id) { return show(saved) }
        guard track.source != .demo, Pref.lrclib.on, !Pref.offline.on else {
            state = .none
            return
        }
        state = .loading
        task = Task { [weak self] in
            do {
                let text = try await LRCLIB.lyrics(for: track)
                guard !Task.isCancelled, let self else { return }
                self.library.setLyrics(text ?? "", for: track.id)
                self.show(text ?? "")
            } catch {
                if !Task.isCancelled { self?.state = .failed }
            }
        }
    }

    /// What is being sung right now.
    var line: String { if case .synced(let lines) = state, let current { lines[current].text } else { "" } }

    func retry() { load(track) }

    private func show(_ text: String) {
        let early = track.map { library.lyricsOffset(for: $0.id) } ?? 0
        let japanese = Romanised.isJapanese(text), first = Pref.romanizeMain.on
        let lines = LRC.parse(text).map { line in
            let latin = Pref.romanize.on ? Romanised.line(line.text, japanese: japanese) : nil
            return LyricLine(id: line.id, time: line.time - early, text: first ? latin ?? line.text : line.text, under: latin.map { first ? line.text : $0 })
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
