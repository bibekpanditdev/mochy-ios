import AVFoundation

enum SourceEvent {
    case playing(Bool)
    case duration(TimeInterval)
    case ended
    /// Time to get the next song ready.
    case soon
    /// Time to fade into the next song.
    case nearEnd
    /// The song moved on while nobody watches.
    case moved
    case failed(String)
    /// YouTube keeps this song to its own player.
    case refused(String)
}

/// Something that can play a track. The player and the screens know only this, so sources can be swapped.
@MainActor
protocol MusicSource: AnyObject {
    /// False means: play only while the source's own view is on screen.
    var playsInBackground: Bool { get }
    var time: TimeInterval { get }
    var onEvent: ((SourceEvent) -> Void)? { get set }

    /// Loads a track and starts it.
    func load(_ track: Track)
    func play()
    func pause()
    /// Stops for good, because another source takes over.
    func stop()
    func seek(to seconds: TimeInterval)
    func setRate(_ rate: Float)
}

/// Stands in for real playback in `-demo` runs: it counts time and makes no sound.
@MainActor
final class DemoSource: MusicSource {
    let playsInBackground = true
    var onEvent: ((SourceEvent) -> Void)?
    private var base: TimeInterval = 0
    private var started: Date?
    private var rate: Double = 1
    private var length: TimeInterval = 0
    private var end: Task<Void, Never>?
    /// `-demoSound YES` plays silence, so a test can watch the app work behind others.
    private let engine: AVAudioEngine? = UserDefaults.standard.bool(forKey: "demoSound") ? AVAudioEngine() : nil

    var time: TimeInterval { min(base + (started.map { -$0.timeIntervalSinceNow * rate } ?? 0), length) }

    func load(_ track: Track) {
        base = 0
        started = nil
        length = track.duration
        play()
    }

    func play() {
        guard started == nil else { return }
        started = Date()
        scheduleEnd()
        onEvent?(.playing(true))
        if let engine, !engine.isRunning { playSilence(engine) }
    }

    private func playSilence(_ engine: AVAudioEngine) {
        let node = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2), let second = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100) else { return }
        second.frameLength = 44100
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard (try? engine.start()) != nil else { return }
        node.scheduleBuffer(second, at: nil, options: .loops)
        node.play()
        Task { [weak self] in
            while let self {
                self.onEvent?(.moved)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func pause() {
        base = time
        started = nil
        end?.cancel()
        onEvent?(.playing(false))
    }

    func stop() { base = 0; started = nil; end?.cancel() }

    func seek(to seconds: TimeInterval) {
        base = seconds
        if started != nil { started = Date(); scheduleEnd() }
    }

    func setRate(_ rate: Float) {
        base = time
        self.rate = Double(rate)
        if started != nil { started = Date(); scheduleEnd() }
    }

    private func scheduleEnd() {
        end?.cancel()
        let wait = max((length - time) / rate, 0)
        end = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.onEvent?(.ended)
        }
    }
}
