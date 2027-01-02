import SwiftUI

enum PlayerStyle: String, CaseIterable, Identifiable {
    case poster = "Poster", flagship = "Flagship", turntable = "Turntable", video = "Full video", ipod = "iPod", bedside = "Bedside", clock = "Big clock", timeline = "Timeline", lyrics = "Lyrics"
    static let key = "playerStyle"
    /// As they stand in the picker. A second one in a column is reached by swiping up.
    static let columns: [[PlayerStyle]] = [[.flagship], [.turntable], [.video], [.ipod], [.bedside, .clock], [.poster], [.timeline, .lyrics]]
    var id: String { rawValue }
    /// Built around the line between played and left.
    var isSplit: Bool { self == .timeline || self == .lyrics }
    /// Draws a cover of its own, or none, so the one from the mini player fades out on the way up.
    var hidesCover: Bool { self == .lyrics || self == .ipod || self == .clock || self == .video }
}

/// Mochy's Poster style: the cover as a great disc, the song's words set big, and pills down the right side.
/// PlayerSheet draws the disc, because it is the cover that travels up from the mini player. Source: AlternatePlayerStyles.kt.
struct PosterPlayer: View {
    let track: Track
    let visible: Bool
    /// How far a sideways swipe has moved the cover. The words go with it.
    let swipe: CGFloat
    @Binding var seeking: Bool
    let show: (PlayerPage) -> Void
    let openArtist: () -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen
    @State private var out: CGFloat = 0

    private var bottom: CGFloat { max(36, screen.bottom + 10) }

    var body: some View {
        let w = screen.size.width, h = screen.size.height
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                PosterWords(track: track, visible: visible, base: min(max(w * 0.12, 34), 56))
                    .offset(y: 34 * out)
                    .allowsHitTesting(false)
                Button(action: openArtist) {
                    Text(track.artist).type(min(max(w * 0.034, 12), 15), .semibold, em: -0.035).lineLimit(1)
                }
                .buttonStyle(PressBounce(scale: 0.97)).accessibilityIdentifier("player-artist")
                .accessibilityHint("Opens the artist")
                .padding(.top, 12)
                if player.lyrics.isSynced {
                    Text(track.title).type(min(max(w * 0.05, 17), 22), .bold, em: -0.035).lineLimit(1).padding(.top, 3)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(.white.opacity(0.7))
            .animation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.82), value: player.lyrics.isSynced)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The sound bars stand where the words would start.
            .padding(.top, min(w * 1.24, h * 0.6) + 60)
            .padding(.leading, 28).padding(.trailing, 22 + 59 + 16).padding(.bottom, bottom)
            .offset(x: swipe)

            PosterRing(out: $out, seeking: $seeking, visible: visible)
            PlayerPills(track: track)
                .padding(.trailing, 22).padding(.bottom, bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            PlayerMenu(track: track, visible: visible, size: 43, inset: screen.top + 16, show: show)
        }
        .frame(width: w, height: h)
    }
}

// MARK: Pills

/// Heart, back, play and next, one above the other.
struct PlayerPills: View {
    let track: Track
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library
    @State private var nextTaps = 0
    @State private var backTaps = 0

    var body: some View {
        let liked = library.isLiked(track.id), size = CGSize(width: 59, height: 42)
        return VStack(spacing: 11) {
            Button { Haptic.tap(); library.toggleLike(track) } label: {
                Image(liked ? "heartFill" : "heart").resizable().scaledToFit().frame(width: 20, height: 20)
                    .foregroundStyle(.white.opacity(liked ? 1 : 0.85))
                    .pill(size)
            }
            .buttonStyle(PressBounce(scale: 0.84))
            .accessibilityLabel(liked ? "Unlike" : "Like")
            .accessibilityIdentifier("like")
            HoldButton(label: "Previous song", hint: "Hold to play at half speed", size: size,
                       tap: { backTaps += 1; player.previous() }, hold: { player.setBoost($0 ? 0.5 : nil) }) {
                SkipGlyph(unit: 0.16, trigger: backTaps).scaleEffect(x: -1).pill(size)
            }
            Button { Haptic.tap(); player.toggle() } label: {
                PlayPauseGlyph(playing: player.isPlaying, height: 21).pill(size)
            }
            .buttonStyle(PressBounce(scale: 0.84))
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("play-pause")
            HoldButton(label: "Next song", hint: "Hold to play at double speed", size: size,
                       tap: { nextTaps += 1; player.next() }, hold: { player.setBoost($0 ? 2 : nil) }) {
                SkipGlyph(unit: 0.16, trigger: nextTaps).pill(size)
            }
            .opacity(player.queue.upcoming.isEmpty && player.queue.repeatMode == .off ? 0.36 : 1)
        }
        .overlay(alignment: .top) { BoostBadge().offset(y: -32) }
    }
}

