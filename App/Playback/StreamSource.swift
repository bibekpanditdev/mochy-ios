import AVFoundation
import Network

/// Plays the user's own files and full songs from the open catalogue Audius. Both keep playing in the background.
@MainActor
final class StreamSource: MusicSource {
    let playsInBackground = true
    var onEvent: ((SourceEvent) -> Void)?
    private var deck: Deck?
    /// The song that will come next, loading while this one ends.
    private var spare: Deck?
    /// The song fading out under the new one.
    private var leaving: Deck?
    private var fades: Task<Void, Never>?
    private var rate: Float = 1

    /// The sound itself, for the bars around Poster's cover.
    var tap: StreamTap { deck?.tap ?? Self.silence }
    private static let silence = StreamTap()

    var time: TimeInterval { deck?.time ?? 0 }

    func load(_ track: Track) { load(track, fade: 0) }

    /// Starts a song, over the end of the one before when `fade` is more than zero.
    func load(_ track: Track, fade: TimeInterval) {
        fades?.cancel()
        leaving?.end()
        leaving = nil
        if fade > 0, let deck, deck.playing { leaving = deck; deck.onEvent = nil } else { deck?.end() }
        deck = nil
        if spare?.track.id != track.id { spare?.end(); spare = nil }
        guard let next = spare ?? Deck(track) else {
            leaving?.end(); leaving = nil
            onEvent?(.failed("“\(track.title)” has no valid address."))
            return
        }
        spare = nil
        deck = next
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: Pref.mixWithOthers.on ? .mixWithOthers : [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            stop()
            onEvent?(.failed("“\(track.title)” could not be played. \(error.localizedDescription)"))
            return
        }
        next.onEvent = { [weak self, weak next] event in
            guard let self, let next, self.deck === next else { return }
            if case .failed = event { self.stop() }
            self.onEvent?(event)
        }
        next.setRate(rate)
        next.start()
        onEvent?(.playing(true))
        guard leaving != nil else { return }
        next.player.volume = 0
        fades = Task { [weak self] in
            let steps = max(Int(fade * 30), 1)
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self else { return }
                let t = Float(step) / Float(steps)
                next.player.volume = Self.level(t)
                self.leaving?.player.volume = Self.level(1 - t)
            }
            self?.leaving?.end()
            self?.leaving = nil
        }
    }

    /// How loud a song is part of the way through a fade.
    static func level(_ t: Float) -> Float {
        switch Pref.fadeCurve.text {
        case "Linear": t
        case "Quick": min(t * 2, 1)
        // Two songs together stay as loud as one.
        default: sin(t * .pi / 2)
        }
    }

    /// Gets the next song ready so it starts without a gap.
    func prepare(_ track: Track) {
        guard spare?.track.id != track.id, deck?.track.id != track.id else { return }
        spare?.end()
        spare = Deck(track)
    }

    func play() {
        guard let deck else { return }
        // A call or another app may have taken the session since the last play.
        try? AVAudioSession.sharedInstance().setActive(true)
        deck.play()
        onEvent?(.playing(true))
    }

    func pause() {
        dropFade()
        deck?.pause()
        onEvent?(.playing(false))
    }

    func stop() {
        dropFade()
        deck?.end(); deck = nil
        spare?.end(); spare = nil
    }

    private func dropFade() {
        fades?.cancel()
        leaving?.end(); leaving = nil
        deck?.player.volume = 1
    }

    func seek(to seconds: TimeInterval) { deck?.seek(to: seconds) }

    func setRate(_ rate: Float) {
        self.rate = rate
        deck?.setRate(rate)
    }

    /// Takes over changed sound settings while a song plays.
    func soundChanged() {
        for deck in [deck, spare, leaving] { deck?.soundChanged() }
    }
}

/// One song in its own player.
@MainActor
private final class Deck {
    let track: Track
    let player: AVPlayer
    let tap = StreamTap()
    var onEvent: ((SourceEvent) -> Void)?
    private let item: AVPlayerItem
    private var rate: Float = 1
    private var status: NSKeyValueObservation?
    private var endings: [NSObjectProtocol] = []
    private var watch: Any?
    /// Where a seek is heading, shown until the player gets there.
    private var target: TimeInterval?
    private var wanted = false
    private var waiting = 0.0
    private var told: Set<String> = []

