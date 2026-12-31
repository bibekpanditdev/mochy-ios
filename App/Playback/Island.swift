import ActivityKit
import UIKit

/// Mochy's "Lyrics on the island": the line being sung on the Dynamic Island, and on the lock screen of every iPhone. Source: playback/IslandLyrics.kt.
///
/// iOS takes no updates from an app that only plays music behind others ("Process is only playing background media so is forbidden to update activity").
/// So the whole song goes over while the app is open, and the extension's timers bring up each line. The simulator doesn't have this rule.
@MainActor
final class Island {
    /// What the lines on the island belong to.
    private struct Song: Equatable {
        var id: String
        var lyrics: LyricsModel.State
        var playing: Bool
        var rate: Float
        var style: String
    }

    private var activity: Activity<SungLine>?
    private var shown: Song?
    private var start = Date.distantPast
    private var sent = Date.distantPast
    /// There is more to send: the cover came later, or the song has more words than fit at once.
    private var more = false
    private var cover: (song: String, image: UIImage?)?

    init() {
        // Left behind when the app was closed while it played.
        let old = Activity<SungLine>.activities
        Task { for activity in old { await activity.end(nil, dismissalPolicy: .immediate) } }
    }

    static var allowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func update(_ player: PlayerModel) {
        guard Pref.islandLyrics.on, let track = player.current, track.source != .youtube else { return end() }
        // Lyrics that float in a window are more than music, so iOS takes updates then.
        let floats = FloatingLyrics.shared.isActive, heard = player.active || floats
        let sings = player.isPlaying && player.lyrics.isSynced
        // An app can only start one while it is on the screen, so behind other apps it stays through a pause.
        if !sings, player.active || !floats { return end() }
        guard player.active || activity != nil else { return }
        // Swiped away by the user.
        if let state = activity?.activityState, state == .dismissed || state == .ended { activity = nil; shown = nil }
        if cover?.song != track.id { find(track, for: player) }

        let rate = max(Double(player.rate), 0.1)
        let song = Song(id: track.id, lyrics: player.lyrics.state, playing: sings, rate: player.rate, style: Pref.lockScreenStyle.text == "Turntable" ? "Turntable" : "Flagship")
        let began = Date(timeIntervalSinceNow: -player.now / rate)
        let off = sings ? abs(began.timeIntervalSince(start)) : 0
        if song == shown, off < (player.active ? 0.4 : 1.5) {
            guard more, heard, sent.timeIntervalSinceNow < -20 else { return }
        } else if !heard {
            // Another song, a jump or a wait: no lines are better than the wrong ones. iOS's own music display goes on with the right ones.
            return end()
        }

        func pack(_ room: Int) -> (words: Data, whole: Bool) {
            SungLine.pack(sings ? player.lyrics.coming(room: room).map { SungLine.Part(at: $0.at / rate, text: $0.text, opens: $0.opens) } : [], limit: 1500)
        }
        // One row of large letters, or two of small ones when the song has too many words for that.
        var (words, whole) = pack(14)
        if !whole { (words, whole) = pack(32) }
        let picture = cover?.image.flatMap { Self.tiny($0, room: min(1900, 2500 - words.count)) }
        let new = SungLine.ContentState(title: Self.cut(track.title, 160), artist: Self.cut(track.artist, 120), start: began, words: words, cover: picture, style: song.style)
        // If the app is closed, the lines end with the song.
        let left = player.duration > 0 ? player.duration / rate + 2 : 600
        let content = ActivityContent(state: new, staleDate: sings ? max(began.addingTimeInterval(left), Date()) : nil)
        if let activity { Task { await activity.update(content) } }
        else if player.active {
            do { activity = try Activity.request(attributes: SungLine(), content: content) }
            catch { Log.write("No lyrics on the island: \(error.localizedDescription)") }
        }
        shown = song
        start = began
        sent = Date()
        more = !whole
    }

    private func end() {
        shown = nil
        guard let old = activity else { return }
        activity = nil
        Task { await old.end(nil, dismissalPolicy: .immediate) }
    }

    private func find(_ track: Track, for player: PlayerModel) {
        cover = (track.id, nil)
        Task { [weak self, weak player] in
            guard let image = await Artwork.load(track.cover, large: false), let self, let player, self.cover?.song == track.id else { return }
            self.cover = (track.id, image)
            self.more = true
            self.sent = .distantPast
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
    static func tiny(_ image: UIImage, room: Int = 1900) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for side in [96, 72, 48] as [CGFloat] {
            let fill = side / max(min(image.size.width, image.size.height), 1), size = CGSize(width: image.size.width * fill, height: image.size.height * fill)
            let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }
            for quality in [0.6, 0.4, 0.25] as [CGFloat] {
                if let data = small.jpegData(compressionQuality: quality), data.count <= room { return data }
            }
        }
        return nil
    }
}
