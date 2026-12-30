import AVFoundation

/// Source C: full songs from the open catalogue Audius, streamed. They keep playing in the background.
@MainActor
final class StreamSource: MusicSource {
    let playsInBackground = true
    var onEvent: ((SourceEvent) -> Void)?
    /// The sound itself, for the bars around Poster's cover.
    let tap = StreamTap()
    private let player = AVPlayer()
    private var status: NSKeyValueObservation?
    private var endings: [NSObjectProtocol] = []
    /// Where a seek is heading, shown until the player gets there.
    private var target: TimeInterval?

    var time: TimeInterval {
        let seconds = target ?? player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    func load(_ track: Track) {
        stop()
        guard let url = Audius.stream(track.location) else {
            onEvent?(.failed("“\(track.title)” has no valid address."))
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            onEvent?(.failed("“\(track.title)” could not be played. \(error.localizedDescription)"))
            return
        }
        let item = AVPlayerItem(url: url)
        watch(item, title: track.title)
        player.replaceCurrentItem(with: item)
        play()
        Task { await tap.attach(to: item) }
    }

    private func watch(_ item: AVPlayerItem, title: String) {
        status = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let reason = item.error?.localizedDescription ?? ""
            Task { @MainActor in self?.fail(item, "“\(title)” could not be played. \(reason)") }
        }
        let center = NotificationCenter.default
        endings = [
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent?(.ended) }
            },
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    if let item { self?.fail(item, "The connection was lost while playing “\(title)”.") }
                }
            },
        ]
    }

    private func fail(_ item: AVPlayerItem, _ message: String) {
        // A song replaced in the meantime must not stop the new one.
        guard player.currentItem === item else { return }
        stop()
        onEvent?(.failed(message))
    }

    func play() {
        guard player.currentItem != nil else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.play()
        onEvent?(.playing(true))
    }

    func pause() {
        player.pause()
        onEvent?(.playing(false))
    }

    func stop() {
        status = nil
        endings.forEach { NotificationCenter.default.removeObserver($0) }
        endings = []
        target = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: TimeInterval) {
        target = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in
                if let self, self.target == seconds { self.target = nil }
            }
        }
    }

    func setRate(_ rate: Float) {
        player.defaultRate = rate
        if player.rate != 0 { player.rate = rate }
    }
}
