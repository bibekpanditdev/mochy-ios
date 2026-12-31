import ActivityKit
import UIKit

/// Mochy's "Lyrics on the island": the line being sung on the Dynamic Island, and on the lock screen of every iPhone. Source: playback/IslandLyrics.kt.
@MainActor
final class Island {
    private var activity: Activity<SungLine>?
    private var shown: SungLine.ContentState?
    private var sent = Date.distantPast
    private var cover: (song: String, data: Data?)?

    init() {
        // Left behind when the app was closed while it played.
        let old = Activity<SungLine>.activities
        Task { for activity in old { await activity.end(nil, dismissalPolicy: .immediate) } }
    }

    static var allowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func update(_ player: PlayerModel) {
        guard Pref.islandLyrics.on, let track = player.current, track.source != .youtube else { return end() }
        let sings = player.isPlaying && player.lyrics.isSynced
        // An app can only start one while it is on the screen, so behind other apps a pause doesn't end it.
        if player.active, !sings { return end() }
        guard player.active || activity != nil else { return }
        // Swiped away by the user.
        if let state = activity?.activityState, state == .dismissed || state == .ended { activity = nil; shown = nil }
        if cover?.song != track.id { find(track, for: player) }

        let (line, piece) = player.isPlaying ? player.lyrics.sung(at: player.now) : ("", "")
        let style = Pref.lockScreenStyle.text == "Turntable" ? "Turntable" : "Flagship"
        let new = SungLine.ContentState(title: Self.cut(track.title, 200), artist: Self.cut(track.artist, 150), line: Self.cut(line, 450), piece: Self.cut(piece, 100), cover: cover?.data, style: style)
        guard new != shown else { return }
        // Parts of one line wait their turn, a new line goes out at once.
        if let shown, shown.line == new.line, shown.title == new.title, shown.cover == new.cover, sent.timeIntervalSinceNow > -0.6 { return }
        // If the app is closed, the line leaves the lock screen by itself.
        let content = ActivityContent(state: new, staleDate: Date().addingTimeInterval(90))
        if let activity { Task { await activity.update(content) } }
        else if player.active { activity = try? Activity.request(attributes: SungLine(), content: content) }
        shown = new
        sent = Date()
    }

    private func end() {
        guard let old = activity else { return }
        activity = nil
        shown = nil
        Task { await old.end(nil, dismissalPolicy: .immediate) }
    }

    private func find(_ track: Track, for player: PlayerModel) {
        cover = (track.id, nil)
        Task { [weak self, weak player] in
            guard let image = await Artwork.load(track.cover, large: false), let self, let player, self.cover?.song == track.id else { return }
            self.cover = (track.id, Self.tiny(image))
            self.update(player)
        }
    }

    // MARK: 4 KB

    static func cut(_ text: String, _ bytes: Int) -> String {
        var text = text
        while text.utf8.count > bytes { text.removeLast() }
        return text
    }

    /// The largest version of the cover that leaves room for the words.
    static func tiny(_ image: UIImage) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for side in [96, 72, 48] as [CGFloat] {
            let fill = side / max(min(image.size.width, image.size.height), 1), size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }
            for quality in [0.6, 0.4, 0.25] as [CGFloat] {
                if let data = small.jpegData(compressionQuality: quality), data.count <= 1900 { return data }
            }
        }
        return nil
    }
}
