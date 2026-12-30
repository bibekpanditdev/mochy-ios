import AVFoundation

/// Source A: the user's own files, copied into the app at import.
@MainActor
final class LocalFileSource: NSObject, MusicSource, AVAudioPlayerDelegate {
    let playsInBackground = true
    var onEvent: ((SourceEvent) -> Void)?
    private var player: AVAudioPlayer?
    private var rate: Float = 1

    var time: TimeInterval { player?.currentTime ?? 0 }

    func load(_ track: Track) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let player = try AVAudioPlayer(contentsOf: ImportedMusic.folder.appending(path: track.location))
            player.delegate = self
            player.enableRate = true
            player.rate = rate
            self.player = player
            onEvent?(.duration(player.duration))
            play()
        } catch {
            player = nil
            onEvent?(.failed("“\(track.title)” could not be played. \(error.localizedDescription)"))
        }
    }

    func play() {
        guard let player else { return }
        // A call or another app may have taken the session since the last play.
        try? AVAudioSession.sharedInstance().setActive(true)
        onEvent?(.playing(player.play()))
    }

    func pause() {
        player?.pause()
        onEvent?(.playing(false))
    }

    func stop() {
        player?.stop()
        player = nil
    }

    func seek(to seconds: TimeInterval) { player?.currentTime = seconds }

    func setRate(_ rate: Float) {
        self.rate = rate
        player?.rate = rate
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            // A song replaced in the meantime must not skip the new one.
            guard let current = self.player, ObjectIdentifier(current) == finished else { return }
            self.onEvent?(.ended)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let message = error?.localizedDescription ?? "The file is damaged."
        Task { @MainActor in self.onEvent?(.failed(message)) }
    }
}