    var playing: Bool { player.rate != 0 }
    var time: TimeInterval {
        let seconds = target ?? player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    init?(_ track: Track) {
        guard let url = track.source == .file ? ImportedMusic.folder.appending(path: track.location) : Audius.stream(track.location) else { return nil }
        self.track = track
        item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        item.audioTimePitchAlgorithm = Pref.keepPitch.on ? .timeDomain : .varispeed
        let whole = Connection.shared.saving ? "Off" : Pref.preloadWhole.text
        if whole == "Always" || whole == "Wi-Fi" && !Connection.shared.metered { item.preferredForwardBufferDuration = track.duration }
        let attach = tap
        let song = item
        Task { await attach.attach(to: song) }
        status = item.observe(\.status) { [weak self] item, _ in
            let failed = item.status == .failed, reason = item.error?.localizedDescription ?? "", length = item.duration.seconds
            Task { @MainActor in
                guard let self else { return }
                if failed { self.fail("“\(track.title)” could not be played. \(reason)") }
                else if track.source == .file, length.isFinite, length > 0 { self.onEvent?(.duration(length)) }
            }
        }
        let center = NotificationCenter.default
        endings = [
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent?(.ended) }
            },
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fail("The connection was lost while playing “\(track.title)”.") }
            },
        ]
        // Runs in the background too, unlike the screen's own clock.
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    private func fail(_ message: String) {
        guard told.insert("failed").inserted else { return }
        onEvent?(.failed(message))
    }

    private func check() {
        let length = item.duration.seconds.isFinite && item.duration.seconds > 0 ? item.duration.seconds : track.duration
        guard wanted, length > 0 else { return }
        onEvent?(.moved)
        let left = (length - time) / Double(max(rate, 0.1))
        if left > 0, left < max(Pref.preloadSeconds.number, Pref.fadeSeconds.number + 5), told.insert("soon").inserted { onEvent?(.soon) }
        if Pref.fade.on, length > 30, left > 0, left <= Pref.fadeSeconds.number, told.insert("nearEnd").inserted { onEvent?(.nearEnd) }
        // A silent stretch runs by fast.
        if Pref.skipSilence.on, player.rate != 0 {
            let fast = tap.quiet && left > 3 && time > 0.5
            let next = fast ? 6 : rate
            if player.rate != next { player.rate = next }
        }
    }

    func start() {
        soundChanged()
        play()
        let limit = Pref.skipTimeout.number
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(limit))
            guard let self, self.wanted, self.time == 0, self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            self.fail("“\(self.track.title)” took too long to load.")
        }
    }

    func play() { wanted = true; player.defaultRate = rate; player.play() }
    func pause() { wanted = false; player.pause() }

    func end() {
        onEvent = nil
        wanted = false
        status = nil
        endings.forEach { NotificationCenter.default.removeObserver($0) }
        endings = []
        if let watch { player.removeTimeObserver(watch); self.watch = nil }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: TimeInterval) {
        target = seconds
        told.subtract(["soon", "nearEnd"])
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in
                if let self, self.target == seconds { self.target = nil }
            }
        }
    }

    func setRate(_ rate: Float) {
        self.rate = rate
        player.defaultRate = rate
        if player.rate != 0 { player.rate = rate }
    }

    func soundChanged() {
        tap.set(Sound.stored())
        item.audioTimePitchAlgorithm = Pref.keepPitch.on ? .timeDomain : .varispeed
    }
}

/// Whether the phone is on mobile data, for Data saver and loading ahead.
final class Connection: @unchecked Sendable {
    static let shared = Connection()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var path: NWPath?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock(); self.path = path; self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "connection"))
    }

    var metered: Bool { lock.lock(); defer { lock.unlock() }; return path?.isExpensive ?? false }
    /// Data saver is on and counts right now.
    var saving: Bool { Pref.dataSaver.on && (!Pref.dataSaverMobileOnly.on || metered) }
}
