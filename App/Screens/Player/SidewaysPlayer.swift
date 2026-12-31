import SwiftUI

/// Mochy's Full video: the picture across the whole screen, lying on its side, with the lyrics in a pane.
/// A YouTube song shows its own player there, which PlayerSheet draws, and nothing lies on top of it. Source: ui/player/video/*.
struct SidewaysPlayer: View {
    let track: Track
    let visible: Bool
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @State private var shown = true
    @State private var lyrics = false
    @State private var held: Double?
    @State private var touched = 0

    var body: some View {
        // The wide side is the phone's height.
        let wide = screen.size.height, tall = screen.size.width
        ZStack {
            if player.isYouTube { besideVideo(wide, tall) } else { picture(wide, tall) }
        }
        .frame(width: wide, height: tall)
        .background(.black)
        .rotationEffect(.degrees(90))
        .frame(width: tall, height: wide)
        .foregroundStyle(.white)
        .task(id: "\(touched) \(shown) \(player.isPlaying)") {
            guard shown, player.isPlaying else { return }
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled, held == nil { withAnimation(.easeInOut(duration: 0.3)) { shown = false } }
        }
    }

    private func picture(_ wide: CGFloat, _ tall: CGFloat) -> some View {
        let pane = lyrics ? wide * 0.38 : 0
        return HStack(spacing: 0) {
            ZStack {
                CoverImage(track.cover, large: true).frame(width: wide - pane, height: tall).clipped()
                Color.black.opacity(shown ? 0.45 : 0)
                if shown { controls.transition(.opacity) }
            }
            .frame(width: wide - pane, height: tall)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeInOut(duration: 0.25)) { shown.toggle() } }
            if lyrics { LyricsPane(track: track).frame(width: pane, height: tall) }
        }
        .animation(Motion.spring(0.9, 220), value: lyrics)
    }

    private var controls: some View {
        let part = held ?? Double(player.played)
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).type(19, .bold).lineLimit(1)
                    Text(track.artist).type(14, .semibold).opacity(0.7).lineLimit(1)
                }
                Spacer()
                button("lyrics", "Lyrics", lit: lyrics) { lyrics.toggle() }
                button("more_horiz", "More") { router.menu = MenuTarget(track: track, fromPlayer: true) }.accessibilityIdentifier("player-menu")
            }
            Spacer()
            HStack(spacing: 48) {
                Button { Haptic.tap(); touched += 1; player.previous() } label: { SkipGlyph(unit: 0.22, trigger: 0).scaleEffect(x: -1).frame(width: 60, height: 60).contentShape(Rectangle()) }.accessibilityLabel("Previous song")
                Button { Haptic.tap(); touched += 1; player.toggle() } label: { PlayPauseGlyph(playing: player.isPlaying, height: 38).frame(width: 60, height: 60).contentShape(Rectangle()) }.accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Button { Haptic.tap(); touched += 1; player.next() } label: { SkipGlyph(unit: 0.22, trigger: 0).frame(width: 60, height: 60).contentShape(Rectangle()) }.accessibilityLabel("Next song")
            }
            .buttonStyle(PressBounce(scale: 0.86))
            Spacer()
            HStack(spacing: 12) {
                Text((part * player.duration).clock)
                MochySlider(value: Binding(get: { part }, set: { held = $0 }), range: 0...1, height: 5) {
                    if let held { player.seek(to: held * player.duration) }
                    held = nil
                    touched += 1
                }
                .accessibilityLabel("Position")
                Text(player.duration.clock)
            }
            .type(12, .semibold, em: 0).monospacedDigit()
        }
        .padding(.horizontal, max(screen.top, 40)).padding(.vertical, 22)
    }

    /// The strips the picture leaves free, left and right of the video.
    private func besideVideo(_ wide: CGFloat, _ tall: CGFloat) -> some View {
        HStack {
            Spacer()
            VStack(spacing: 16) {
                LikeButton(track: track)
                button("more_horiz", "More") { router.menu = MenuTarget(track: track, fromPlayer: true) }.accessibilityIdentifier("player-menu")
            }
            .frame(width: (wide - tall * 16 / 9) / 2)
        }
    }

    private func button(_ icon: String, _ label: String, lit: Bool = false, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); touched += 1; action() } label: {
            Ic(icon, 20).frame(width: 43, height: 43).background(.white.opacity(lit ? 0.4 : 0.14), in: Circle())
        }
        .buttonStyle(PressBounce(scale: 0.86))
        .accessibilityLabel(label)
    }
}

/// The lyrics beside the picture.
private struct LyricsPane: View {
    let track: Track
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Group {
            switch player.lyrics.state {
            case .synced(let lines):
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(lines) { line in
                                Text(line.text.isEmpty ? "♪" : line.text).type(20, .bold)
                                    .foregroundStyle(.white.opacity(line.id == player.lyrics.current ? 1 : 0.35))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture { player.seek(to: line.time) }
                                    .id(line.id)
                            }
                        }
                        .padding(.vertical, 140).padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: player.lyrics.current, initial: true) { _, id in withAnimation(Motion.spring(0.9, 160)) { reader.scrollTo(id, anchor: .center) } }
                }
            case .plain(let text): ScrollView { Text(text).type(16, .semibold).padding(20) }
            case .loading: ProgressView().tint(.white)
            default: Text("No lyrics for this song").type(15, .semibold).opacity(0.55)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}
