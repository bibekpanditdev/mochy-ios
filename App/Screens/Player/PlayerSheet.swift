import SwiftUI

enum PlayerPage { case lyrics, queue }

/// The mini player and the full player, one view, so the cover can travel between them.
struct PlayerSheet: View {
    @Binding var progress: CGFloat
    /// A card in the styles picker: this look, and nothing in it takes a finger.
    var preview: PlayerStyle?
    /// Only the card in the middle moves.
    var live = true
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var page: PlayerPage?
    @State private var shownPage = PlayerPage.lyrics
    @State private var pageProgress: CGFloat = 0
    /// Lyrics and queue get the whole screen while nobody touches the controls.
    @State private var controlsHidden = false
    @State private var swipe: CGFloat = 0
    @State private var axis: Axis?
    @State private var colors = CoverColors.fallback
    /// A finger is on Poster's seek bar, so the sheet and the songs stay where they are.
    @State private var seeking = false
    @AppStorage(PlayerStyle.key) private var style = PlayerStyle.poster

    /// Where the finger holds the record's arm, as a part of the song.
    @State private var needle: Double?
    @State private var needleStart: Double?

    /// YouTube's video needs a clear rectangle, which only two looks have room for. A card shows the cover instead.
    private var tube: Bool { player.isYouTube && preview == nil }
    private var awake: Bool { player.active && live }
    private var look: PlayerStyle { preview ?? (tube && style != .video ? .flagship : style) }
    private var poster: Bool { look == .poster }
    private var turntable: Bool { look == .turntable }
    /// Flagship's title and buttons are on the player itself, the other styles have their own.
    private var flagship: Bool { look == .flagship }
    private var metrics: PlayerMetrics { PlayerMetrics(screen: screen, video: tube, style: look) }

    var body: some View {
        if let track = player.current {
            ZStack(alignment: .topLeading) {
                surface
                full(track)
                mini(track)
                if tube { video }
            }
            .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
            .allowsHitTesting(preview == nil)
            .onChange(of: player.expanded) { _, open in if preview == nil { settle(open) } }
            .onAppear { if player.expanded, preview == nil { settle(true) } }
            .task(id: track.cover) {
                let new = await Artwork.colors(track.cover)
                withAnimation(.easeInOut(duration: 0.6)) { colors = new }
                // The next cover is ready before a swipe brings it in.
                if let next = player.queue.upcoming.first { _ = await Artwork.load(next.track.cover, large: true) }
            }
        }
    }

    // MARK: Pieces