// MARK: Menu

/// The chevron and its list. The rows come one after the other, the nearest to the chevron first. Source: PlayerExpandMenuOverlay.kt.
struct PlayerMenu: View {
    let track: Track
    let visible: Bool
    let size: CGFloat
    /// From the top of the screen, or from its bottom when `low`.
    let inset: CGFloat
    /// Stands at the bottom left and opens upward.
    var low = false
    let show: (PlayerPage) -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var open = false

    var body: some View {
        let queue = player.queue
        ZStack(alignment: low ? .bottomLeading : .topTrailing) {
            Color.black.opacity(open ? 0.72 : 0)
                .contentShape(Rectangle())
                .onTapGesture { open = false }
                .allowsHitTesting(open)
                .accessibilityHidden(true)
                .animation(Motion.ease(0.35), value: open)
            VStack(alignment: low ? .leading : .trailing, spacing: 14) {
                row(0, "Lyrics", "lyrics") { open = false; show(.lyrics) }
                row(1, "Queue", "queue_music") { open = false; show(.queue) }
                // These two leave the list open, so the change can be seen.
                row(2, "Shuffle", "shuffle", lit: queue.shuffled) { player.toggleShuffle() }
                row(3, "Repeat", "repeat", lit: queue.repeatMode != .off, badge: queue.repeatMode == .one ? "1" : nil) { player.cycleRepeat() }
                row(4, "Other menu", "more_horiz") { open = false; router.menu = MenuTarget(track: track, fromPlayer: true) }
                row(5, "Rotate", "screen_rotation") { open = false; router.say("The player stays upright on iPhone. Full video is the style that lies on its side.") }
                row(6, "Edit player", "tune") { open = false; router.styles = true }
            }
            .padding(low ? .bottom : .top, inset + size + 14).padding(low ? .leading : .trailing, low ? 30 : 22)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
            Button { Haptic.tap(); open.toggle() } label: {
                Image(systemName: low ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(open ? 1 : 0.9))
                    .rotationEffect(.degrees(open ? 180 : 0))
                    .frame(width: size, height: size)
                    .background(.white.opacity(open ? 0.4 : 0.08), in: Circle())
                    .scaleEffect(open ? 0.86 : 1)
            }
            .buttonStyle(PressBounce(scale: 0.86))
            .animation(Motion.ease(0.35), value: open)
            .padding(low ? .bottom : .top, inset).padding(low ? .leading : .trailing, low ? 30 : 22)
            .accessibilityLabel(open ? "Close menu" : "Menu")
            .accessibilityIdentifier("player-menu")
        }
        .onChange(of: visible) { if !visible { open = false } }
    }

    private func row(_ order: Int, _ title: String, _ icon: String, lit: Bool = false, badge: String? = nil, action: @escaping () -> Void) -> some View {
        let wait = low ? 6 - order : order
        let disc = Ic(icon, 20)
            .frame(width: 43, height: 43)
            .background(.white.opacity(lit ? 0.4 : 0.08), in: Circle())
            .overlay { if let badge { Text(badge).type(8, .bold, em: 0) } }
        let name = Text(title).type(14, .semibold, em: -0.03).shadow(color: .black.opacity(0.4), radius: 6)
        return Button { Haptic.tap(); action() } label: {
            HStack(spacing: 14) { if low { disc; name } else { name; disc } }.foregroundStyle(.white)
                // Else a touch between the name and the icon closes the menu.
                .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.9))
        .accessibilityAddTraits(lit ? .isSelected : [])
        .accessibilityIdentifier("menu-\(title)")
        .softBlur(open ? 0 : 8)
        .scaleEffect(open ? 1 : 0.7)
        .offset(y: open ? 0 : 55)
        .opacity(open ? 1 : 0)
        .animation(open ? Motion.ease(0.39).delay(Double(wait) * 0.04) : Motion.ease(0.32).delay(Double(order) * 0.02), value: open)
    }
}

/// How the playing song is stored, in a thin frame.
struct FormatBadge: View {
    let track: Track
    var body: some View {
        if Prefs.shared.on(.formatBadge), !track.format.isEmpty {
            Text(track.format).type(10, .bold, em: 0)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 5.8)
                .frame(height: 20)
                .overlay { RoundedRectangle(cornerRadius: 6.2).strokeBorder(.white.opacity(0.55), lineWidth: 1.25) }
                .fixedSize()
        }
    }
}

