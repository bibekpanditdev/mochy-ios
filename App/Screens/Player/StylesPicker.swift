import SwiftUI

/// Every look of the player as a live card. The open player shrinks into its card and grows back out of the one that is set.
/// Source: ui/player/studio/PlayerSelector.kt.
struct StylesPicker: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PlayerStyle.key) private var style = PlayerStyle.poster
    /// 0 is the player as it was, 1 the picker.
    @State private var open: CGFloat = 0
    @State private var column = 0
    @State private var rows = PlayerStyle.columns.map { _ in 0 }
    @State private var drag = CGSize.zero
    @State private var axis: Axis?
    @State private var lock = false
    @State private var lockStyle = 0

    private let gap: CGFloat = 18
    private let columns = PlayerStyle.columns
    private static let lockStyles = ["Flagship", "Turntable", "Off"]
    private var chosen: PlayerStyle { columns[column][rows[column]] }
    private var editable: Bool { lock ? lockStyle < 2 : ![.video, .timeline, .lyrics].contains(chosen) }

    var body: some View {
        let w = screen.size.width, h = screen.size.height, bottom = h * 0.825
        ZStack(alignment: .topLeading) {
            Color.black
            Group { if lock { lockCards } else { cards } }
                .contentShape(Rectangle())
                .gesture(swipe)
            header.frame(width: w).position(x: w / 2, y: screen.top + 10).opacity(Double(open))
            Group {
                dots.position(x: w / 2, y: bottom + 18)
                buttons.frame(width: w - 60).position(x: w / 2, y: min(h * 0.896, h - screen.bottom - 52))
                if lock { overLock.position(x: w / 2, y: min(h * 0.945, h - screen.bottom - 10)) }
            }
            .opacity(Double(open))
            .offset(y: (1 - open) * 160)
        }
        .frame(width: w, height: h)
        .foregroundStyle(.white)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear {
            // YouTube's video may only play while it can be seen.
            if player.isYouTube, player.isPlaying { player.toggle() }
            let now: PlayerStyle = player.isYouTube && style != .video ? .flagship : style
            column = columns.firstIndex { $0.contains(now) } ?? 0
            rows[column] = columns[column].firstIndex(of: now) ?? 0
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.spring(0.9, 220)) { open = 1 }
        }
    }

    // MARK: Cards

    /// As high as in Mochy, but never under the title, which starts lower on an iPhone.
    private var cardMiddle: CGFloat { max(0.465 * screen.size.height, screen.top + 34 + 0.36 * screen.size.height) }

    private var cards: some View {
        let w = screen.size.width, h = screen.size.height
        let scale: CGFloat = mix(1, 0.72, open), stepX: CGFloat = w * scale + gap, stepY: CGFloat = h * scale + gap
        let middle: CGFloat = mix(h / 2, cardMiddle, open)
        return ZStack {
            ForEach(columns.indices.filter { abs($0 - column) <= 1 }, id: \.self) { i in
                ForEach(columns[i].indices.filter { abs($0 - rows[i]) <= 1 }, id: \.self) { j in
                    let here = i == column && j == rows[i]
                    let across: CGFloat = CGFloat(i - column) * stepX, down: CGFloat = CGFloat(j - rows[i]) * stepY
                    let pulled: CGFloat = i == column ? drag.height : 0
                    let x: CGFloat = w / 2 + across + drag.width
                    let y: CGFloat = middle + down + pulled
                    // The one above or below comes in from under the title or the buttons, so it only shows once it moves.
                    let near: CGFloat = 1 - abs(down + pulled) / stepY
                    PlayerSheet(progress: .constant(1), preview: columns[i][j], live: here && axis == nil)
                        .clipShape(RoundedRectangle(cornerRadius: 34 / 0.72 * open, style: .continuous))
                        .scaleEffect(scale)
                        .opacity(Double(min(max(near * 2, 0), 1)))
                        .position(x: x, y: y)
                }
            }
        }
        .allowsHitTesting(open > 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Player style")
        .accessibilityValue(chosen.rawValue)
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
        .accessibilityIdentifier("style-card")
    }

    private var lockCards: some View {
        let w = screen.size.width, h = screen.size.height, step = w * 0.72 + gap
        return ZStack {
            ForEach(Self.lockStyles.indices, id: \.self) { i in
                let across: CGFloat = CGFloat(i - lockStyle) * step
                LockCard(kind: i)
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: 34 / 0.72, style: .continuous))
                    .scaleEffect(0.72)
                    .position(x: w / 2 + across + drag.width, y: cardMiddle)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lock screen style")
        .accessibilityValue(Self.lockStyles[lockStyle])
        .accessibilityAdjustableAction { self.step($0 == .increment ? 1 : -1) }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let x = value.translation.width, y = value.translation.height
                if axis == nil { axis = abs(x) > abs(y) || lock || columns[column].count == 1 ? .horizontal : .vertical }
                drag = axis == .horizontal ? CGSize(width: x, height: 0) : CGSize(width: 0, height: y)
            }
            .onEnded { value in
                let sideways = axis == .horizontal
                let flick = sideways ? value.predictedEndTranslation.width : value.predictedEndTranslation.height
                let side: CGFloat = sideways ? screen.size.width : screen.size.height, reach: CGFloat = side * 0.29
                let by = flick < -reach ? 1 : flick > reach ? -1 : 0
                axis = nil
                withAnimation(Motion.spring(0.86, 260)) {
                    drag = .zero
                    if by != 0 { if sideways { move(by) } else { rows[column] = min(max(rows[column] + by, 0), columns[column].count - 1) } }
                }
                if by != 0 { Haptic.tick() }
            }
    }

    private func move(_ by: Int) {
        if lock { lockStyle = min(max(lockStyle + by, 0), Self.lockStyles.count - 1) } else { column = min(max(column + by, 0), columns.count - 1) }
    }

    /// One style on, through the rows as well. For VoiceOver.
    private func step(_ by: Int) {
        if !lock, columns[column].indices.contains(rows[column] + by) { rows[column] += by } else { move(by) }
    }

    // MARK: Around them

    private var header: some View {
        let name = lock ? Self.lockStyles[lockStyle] : chosen.rawValue
        return ZStack {
            VStack(spacing: 1) {
                Text(lock ? "Lock screen" : "Styles").type(17, .bold).id(lock).transition(.push(from: lock ? .bottom : .top).combined(with: .opacity))
                Text(name).type(11, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).id(name).transition(.push(from: .bottom).combined(with: .opacity))
            }
            .animation(.easeInOut(duration: 0.3), value: name)
            .animation(.easeInOut(duration: 0.3), value: lock)
            .accessibilityElement(children: .combine)
            HStack {
                Button { Haptic.tap(); close() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).frame(width: 34, height: 34).background(.white.opacity(0.1), in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressBounce(scale: 0.86))
                .accessibilityLabel("Back").accessibilityIdentifier("styles-back")
                Spacer()
                HStack(spacing: 3) {
                    segment("music_note", "Player styles", on: !lock) { lock = false }
                    Color.white.opacity(0.6).frame(width: 1, height: 16)
                    segment("lock", "Lock screen styles", on: lock) { lock = true }
                }
                .padding(3).frame(height: 34)
                .background(.white.opacity(0.1), in: Capsule())
            }
            .padding(.leading, 16).padding(.trailing, 20)
        }
    }

    private func segment(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); withAnimation(Motion.spring(0.86, 300)) { action() } } label: {
            Ic(icon, 16).foregroundStyle(.white.opacity(on ? 1 : 0.52)).frame(width: 36, height: 28)
                .background(.white.opacity(on ? 0.18 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<(lock ? Self.lockStyles.count : columns.count), id: \.self) { i in
                Circle().fill(.white.opacity(i == (lock ? lockStyle : column) ? 1 : 0.32)).frame(width: 5, height: 5)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: column)
        .accessibilityHidden(true)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button {
                Haptic.tap()
                guard editable else { return router.say("This style has nothing to edit.") }
                close { player.expanded = false; router.jump(to: .nowPlaying) }
            } label: { capsule { Text("Edit").type(14, .semibold) }.opacity(editable ? 1 : 0.4) }
                .accessibilityIdentifier("style-edit")
            Button { Haptic.tap(); set() } label: { capsule { if lock { Ic("check", 18) } else { Text("Set").type(14, .semibold) } } }
                .accessibilityLabel("Set").accessibilityIdentifier("style-set")
        }
        .buttonStyle(PressBounce(scale: 0.96))
    }

    private func capsule(@ViewBuilder _ label: () -> some View) -> some View {
        label().frame(maxWidth: .infinity).frame(height: 40).background(.white.opacity(0.15), in: Capsule()).contentShape(Capsule())
    }

    private var overLock: some View {
        Button { Haptic.tap(); router.say("The iPhone's lock screen belongs to iOS. Your song, its cover and the buttons show up there by themselves.") } label: {
            HStack(spacing: 6) { Ic("lock", 13); Text("Allow over lock screen").type(12, .semibold, em: -0.02) }
                .padding(.horizontal, 14).frame(height: 28).background(.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(PressBounce(scale: 0.96))
        .opacity(0.5)
    }

    private func set() {
        if lock {
            router.say(lockStyle == 2 ? "Your iPhone's own lock screen is in use." : "Apps can't change the iPhone's lock screen, so this one stays as it is.")
            return
        }
        style = chosen
        if player.isYouTube, ![.flagship, .video].contains(chosen) { router.say("\(chosen.rawValue) is set. YouTube songs keep the Flagship look, so the video stays in sight.") }
        close()
    }

    /// Back into the player. Without "Set" it returns to the look it had.
    private func close(then: (() -> Void)? = nil) {
        lock = false
        let now: PlayerStyle = player.isYouTube && style != .video ? .flagship : style
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.spring(0.95, 260)) {
            column = columns.firstIndex { $0.contains(now) } ?? 0
            rows[column] = columns[column].firstIndex(of: now) ?? 0
            open = 0
        } completion: {
            router.styles = false
            then?()
        }
    }
}

