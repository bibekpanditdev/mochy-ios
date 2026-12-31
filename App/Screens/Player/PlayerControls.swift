import SwiftUI

struct RoundButton: View {
    let icon: String
    let label: String
    let lit: Bool
    let action: () -> Void

    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(lit ? 1 : 0.88))
                .frame(width: 34, height: 34)
                .background(.white.opacity(lit ? 0.38 : 0.22), in: Circle())
        }
        .buttonStyle(PressBounce(scale: 0.86))
        .accessibilityLabel(label)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

struct LikeButton: View {
    let track: Track
    @Environment(Library.self) private var library

    var body: some View {
        let liked = library.isLiked(track.id)
        Button { Haptic.tap(); library.toggleLike(track) } label: {
            Image(liked ? "heartFill" : "heart").resizable().scaledToFit()
                .foregroundStyle(.white.opacity(liked ? 1 : 0.88))
                .frame(width: 17, height: 17)
                .offset(y: 0.5)
                .frame(width: 34, height: 34)
                .background(.white.opacity(liked ? 0.38 : 0.22), in: Circle())
                .scaleEffect(liked ? 1 : 0.98)
                .animation(Motion.spring(0.4, 420), value: liked)
        }
        .buttonStyle(PressBounce(scale: 0.86))
        .accessibilityLabel(liked ? "Unlike" : "Like")
        .accessibilityIdentifier("like")
    }
}

struct PlayPauseGlyph: View {
    let playing: Bool
    let height: CGFloat

    var body: some View {
        ZStack {
            Image("playGlyph").resizable().scaledToFit()
                .frame(height: height)
                .scaleEffect(playing ? 0.5 : 1).opacity(playing ? 0 : 1)
            HStack(spacing: height * 0.145) {
                Capsule().frame(width: height * 0.29)
                Capsule().frame(width: height * 0.29)
            }
            .frame(height: height * 0.86)
            .scaleEffect(playing ? 1 : 0.5).opacity(playing ? 1 : 0)
        }
        .foregroundStyle(.white)
        .animation(Motion.spring(0.5, 420), value: playing)
    }
}

/// Two triangles. On a tap they move one place along, and the first shrinks away.
struct SkipGlyph: View {
    let unit: CGFloat
    let trigger: Int
    @State private var t: CGFloat = 0

    var body: some View {
        let step = 61 * unit
        ZStack {
            ForEach(-1..<2, id: \.self) { place in
                let shown = place == -1 ? t : place == 1 ? 1 - t : 1
                Image("skipGlyph").resizable()
                    .frame(width: 96.32 * unit, height: 116.66 * unit)
                    .scaleEffect(shown).opacity(shown)
                    .offset(x: (CGFloat(place) + t - 0.5) * step)
            }
        }
        .frame(width: 157.32 * unit, height: 116.66 * unit)
        .foregroundStyle(.white)
        .onChange(of: trigger) {
            t = 0
            // The end of the move looks the same as its start, so going back to 0 can't be seen.
            withAnimation(Motion.spring(0.6, 320)) { t = 1 } completion: { t = 0 }
        }
    }
}

struct Transport: View {
    let metrics: PlayerMetrics
    @Environment(PlayerModel.self) private var player
    @State private var nextTaps = 0
    @State private var backTaps = 0

    var body: some View {
        let w = metrics.screen.size.width
        let hasNext = !player.queue.upcoming.isEmpty || player.queue.repeatMode != .off
        ZStack {
            HoldButton(label: "Previous song", hint: "Hold to play at half speed", tap: { backTaps += 1; player.previous() }, hold: { player.setBoost($0 ? 0.5 : nil) }) {
                SkipGlyph(unit: metrics.unit, trigger: backTaps).scaleEffect(x: -1)
            }
            .position(x: w * metrics.skipCentre, y: 38)
            Button { Haptic.tap(); player.toggle() } label: {
                PlayPauseGlyph(playing: player.isPlaying, height: 131 * metrics.unit)
                    .frame(width: 76, height: 76).contentShape(Rectangle())
            }
            .buttonStyle(PressBounce(scale: 0.85))
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("play-pause")
            .position(x: w * 0.5, y: 38)
            HoldButton(label: "Next song", hint: "Hold to play at double speed", tap: { nextTaps += 1; player.next() }, hold: { player.setBoost($0 ? 2 : nil) }) {
                SkipGlyph(unit: metrics.unit, trigger: nextTaps)
            }
            .opacity(hasNext ? 1 : 0.36)
            .position(x: w * (1 - metrics.skipCentre), y: 38)
        }
        .frame(width: w, height: 76)
        .overlay(alignment: .top) {
            BoostBadge().offset(y: -14)
        }
    }
}

