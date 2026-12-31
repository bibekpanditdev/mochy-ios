import MediaPlayer
import UIKit

/// The lock screen and Control Center. YouTube is left out, because it must not play there.
@MainActor
final class NowPlaying {
    private var artworkID: String?
    private var artwork: MPMediaItemArtwork?

    func connect(play: @escaping () -> Void, pause: @escaping () -> Void, next: @escaping () -> Void,
                 previous: @escaping () -> Void, seek: @escaping (TimeInterval) -> Void) {
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
            command.addTarget { _ in action(); return .success }
        }
        on(center.playCommand, play)
        on(center.pauseCommand, pause)
        on(center.nextTrackCommand, next)
        on(center.previousTrackCommand, previous)
        center.changePlaybackPositionCommand.addTarget { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            seek(event.positionTime)
            return .success
        }
    }

    func update(_ player: PlayerModel) {
        let info = MPNowPlayingInfoCenter.default()
        guard let track = player.current, track.source != .youtube else {
            info.nowPlayingInfo = nil
            return
        }
        let line = Pref.notificationLyrics.on ? player.lyrics.line : ""
        if artworkID != track.id {
            artworkID = track.id
            artwork = nil
            Task { [weak self, weak player] in
                guard let image = await Artwork.load(track.cover, large: true), let self, self.artworkID == track.id else { return }
                self.artwork = Self.artwork(image)
                if let player { self.update(player) }
            }
        }
        var values: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: line.isEmpty ? track.artist : line,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.time,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? Double(player.rate) : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        values[MPMediaItemPropertyArtwork] = artwork
        info.nowPlayingInfo = values
    }

    /// Outside the main actor because the system asks for the image on its own thread.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