/// How Mochy dresses Android's lock screen. Shown for the picture only, an iPhone keeps its own.
private struct LockCard: View {
    let kind: Int
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen
    @State private var colors = CoverColors.fallback

    var body: some View {
        let w = screen.size.width, h = screen.size.height
        ZStack(alignment: .topLeading) {
            if kind == 2 {
                VStack(spacing: 14) {
                    Ic("lock", 30).frame(width: 84, height: 84).background(.white.opacity(0.1), in: Circle())
                    Text("Off").type(24, .bold)
                    Text("Use your phone's default lock screen").type(15, .medium, em: -0.03).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
                }
                .padding(40).frame(width: w, height: h).background(Color(hex: 0x101012))
            } else if let track = player.current {
                AmbientBackground(colors: colors, running: false)
                if kind == 1 {
                    let label = Turntable(width: w).label
                    ZStack(alignment: .topLeading) {
                        Vinyl()
                        CoverImage(track.cover, large: true).frame(width: label.width, height: label.height).clipShape(Circle()).offset(x: label.minX, y: label.minY)
                    }
                    .offset(y: h * 0.12)
                } else {
                    CoverImage(track.cover, large: true).frame(width: w, height: h * 0.62)
                        .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                        .offset(y: h * 0.05)
                }
                Text(Date().formatted(.dateTime.hour().minute()) + "   " + Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .type(16, .semibold).frame(width: w).offset(y: h * 0.09)
                song(track).padding(.horizontal, 26).frame(width: w).offset(y: h * 0.82)
            }
        }
        .foregroundStyle(.white)
        .task(id: player.current?.cover) { if let cover = player.current?.cover { colors = await Artwork.colors(cover) } }
    }

    private func song(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Text(track.title).type(20, .bold).lineLimit(1)
                Text(track.artist).type(13, .medium, em: -0.03).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                Spacer(minLength: 0)
                Image(track.liked ? "heartFill" : "heart").resizable().scaledToFit().frame(width: 16, height: 16).frame(width: 34, height: 34).background(.white.opacity(0.14), in: Circle())
            }
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.3)).overlay(alignment: .leading) { Capsule().frame(width: geo.size.width * player.played) }
            }
            .frame(height: 3)
            HStack(spacing: 34) {
                SkipGlyph(unit: 0.17, trigger: 0).scaleEffect(x: -1)
                PlayPauseGlyph(playing: player.isPlaying, height: 24)
                SkipGlyph(unit: 0.17, trigger: 0)
            }
        }
    }
}