/// "2×" while a finger holds a skip button.
struct BoostBadge: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        ZStack {
            if let boost = player.boost {
                Text(boost == 2 ? "2×" : "0.5×").type(13, .bold, em: 0).foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.92), in: Capsule())
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(Motion.spring(0.7, 420), value: player.boost)
    }
}

/// Tells a tap from a hold.
struct HoldButton<Label: View>: View {
    let label: String
    let hint: String
    var size = CGSize(width: 76, height: 76)
    let tap: () -> Void
    let hold: (Bool) -> Void
    @ViewBuilder let content: Label
    @GestureState private var pressing = false
    @State private var holding = false
    @State private var timer: Task<Void, Never>?

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .scaleEffect(pressing ? 0.88 : 1)
            .animation(Motion.spring(0.5, 520), value: pressing)
            .gesture(DragGesture(minimumDistance: 0)
                .updating($pressing) { _, state, _ in state = true }
                .onEnded { value in
                    if !holding, abs(value.translation.width) < 40, abs(value.translation.height) < 40 { Haptic.tap(); tap() }
                })
            .onChange(of: pressing) { _, now in
                timer?.cancel()
                if now {
                    timer = Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        holding = true
                        Haptic.tick()
                        hold(true)
                    }
                } else if holding {
                    holding = false
                    hold(false)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tap() }
    }
}

struct SeekBar: View {
    @Environment(PlayerModel.self) private var player
    @State private var held: CGFloat?
    /// How far the finger is past an end: the bar stretches after it.
    @State private var stretch: CGFloat = 0

    var body: some View {
        let length = max(player.duration, 0)
        let fraction = held ?? player.played
        let shown = TimeInterval(fraction) * length
        VStack(spacing: 0) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.34))
                    Rectangle().fill(.white).frame(width: (w + abs(stretch)) * fraction)
                }
                .frame(width: w + abs(stretch), height: held == nil ? 7 : 14)
                .clipShape(Capsule())
                .offset(x: min(stretch, 0))
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = value.location.x
                        if held == nil { withAnimation(Motion.spring(0.72, 520)) { held = min(max(x / w, 0), 1) } }
                        held = min(max(x / w, 0), 1)
                        let over = x < 0 ? x : max(x - w, 0)
                        stretch = (over < 0 ? -26 : 26) * (1 - exp(-abs(over) / 120))
                    }
                    .onEnded { _ in
                        if let held { player.seek(to: TimeInterval(held) * length) }
                        withAnimation(Motion.spring(0.72, 520)) { held = nil }
                        withAnimation(Motion.spring(0.45, 420)) { stretch = 0 }
                    })
            }
            .frame(height: 28)
            HStack {
                Text(shown.clock)
                Spacer()
                Text(length.clock)
            }
            .type(12, .semibold, em: -0.02)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 4)
            .scaleEffect(held == nil ? 1 : 1.1)
            .offset(y: held == nil ? 0 : 4)
        }
        .padding(.horizontal, Theme.playerInset)
        .disabled(length <= 0)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(shown.clock) of \(length.clock)")
        .accessibilityAdjustableAction { direction in
            player.seek(to: player.time + (direction == .increment ? 10 : -10))
        }
        .accessibilityIdentifier("seek-bar")
    }
}

