import SwiftUI

/// Where things stand in the Timeline and Lyrics styles. Source: AlternatePlayerStyles.kt.
struct SplitLayout {
    let screen: Screen
    let style: PlayerStyle

    private var width: CGFloat { screen.size.width }
    var circle: CGFloat { min(max(width * 0.078, 28), 40) }
    var clock: CGFloat { min(max(width * 0.185, 56), 96) }
    var clockHeight: CGFloat { clock * 0.96 }
    var bottom: CGFloat { max(36, screen.bottom + 10) }
    var wordsHeight: CGFloat { screen.size.height * 0.3 }
    /// Timeline's small cover.
    var icon: CGRect {
        let side = min(max(width * 0.15, 50), 72)
        return CGRect(x: 22, y: screen.top + 20, width: side, height: side)
    }

    /// The line between what was played and what is left. It moves down with the song.
    func line(_ played: CGFloat) -> CGFloat {
        let top = (style == .timeline ? icon.maxY + 14 : screen.top + 18 + wordsHeight + 8) + clockHeight
        let end = screen.size.height - bottom - circle - 18 - clockHeight
        return mix(top, max(end, top), played)
    }
}

/// The two quiet colours of the cover, meeting at the line. Numbers: drawSplit in StyleKit.kt.
struct SplitBackground: View {
    let colors: CoverColors
    let layout: SplitLayout
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let y = layout.line(player.played)
        ZStack(alignment: .top) {
            colors.remaining
            LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: layout.screen.size.height * 0.18).offset(y: y)
            colors.played
                .overlay { LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .bottom) }
                .frame(height: y)
            Color.white.opacity(0.1).frame(height: 1.5).offset(y: y - 1)
        }
    }
}

/// Mochy's Timeline and Lyrics styles: the song as time, with the two times riding on the line in huge type.
/// Above it Timeline has the small cover and the names, Lyrics the words being sung.
struct SplitPlayer: View {
    let track: Track
    let layout: SplitLayout
    let visible: Bool
    let swipe: CGFloat
    let show: (PlayerPage) -> Void
    @Environment(PlayerModel.self) private var player

    private static let ink = Color(hex: 0xF1ECEC)

    var body: some View {
        let screen = layout.screen, w = screen.size.width
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { player.toggle() }
            if layout.style == .timeline {
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).type(min(max(w * 0.04, 14), 18), .bold).foregroundStyle(Self.ink)
                    Text(track.artist).type(min(max(w * 0.034, 12), 16), .medium).foregroundStyle(Self.ink.opacity(0.62))
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: layout.icon.height, alignment: .leading)
                .padding(.leading, layout.icon.maxX + 12).padding(.trailing, 70).padding(.top, layout.icon.minY)
                .offset(x: swipe)
                .allowsHitTesting(false)
            } else {
                PosterWords(track: track, visible: visible, base: min(max(w * 0.118, 34), 58), note: note)
                    .frame(height: layout.wordsHeight)
                    .padding(.leading, 24).padding(.trailing, 64).padding(.top, screen.top + 18)
                    .offset(x: swipe)
                    .allowsHitTesting(false)
            }
            times
            HStack(spacing: 8) {
                skip("Previous song", back: true)
                Button { Haptic.tap(); player.toggle() } label: {
                    PlayPauseGlyph(playing: player.isPlaying, height: layout.circle * 0.48).chip(layout.circle)
                }
                .buttonStyle(PressBounce(scale: 0.86))
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .accessibilityIdentifier("play-pause")
                skip("Next song", back: false)
                    .opacity(player.queue.upcoming.isEmpty && player.queue.repeatMode == .off ? 0.4 : 1)
            }
            .overlay(alignment: .top) { BoostBadge().offset(y: -32) }
            .padding(.bottom, layout.bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            PlayerMenu(track: track, visible: visible, size: layout.circle,
                       inset: layout.style == .timeline ? layout.icon.midY - layout.circle / 2 : screen.top + 20, show: show)
        }
        .frame(width: w, height: screen.size.height)
    }

    private var note: String? {
        if case .loading = player.lyrics.state { nil } else { "No synced lyrics" }
    }

    private var times: some View {
        let y = layout.line(player.played)
        return ZStack(alignment: .topLeading) {
            clock(player.time).offset(y: y - layout.clockHeight - 2)
            clock(player.duration).opacity(0.78).offset(y: y + 4)
        }
        .padding(.leading, 24)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(player.time.clock) of \(player.duration.clock)")
        .accessibilityAdjustableAction { direction in
            player.seek(to: player.time + (direction == .increment ? 10 : -10))
        }
        .accessibilityIdentifier("seek-bar")
    }

    private func clock(_ time: TimeInterval) -> some View {
        Text(time.clock).type(layout.clock, .bold, em: -0.035).monospacedDigit().foregroundStyle(Self.ink)
            .fixedSize().frame(height: layout.clockHeight)
    }

    private func skip(_ label: String, back: Bool) -> some View {
        SkipButton(label: label, back: back, size: layout.circle)
    }
}

/// A round skip button. Holding it changes the speed, as in the other styles.
private struct SkipButton: View {
    let label: String
    let back: Bool
    let size: CGFloat
    @Environment(PlayerModel.self) private var player
    @State private var taps = 0

    var body: some View {
        HoldButton(label: label, hint: back ? "Hold to play at half speed" : "Hold to play at double speed", size: CGSize(width: size, height: size),
                   tap: { taps += 1; back ? player.previous() : player.next() }, hold: { player.setBoost($0 ? (back ? 0.5 : 2) : nil) }) {
            // The two triangles are 157 units wide.
            SkipGlyph(unit: size * 0.46 / 157.32, trigger: taps).scaleEffect(x: back ? -1 : 1).chip(size)
        }
    }
}

private extension View {
    func chip(_ size: CGFloat) -> some View {
        frame(width: size, height: size).background(.white.opacity(0.22), in: Circle()).contentShape(Circle())
    }
}
