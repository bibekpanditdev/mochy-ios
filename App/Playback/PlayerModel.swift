import AVFoundation
import Observation

/// What is playing and what comes next. Owns the queue and hands tracks to a `MusicSource`.
@MainActor @Observable
final class PlayerModel {
    private(set) var queue = PlayQueue()
    private(set) var isPlaying = false
    private(set) var time: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var rate: Float = 1
    /// The speed while a finger holds a skip button.
    private(set) var boost: Float?
    private(set) var sleepAt: Date?
    var problem: String?
    let lyrics: LyricsModel

    /// The full player is open.
    var expanded = false {
        didSet { if !expanded { pauseIfHidden() } }
    }
    /// The app is on screen.
    var active = true {
        didSet {
            if !active { pauseIfHidden() }
            tick()
            updateTicker()
        }
    }

    @ObservationIgnored let youTube = YouTubeSource()
    @ObservationIgnored let stream = StreamSource()
    @ObservationIgnored private let sources: [SourceKind: MusicSource]
    @ObservationIgnored private var source: MusicSource?
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let nowPlaying = NowPlaying()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var sleep: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// A phone call paused the music, so it may start again afterwards.
    @ObservationIgnored private var interrupted = false

    var current: Track? { queue.current?.track }
    var isYouTube: Bool { current?.source == .youtube }
    /// The exact position, for things drawn every frame. `time` moves ten times a second.
    var now: TimeInterval { isPlaying ? source?.time ?? time : time }

    /// How much of the song has played, 0 to 1.
    var played: CGFloat { duration > 0 ? CGFloat(min(max(time / duration, 0), 1)) : 0 }

    init(library: Library) {
        self.library = library
        lyrics = LyricsModel(library: library)
        sources = [.file: LocalFileSource(), .youtube: youTube, .audius: stream, .demo: DemoSource()]
        for source in sources.values {
            source.onEvent = { [weak self, weak source] event in
                guard let self, let source, self.source === source else { return }
                self.handle(event)
            }
        }
        nowPlaying.connect(play: { [weak self] in self?.resume() }, pause: { [weak self] in self?.pause() },
                           next: { [weak self] in self?.next() }, previous: { [weak self] in self?.previous() },
                           seek: { [weak self] in self?.seek(to: $0) })
        watchAudioSession()
    }

    // MARK: Commands

    func play(_ tracks: [Track], at index: Int = 0, title: String) {
        guard !tracks.isEmpty else { return }
        queue.start(tracks, at: index, title: title)
        start()
    }

    func shufflePlay(_ tracks: [Track], title: String) {
        guard !tracks.isEmpty else { return }
        if !queue.shuffled { queue.toggleShuffle() }
        play(tracks, at: Int.random(in: tracks.indices), title: title)
    }

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        guard let source else { return start() }
        if !source.playsInBackground {
            guard active else { return }
            expanded = true
        }
        // At the end of the list, Play starts the last song again.
        if duration > 0, time >= duration - 0.3 { seek(to: 0) }
        source.play()
    }

    func pause() { source?.pause() }

    func next() {
        guard queue.advance(ended: false) else { return }
        start()
    }

    /// Goes back to the start of the song first, then to the song before it.
    func previous() {
        if time > 3 || !queue.back() { seek(to: 0) } else { start() }
    }

    func jump(to item: QueueItem) {
        queue.jump(to: item.id)
        start()
    }

    func seek(to seconds: TimeInterval) {
        let target = min(max(seconds, 0), max(duration, 0))
        source?.seek(to: target)
        time = target
        lyrics.follow(target)
        nowPlaying.update(self)
    }

    func setRate(_ rate: Float) {
        self.rate = rate
        source?.setRate(rate)
        nowPlaying.update(self)
    }

    /// Plays slower or faster for a moment. Nil goes back to the speed from the menu.
    func setBoost(_ boost: Float?) {
        self.boost = boost
        source?.setRate(boost ?? rate)
    }

    func cycleRepeat() { queue.repeatMode = queue.repeatMode.next }
    func toggleShuffle() { queue.toggleShuffle() }
    func editQueue(_ change: (inout PlayQueue) -> Void) { change(&queue) }

    func playNext(_ track: Track) {
        if current == nil { play([track], title: track.title) } else { queue.playNext(track) }
    }

    func enqueue(_ track: Track) {
        if current == nil { play([track], title: track.title) } else { queue.enqueue(track) }
    }

    /// A song about to be deleted from the library.
    func forget(_ track: Track) {
        queue.removeAll(trackID: track.id)
        guard current?.id == track.id else { return }
        source?.stop()
        source = nil
        isPlaying = false
        if queue.advance(ended: false), current?.id != track.id {
            queue.removeAll(trackID: track.id)
        } else {
            queue = PlayQueue()
            expanded = false
        }
        time = 0
        duration = current?.duration ?? 0
        lyrics.load(current)
        updateTicker()
        nowPlaying.update(self)
    }

    /// Pauses after a number of minutes; nil turns the timer off.
    func sleep(after minutes: Int?) {
        sleep?.cancel()
        sleepAt = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        guard let minutes else { return }
        sleep = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled, let self else { return }
            self.sleepAt = nil
            self.pause()
        }
    }

    // MARK: Playing

    private func start() {
        guard let track = current else { return }
        let next = sources[track.source]
        if source !== next { source?.stop() }
        source = next
        time = 0
        duration = track.duration
        lyrics.load(track)
        guard let next else { return }
        if !next.playsInBackground {
            // Reached while the app is in the background: wait here until the user comes back.
            guard active else {
                source?.stop()
                source = nil
                isPlaying = false
                updateTicker()
                nowPlaying.update(self)
                return
            }
            expanded = true
        }
        next.setRate(rate)
        next.load(track)
        library.recordPlay(track)
        nowPlaying.update(self)
    }

    private func pauseIfHidden() {
        if let source, !source.playsInBackground { source.pause() }
    }

    private func handle(_ event: SourceEvent) {
        switch event {
        case .playing(let playing):
            // A slow embed may start after its view was closed.
            if playing, let source, !source.playsInBackground, !(expanded && active) { return source.pause() }
            isPlaying = playing
        case .duration(let seconds):
            duration = seconds
            if let current { library.setDuration(seconds, for: current) }
        case .ended:
            isPlaying = false
            if queue.advance(ended: true) { start() }
        case .failed(let message):
            isPlaying = false
            problem = message
        }
        updateTicker()
        nowPlaying.update(self)
    }

    private func tick() {
        guard let source else { return }
        time = source.time
        lyrics.follow(time)
    }

    /// Moves the seek bar and the lyrics, only while someone can see them.
    private func updateTicker() {
        ticker?.cancel()
        guard isPlaying, active else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func watchAudioSession() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                MainActor.assumeIsolated {
                    guard let self, self.source?.playsInBackground == true else { return }
                    if type == .began { self.interrupted = self.isPlaying; self.pause() }
                    if type == .ended, self.interrupted, options.contains(.shouldResume) { self.resume() }
                }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                // Headphones pulled out: stop before the speaker takes over.
                guard reason == .oldDeviceUnavailable else { return }
                MainActor.assumeIsolated { self?.pause() }
            },
        ]
    }
}