/// The two cards at the bottom of the player: the current lyric and the next song. Swipe up to swap them.
struct CardDeck: View {
    let metrics: PlayerMetrics
    /// The page that is open. The front card then leads to the other one.
    let page: PlayerPage?
    let open: (PlayerPage) -> Void
    @Environment(PlayerModel.self) private var player
    @State private var front = PlayerPage.lyrics
    /// 0 has the lyrics in front, 1 the queue.
    @State private var flip: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            card(1 - flip) { lyric }.zIndex(flip < 0.5 ? 1 : 0)
            card(flip) { next }.zIndex(flip < 0.5 ? 0 : 1)
        }
        .padding(.horizontal, 26)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture { Haptic.tap(); open(front) }
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { value in
                let moved = min(max(-value.translation.height / 70, 0), 1)
                flip = front == .lyrics ? moved : 1 - moved
            }
            .onEnded { value in
                if -value.translation.height > 70 * 0.35 || value.velocity.height < -126 {
                    front = front == .lyrics ? .queue : .lyrics
                    Haptic.tick()
                }
                withAnimation(Motion.spring(0.78, 340)) { flip = front == .lyrics ? 0 : 1 }
            })
        .onChange(of: page, initial: true) {
            guard let page else { return }
            front = page == .lyrics ? .queue : .lyrics
            withAnimation(Motion.spring(0.78, 340)) { flip = front == .lyrics ? 0 : 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(front == .lyrics ? "Lyrics" : "Queue")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(front) }
        .accessibilityAction(named: "Lyrics") { open(.lyrics) }
        .accessibilityAction(named: "Queue") { open(.queue) }
        .accessibilityIdentifier("card-deck")
    }

    /// `f` is how far in front the card is.
    private func card(_ f: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        let height = metrics.deckHeight - 7
        return content()
            .opacity(f * f * (3 - 2 * f))
            .frame(height: 46)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .frame(height: height + 40)
            .background {
                RoundedRectangle(cornerRadius: 24).fill(.white.opacity(mix(0.012, 0.025, f)))
                    .strokeBorder(.white.opacity(mix(0.04, 0.08, f)), lineWidth: 1.15)
                    .padding(.horizontal, mix(10, 0, f))
            }
            // The card runs on below the screen, so it has no bottom edge.
            .frame(height: height, alignment: .top)
            .scaleEffect(mix(0.94, 1, f), anchor: .bottom)
            .offset(y: mix(-7, 0, f))
    }

    private var lyric: some View {
        let words = player.lyrics.current.map { player.lyrics.script.words(of: $0) } ?? []
        return Group {
            if words.isEmpty {
                Text(line).foregroundStyle(.white.opacity(0.92))
            } else {
                TimelineView(.animation(minimumInterval: 1 / 20, paused: !player.isPlaying)) { _ in sweep(words, at: player.now) }
            }
        }
        .type(17, .bold, em: -0.04).lineLimit(1)
        .id(line)
        .transition(.push(from: .bottom).combined(with: .opacity))
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.tabs, value: line)
        .clipped()
        .padding(.horizontal, 18)
    }

    /// The words light up as they are sung, and a line too long for the card slides along.
    private func sweep(_ words: [TimedWord], at time: TimeInterval) -> some View {
        let text = words.enumerated().reduce(Text("")) { text, item in
            text + Text((item.offset == 0 ? "" : " ") + item.element.text)
                .foregroundStyle(Color.white.opacity(0.45 + 0.55 * item.element.sung(time)))
        }
        let start = words[0].start, end = words[words.count - 1].end
        let done = CGFloat(min(max((time - start) / max(end - start, 0.1), 0), 1))
        let room = metrics.screen.size.width - 2 * (26 + 18)
        return text.fixedSize().visualEffect { content, proxy in content.offset(x: -max(proxy.size.width - room, 0) * done) }
    }

    private var line: String {
        switch player.lyrics.state {
        case .synced(let lines):
            guard let i = player.lyrics.current else { return "Lyrics" }
            return lines[i].text.isEmpty ? "♪" : lines[i].text
        case .plain: return "Lyrics"
        case .loading: return "Looking for lyrics…"
        case .none, .failed: return "No lyrics"
        }
    }

    @ViewBuilder private var next: some View {
        if let track = player.queue.upcoming.first?.track {
            HStack(spacing: 10) {
                CoverImage(track.cover).frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 8.4))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Next Song").type(11, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.6))
                    Text("\(track.title) - \(track.artist)").type(14, .semibold, em: -0.03).foregroundStyle(.white).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
        } else {
            Text("Nothing up next").type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
        }
    }
}