    /// The glass capsule growing into the full-screen background.
    private var surface: some View {
        let frame = metrics.mini.mixed(with: CGRect(origin: .zero, size: screen.size), progress)
        let shape = RoundedRectangle(cornerRadius: mix(20, 0, smoothstep(0.7, 1, progress)))
        return ZStack {
            Glass(shape: shape).opacity(1 - progress)
            ZStack {
                AmbientBackground(colors: colors, running: progress > 0 && awake)
                Color.black.opacity(0.18 + 0.22 * pageProgress)
                if look.isSplit { SplitBackground(colors: colors, layout: metrics.split).opacity(1 - pageProgress) }
            }
            .frame(width: screen.size.width, height: screen.size.height)
            .frame(width: frame.width, height: frame.height)
            .clipShape(shape)
            .opacity(smoothstep(0, 0.35, progress))
        }
        .frame(width: frame.width, height: frame.height)
        .contentShape(shape)
        .onTapGesture { if progress < 0.5 { player.expanded = true } }
        .gesture(sheetDrag)
        .offset(x: frame.minX, y: frame.minY)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func full(_ track: Track) -> some View {
        let opacity = smoothstep(0.35, 1, progress)
        if turntable, progress > 0 { Vinyl().opacity(opacity * (1 - pageProgress)) }
        cover(track)
        if progress > 0 {
            Group {
                if !tube, flagship { frost(track).opacity(opacity * (1 - pageProgress)) }
                if pageProgress > 0 {
                    pageContent(track)
                        .opacity(opacity * pageProgress)
                        .offset(y: (1 - pageProgress) * 120)
                }
                if poster {
                    PosterPlayer(track: track, visible: progress > 0.9 && pageProgress < 1 && awake, swipe: swipe, seeking: $seeking,
                                 show: { show($0) }, openArtist: { open(track) })
                        .simultaneousGesture(sheetDrag)
                        .opacity(opacity * (1 - pageProgress))
                        .offset(y: (1 - progress) * 160)
                        .allowsHitTesting(page == nil)
                } else if look.isSplit {
                    SplitPlayer(track: track, layout: metrics.split, visible: progress > 0.9 && pageProgress < 1 && awake, swipe: swipe, show: { show($0) })
                        .simultaneousGesture(sheetDrag)
                        .opacity(opacity * (1 - pageProgress))
                        .allowsHitTesting(page == nil)
                } else if !flagship {
                    other(track)
                        .opacity(opacity * (1 - pageProgress))
                        .allowsHitTesting(page == nil)
                } else {
                    songRow(track)
                        .opacity(opacity * (1 - pageProgress))
                        .offset(y: metrics.songRowTop + (1 - progress) * 160)
                }
                if flagship || pageProgress > 0 {
                    let hidden = controlsHidden && page != nil
                    controls(track)
                        .opacity(hidden ? 0 : opacity * (flagship ? 1 : pageProgress))
                        .offset(y: metrics.controlsTop(page: pageProgress) + (1 - progress) * 160 + (hidden ? 60 : 0))
                        .allowsHitTesting(!hidden && (flagship || page != nil))
                }
                if look != .ipod || page != nil { handle.opacity(opacity) }
            }
            .allowsHitTesting(progress > 0.9)
            .accessibilityHidden(progress < 0.9)
        }
    }

    /// The looks that bring a whole screen of their own.
    @ViewBuilder private func other(_ track: Track) -> some View {
        let visible = progress > 0.9 && pageProgress < 1 && awake
        switch look {
        case .turntable:
            TurntablePlayer(track: track, metrics: metrics, visible: visible, held: $needle, seeking: $seeking, show: { show($0) }, openArtist: { open(track) })
                .simultaneousGesture(sheetDrag)
        case .video: SidewaysPlayer(track: track, visible: visible)
        case .ipod: IpodPlayer(track: track, visible: visible)
        case .bedside: BedsideTiles(track: track, visible: visible)
        case .clock: BigClock(track: track)
        default: EmptyView()
        }
    }

    private func cover(_ track: Track) -> some View {
        let frame = metrics.cover(open: progress, page: pageProgress)
        let corner = mix(9, mix(metrics.fullCorner, 12, pageProgress), progress)
        let full = progress * (1 - pageProgress)
        let scale = mix(1, player.isPlaying && flagship ? 1.05 : 1, full)
        // Nothing may cover the YouTube video, so its thumbnail makes room. Some looks have no cover, or one of their own.
        let gone = tube ? smoothstep(0.2, 0.6, progress) : look.hidesCover ? smoothstep(0.2, 0.6, full) : 0
        return MovingCoverView(track: track, playing: player.isPlaying, active: awake && full > 0.25 && !tube)
            .frame(width: frame.width, height: frame.height)
            .overlay {
                // Poster's disc darkens toward its rim.
                if poster {
                    RadialGradient(colors: [.clear, .black.opacity(0.28)], center: UnitPoint(x: 0.13, y: 0.06 / 1.22),
                                   startRadius: frame.width * 1.14 * 0.82, endRadius: frame.width * 1.14)
                        .opacity(full)
                }
            }
            .clipShape(Disc(round: poster ? full : 0))
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .modifier(Spin(on: turntable, share: full, running: awake && progress > 0.9))
            .shadow(color: .black.opacity(poster ? 0.3 * full : 0), radius: 14, y: 10)
            .scaleEffect(scale)
            .animation(Motion.spring(0.8, 260), value: player.isPlaying)
            .offset(x: frame.minX + swipe, y: frame.minY)
            .opacity(1 - gone)
            .onTapGesture {
                if progress < 0.5 { player.expanded = true } else if page != nil { show(nil) }
            }
            // Mochy opens its styles when the cover is held.
            .onLongPressGesture(minimumDuration: 0.5) {
                guard progress == 1, page == nil else { return }
                Haptic.tap()
                router.styles = true
            }
            .gesture(sheetDrag)
    }

    /// The cover melting into the background below it, and a shade for the text on top.
    private func frost(_ track: Track) -> some View {
        let h = screen.size.height, cover = metrics.fullCover
        return ZStack(alignment: .top) {
            CoverImage(track.cover)
                .frame(width: cover.width, height: cover.height)
                .blur(radius: 40, opaque: true)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.50 / 0.63), .init(color: .black.opacity(0.7), location: 0.565 / 0.63),
                                             .init(color: .black, location: 0.59 / 0.63)], startPoint: .top, endPoint: .bottom))
            AmbientBackground(colors: colors, running: progress > 0 && awake && pageProgress < 1)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0.54), .init(color: .black, location: 0.63)],
                                     startPoint: .top, endPoint: .bottom))
            LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0), .init(color: .clear, location: 0.14),
                                   .init(color: .clear, location: 0.45), .init(color: .black.opacity(0.34), location: 0.6)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: screen.size.width, height: h)
        .offset(x: swipe * 0.4, y: (1 - progress) * h * 0.3)
        .allowsHitTesting(false)
    }

    private var video: some View {
        let frame = look == .video && page == nil ? metrics.sideVideoFrame : metrics.videoFrame
        let side = look == .video && page == nil
        return YouTubePlayerView(source: player.youTube)
            .frame(width: frame.width, height: frame.height)
            .rotationEffect(.degrees(side ? 90 : 0))
            .offset(x: frame.minX, y: frame.minY + (1 - progress) * screen.size.height)
            .accessibilityHidden(progress < 0.9)
    }

    private var handle: some View {
        Button { page == nil ? player.expanded = false : show(nil) } label: {
            Capsule().fill(.white.opacity(0.6)).frame(width: 100, height: 5)
                .frame(width: 150, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce())
        .simultaneousGesture(sheetDrag)
        .frame(width: screen.size.width)
        .offset(y: screen.top - 4)
        .accessibilityLabel(page == nil ? "Close player" : "Back to the player")
        .accessibilityIdentifier("player-handle")
    }

    private func songRow(_ track: Track) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(track.title).type(22, .bold).lineLimit(1)
                    FormatBadge(track: track)
                }
                Button { open(track) } label: {
                    Text(track.artist).type(16, .semibold).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .buttonStyle(PressBounce(scale: 0.97))
                .accessibilityHint("Opens the artist")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LikeButton(track: track)
            RoundButton(icon: "chevron.up", label: "More", lit: false) {
                router.menu = MenuTarget(track: track, fromPlayer: true)
            }
            .accessibilityIdentifier("player-menu")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Theme.playerInset)
        .frame(width: screen.size.width, height: 48)
        .gesture(sheetDrag)
    }

    private func controls(_ track: Track) -> some View {
        VStack(spacing: 0) {
            SeekBar()
            Transport(metrics: metrics)
                .frame(maxHeight: .infinity)
            CardDeck(metrics: metrics, page: page) { show($0) }
                .frame(height: metrics.deckHeight)
        }
        .frame(width: screen.size.width, height: screen.size.height - metrics.controlsTop(page: pageProgress))
        .overlay(alignment: .topTrailing) {
            PageButtons(track: track, page: shownPage)
                .padding(.trailing, Theme.playerInset)
                // Its bottom edge sits just above the seek bar.
                .alignmentGuide(.top) { $0[.bottom] + 6 }
                .opacity(pageProgress)
                .allowsHitTesting(page != nil)
                .accessibilityHidden(page == nil)
        }
    }

    private func pageContent(_ track: Track) -> some View {
        VStack(spacing: 0) {
            PageHeader(track: track, page: shownPage, video: tube)
                .frame(height: 60)
                .padding(.bottom, 10)
                .padding(.top, metrics.pageHeaderBottom - 70)
            switch shownPage {
            case .lyrics: LyricsPage(controlsHidden: $controlsHidden, tint: colors.lyric, bottom: screen.size.height - metrics.pageSeekTop)
            case .queue: QueuePage(controlsHidden: $controlsHidden, bottom: screen.size.height - metrics.pageSeekTop)
            }
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
    }

    private func mini(_ track: Track) -> some View {
        let frame = metrics.mini
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).type(14, .semibold, em: -0.03).foregroundStyle(.white).lineLimit(1)
                Text(track.artist).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.94)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { player.expanded = true }
            .gesture(sheetDrag)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Now playing: \(track.title), \(track.artist)")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("mini-player")
            Button { Haptic.tap(); player.toggle() } label: {
                PlayPauseGlyph(playing: player.isPlaying, height: 20).frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Button { Haptic.tap(); player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 19)).frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Next song")
        }
        .buttonStyle(PressBounce(scale: 0.85))
        .foregroundStyle(.white)
        .padding(.leading, 68).padding(.trailing, 12)
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: mix(frame.minY, frame.minY - 80, progress))
        .opacity(1 - smoothstep(0, 0.25, progress))
        .allowsHitTesting(progress < 0.1)
        .accessibilityHidden(progress > 0.1)
    }

    // MARK: Moves

    private func settle(_ open: Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.player) {
            progress = open ? 1 : 0
            if !open { pageProgress = 0 }
        }
        if !open { page = nil; controlsHidden = false }
    }

    private func show(_ new: PlayerPage?) {
        page = new
        if let new { shownPage = new }
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : new == nil ? Motion.pageClose : Motion.pageOpen) {
            pageProgress = new == nil ? 0 : 1
            controlsHidden = false
        }
    }

    private func open(_ track: Track) {
        player.expanded = false
        router.open(track.artistRoute)
    }

    /// Up and down opens and closes. Sideways changes the song.
    private var sheetDrag: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard !seeking else { return }
                let x = value.translation.width, y = value.translation.height
                if axis == nil { axis = abs(x) > abs(y) ? .horizontal : .vertical }
                if axis == .horizontal {
                    guard page == nil else { return }
                    // On the record a sideways finger moves the arm.
                    if turntable { turnRecord(x) } else { swipe = x }
                } else if page != nil {
                    pageProgress = 1 - min(max(y / 400, 0), 1)
                } else if follows(value) {
                    let travel = metrics.mini.minY
                    progress = min(max((player.expanded ? 1 : 0) - y / travel, 0), 1)
                }
            }
            .onEnded { value in
                guard axis != nil else { return }
                defer { axis = nil }
                let velocity = value.velocity
                if axis == .horizontal, turntable {
                    if let needle { player.seek(to: needle * player.duration) }
                    needle = nil
                    needleStart = nil
                } else if axis == .horizontal {
                    let commit = abs(swipe) > 40 || abs(velocity.width) > 600
                    finishSwipe(commit ? (swipe < 0 ? 1 : -1) : 0)
                } else if page != nil {
                    show(pageProgress < 0.7 || velocity.height > 600 ? nil : page)
                } else if !player.expanded, !Pref.followFinger.on {
                    if value.translation.height < -40 { player.expanded = true }
                } else if player.expanded, value.translation.height < -60 {
                    show(.lyrics)
                } else if follows(value) {
                    let open = abs(velocity.height) > 500 ? velocity.height < 0 : progress > 0.5
                    settle(open)
                    if player.expanded != open { player.expanded = open }
                }
            }
    }

    /// The open player comes down with a swipe on its upper half, or anywhere when the user asked for that.
    private func follows(_ value: DragGesture.Value) -> Bool {
        player.expanded ? Pref.swipeDown.on || value.startLocation.y < screen.size.height * 0.5 : Pref.followFinger.on
    }

    private func turnRecord(_ x: CGFloat) {
        guard player.duration > 0 else { return }
        if needleStart == nil {
            Haptic.tap()
            needleStart = Double(player.played)
        }
        let new = min(max((needleStart ?? 0) + Double(x / screen.size.width), 0), 1)
        if let needle, Int(needle * player.duration / 10) != Int(new * player.duration / 10) { Haptic.tick() }
        needle = new
    }

    private func finishSwipe(_ direction: Int) {
        let canMove = direction > 0 ? !player.queue.upcoming.isEmpty || player.queue.repeatMode != .off
                                    : !player.queue.history.isEmpty
        guard direction != 0, canMove else {
            withAnimation(Motion.spring(0.8, 320)) { swipe = 0 }
            return
        }
        let out = screen.size.width + 20
        withAnimation(.easeOut(duration: 0.16)) { swipe = direction > 0 ? -out : out } completion: {
            Haptic.tick()
            if direction > 0 { player.next() } else if let last = player.queue.history.last { player.jump(to: last) }
            swipe = direction > 0 ? out : -out
            withAnimation(Motion.spring(0.9, 320)) { swipe = 0 }
        }
    }
}

/// The record turns with the song: once in 14 seconds, and it stands still with it.
private struct Spin: ViewModifier {
    let on: Bool
    /// How much of the turn is shown, so the cover stands upright again in the mini player.
    let share: CGFloat
    let running: Bool
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if on, !reduceMotion {
            TimelineView(.animation(paused: !player.isPlaying || !running)) { _ in
                let turn = (player.now * 26).truncatingRemainder(dividingBy: 360)
                content.rotationEffect(.degrees((turn > 180 ? turn - 360 : turn) * Double(share)))
            }
        } else { content }
    }
}