private extension View {
    func pill(_ size: CGSize) -> some View {
        frame(width: size.width, height: size.height)
            .background(.white.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
    }
}

// MARK: Words

/// The line being sung, set big. Without synced lyrics the title takes its place.
/// shortcut: words light up from left to right as a whole, split them into letters and mirror them for Arabic or Hebrew songs.
struct PosterWords: View {
    let track: Track
    let visible: Bool
    let base: CGFloat
    /// Stands under the title when there are no synced lyrics.
    var note: String?
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if player.lyrics.isSynced {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !player.isPlaying || !visible)) { _ in
                    lines(at: player.now, base: base, room: geo.size)
                }
                .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    title(base: base, room: geo.size).opacity(note == nil ? 1 : 0.55)
                    if let note { Text(note).type(13, .medium).foregroundStyle(.white.opacity(0.62)) }
                }
                .id(track.id).transition(.opacity.combined(with: .offset(y: 30)))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func lines(at time: TimeInterval, base: CGFloat, room: CGSize) -> some View {
        let script = player.lyrics.script, gap = base * 0.28
        let shown = script.visible(at: time)
        PosterStack(gap: gap) {
            ForEach(shown) { line in
                let above = script.lines.last { $0.id < line.id }?.overlaps ?? false
                // Lines that share the space get half of it each.
                let height = line.overlaps || above ? (room.height * 0.94 - gap) / 2 : room.height * 0.94
                let words = line.words.map(\.text)
                PosterLine(words: line.words, scales: PosterFit.scales(words), size: PosterFit.size(words, base: base, width: room.width, height: height),
                           enter: line.enter, exit: line.exit, time: time, still: reduceMotion)
                    .layoutValue(key: Hold.self, value: line.overlaps ? 1 - smoothstep(0, 0.46, CGFloat(time - (line.exit ?? .infinity))) : 0)
            }
        }
        if shown.isEmpty, let next = script.lines.first(where: { $0.enter > time }) {
            let start = script.lines.last { $0.enter <= time }?.exit ?? 0
            if next.enter - start >= 3 {
                InterludeDots(line: LyricLine(id: -1, time: start, text: ""), next: next.enter, active: true, size: 19).foregroundStyle(.white)
            }
        }
    }

    private func title(base: CGFloat, room: CGSize) -> some View {
        let words = track.title.split(separator: " ").map(String.init)
        // A long title starts smaller.
        let start = base * min(max(14 / CGFloat(max(track.title.count, 1)), 0.52), 1).squareRoot()
        return PosterLine(words: words.map { TimedWord(text: $0, start: 0, end: 0) }, scales: PosterFit.scales(words),
                          size: PosterFit.size(words, base: start, width: room.width, height: room.height),
                          enter: -.infinity, exit: nil, time: 1, still: true)
    }
}

private struct PosterLine: View {
    let words: [TimedWord]
    let scales: [CGFloat]
    let size: CGFloat
    let enter: TimeInterval
    let exit: TimeInterval?
    let time: TimeInterval
    /// Reduce Motion: lines fade, nothing flies.
    let still: Bool

    var body: some View {
        WordFlow(space: size * 0.26) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                let come = phase(enter + 0.065 * Double(i), 0.56)
                let go = exit.map { phase($0 + 0.04 * Double(i), 0.46) } ?? 0
                let growth = phase(word.start, max(0.52, (word.end - word.start) * 0.75))
                let grown = scales[i] > 1 ? mix(1 / scales[i], 1, growth) : 1
                PosterWord(text: word.text, size: size * scales[i], sung: CGFloat(word.sung(time)),
                           glow: 1 - phase(word.end, 0.45))
                    .scaleEffect(grown, anchor: .topLeading)
                    .softBlur(still ? 0 : 8 * (1 - come + go))
                    .offset(y: still ? 0 : size * (0.5 * (1 - come) - 0.6 * go))
                    .opacity(come * (1 - go))
                    .layoutValue(key: Grown.self, value: grown)
            }
        }
    }

    /// How far a move that began at `start` has come, 0 to 1.
    private func phase(_ start: TimeInterval, _ length: TimeInterval) -> CGFloat {
        smoothstep(0, CGFloat(length), CGFloat(time - start))
    }
}

private struct PosterWord: View {
    let text: String
    let size: CGFloat
    let sung: CGFloat
    let glow: CGFloat

    var body: some View {
        let edge = sung * 1.3
        let word = Text(text).font(.custom(Inter.bold.rawValue, fixedSize: size)).tracking(size * -0.035).foregroundStyle(.white).fixedSize()
        word.opacity(0.32)
            .overlay {
                if sung > 0 {
                    word.mask {
                        LinearGradient(stops: [.init(color: .black, location: max(edge - 0.3, 0)), .init(color: .clear, location: min(edge, 1))],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                    .shadow(color: .white.opacity(Prefs.shared.on(.bloom) ? 0.5 * glow : 0), radius: size * 0.13)
                }
            }
            .offset(y: size * 0.04 * (1 - smoothstep(0, 1, sung)))
    }
}

/// How big the words of a line are set, so the line fits its space.
@MainActor
enum PosterFit {
    /// The shortest word of three letters or more is set much larger, like a poster shouting it. Very long words step down.
    static func scales(_ words: [String]) -> [CGFloat] {
        let loud = words.count > 1 ? words.indices.filter { words[$0].count >= 3 }.min { words[$0].count < words[$1].count } : nil
        return words.indices.map { i in
            i == loud ? 1.55 : words[i].count >= 11 ? 0.74 : words[i].count >= 9 ? 0.86 : 1
        }
    }

    private struct Key: Hashable {
        let words: [String]
        let base, width, height: CGFloat
    }
    private static var known: [Key: CGFloat] = [:]

    static func size(_ words: [String], base: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        let key = Key(words: words, base: base, width: width, height: height)
        if let size = known[key] { return size }
        // Asked for on every frame, so the answer is kept. A song needs about sixty.
        if known.count > 400 { known = [:] }
        let scales = scales(words)
        var size = base
        for _ in 0..<10 where !fits(words, scales, size, width, height) { size *= 0.88 }
        known[key] = size
        return size
    }

    private static func fits(_ words: [String], _ scales: [CGFloat], _ size: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Bool {
        var x: CGFloat = 0, row: CGFloat = 0, total: CGFloat = 0
        for (word, scale) in zip(words, scales) {
            let font = UIFont(name: Inter.bold.rawValue, size: size * scale) ?? .boldSystemFont(ofSize: size * scale)
            let w = (word as NSString).size(withAttributes: [.font: font, .kern: size * scale * -0.035]).width
            if w > width { return false }
            if x > 0, x + w > width {
                total += row * 0.98
                x = 0
                row = 0
            }
            x += w + size * 0.26
            row = max(row, font.lineHeight)
        }
        return total + row <= height
    }
}

private struct Grown: LayoutValueKey { static let defaultValue: CGFloat = 1 }
private struct Hold: LayoutValueKey { static let defaultValue: CGFloat = 0 }

/// Words in rows on a shared baseline. Rows break as if every word had its full size, so a growing word stays in its row.
private struct WordFlow: Layout {
    let space: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: places(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (word, point) in zip(subviews, places(bounds.width, subviews).points) {
            word.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func places(_ width: CGFloat, _ words: Subviews) -> (height: CGFloat, points: [CGPoint]) {
        let sizes = words.map { $0.dimensions(in: .unspecified) }
        let scales = words.map { $0[Grown.self] }
        var points: [CGPoint] = []
        var top: CGFloat = 0
        var start = 0
        while start < sizes.count {
            var end = start
            var used: CGFloat = 0
            while end < sizes.count, end == start || used + sizes[end].width <= width {
                used += sizes[end].width + space
                end += 1
            }
            var base: CGFloat = 0, height: CGFloat = 0, x: CGFloat = 0
            for i in start..<end {
                base = max(base, sizes[i][.firstTextBaseline] * scales[i])
                height = max(height, sizes[i].height * scales[i])
            }
            for i in start..<end {
                points.append(CGPoint(x: x, y: top + base - sizes[i][.firstTextBaseline] * scales[i]))
                x += sizes[i].width * scales[i] + space
            }
            top += height * 0.98
            start = end
        }
        return (top, points)
    }
}

/// Lines in one place. One still being sung pushes the next down, and gives the room back as it flies off.
private struct PosterStack: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = ProposedViewSize(width: bounds.width, height: nil)
        var y = bounds.minY
        for line in subviews {
            line.place(at: CGPoint(x: bounds.minX, y: y), proposal: room)
            y += (line.sizeThatFits(room).height + gap) * line[Hold.self]
        }
    }
}
