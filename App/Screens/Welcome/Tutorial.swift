import SwiftUI

/// Three small lessons on a player in the page. Sources: onboarding/TutorialPages.kt, TutorialPlayer.kt and TutorialEditor.kt.
struct TutorialPage: View {
    let next: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lesson = 0

    var body: some View {
        TutorialLesson(lesson: lesson) {
            guard lesson < 2 else { return next() }
            withAnimation(still ? .easeInOut(duration: 0.2) : Motion.spring(0.9, 200)) { lesson += 1 }
        }
        .id(lesson)
        .transition(.page(forward: true))
    }
}

/// One move to learn.
private enum TutorialTask {
    case hold, swipe, card, openLyrics, closeLyrics, chevron, other

    static let lessons: [[TutorialTask]] = [[.hold], [.swipe, .card, .openLyrics, .closeLyrics], [.chevron, .other]]

    var text: String {
        switch self {
        case .hold: "Hold the player cover"
        case .swipe: "Swipe the cover left or right"
        case .card: "Slide the bottom card up or down to switch it"
        case .openLyrics: "Swipe up on the controls to open the lyrics"
        case .closeLyrics: "Tap the cover, or swipe down on the player area, to close them"
        case .chevron: "Tap the chevron button to open quick actions"
        case .other: "Tap Other menu to open the settings sheet"
        }
    }

    /// The part of the phone to look at: 0 is its top, 1 its bottom.
    static func camera(_ lesson: Int, _ task: TutorialTask?) -> CGFloat {
        switch task {
        case .hold, .swipe, .closeLyrics, .other: 0
        case .card, .openLyrics, .chevron: 1
        case nil: lesson == 1 ? 0 : 1
        }
    }
}

private struct TutorialLesson: View {
    let lesson: Int
    let next: () -> Void
    @Environment(\.screen) private var screen
    @State private var done = 0
    @State private var risen = false
    /// The task written over the phone, before it can be tried.
    @State private var noted = false
    @State private var camera: CGFloat

    init(lesson: Int, next: @escaping () -> Void) {
        self.lesson = lesson; self.next = next
        _camera = State(initialValue: TutorialTask.camera(lesson, TutorialTask.lessons[lesson][0]))
    }

    private static let names = ["player editor", "player gestures", "player menu"]
    private static let ends = ["That opens the editor. Pick a style, move things around, make it yours.",
                               "That's how the lyrics open and close. You can tap the cover or swipe down on the player area anytime.",
                               "More song options and player settings live in this sheet. Swipe down to close any sheet."]
    private static let bezel: CGFloat = 8
    private var task: TutorialTask? { TutorialTask.lessons[lesson].dropFirst(done).first }

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tutorial").type(34, .bold, em: -0.04).frame(height: 38).accessibilityAddTraits(.isHeader)
                    Text("The basics of using Mochy").type(13).foregroundStyle(Paper.muted).frame(height: 25)
                }
                Spacer()
                Text("\(lesson + 1)/3 · \(Self.names[lesson])").type(11).foregroundStyle(Paper.muted).frame(height: 25).padding(.top, 12)
            }
            GeometryReader { stage($0.size) }
        }
        .padding(.horizontal, 28).padding(.top, 62)
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                PaperButton("Skip", dark: true, action: next)
                Button { Haptic.tap(); next() } label: {
                    Ic("navigate_next", 26).frame(width: 50, height: 50).background(Color(hex: 0x353535), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(PressBounce(scale: 0.92)).opacity(task == nil ? 1 : 0.25).disabled(task != nil)
                .accessibilityLabel("Next").accessibilityIdentifier("tutorial-next")
            }
            .padding(.horizontal, 38).padding(.bottom, screen.foot)
        }
        .task(id: done) { await tell() }
    }

    /// Says what to do, then shows the place to do it.
    private func tell() async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        if done == 0 {
            await wait(0.42)
            withAnimation(Motion.rise(0.56)) { risen = true }
        } else {
            await wait(task == nil ? 0.9 : task == .openLyrics ? 1 : 0.5)
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.24)) { noted = true }
        await wait(2)
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.42)) { noted = false }
        withAnimation(Motion.rise(0.72)) { camera = TutorialTask.camera(lesson, task) }
    }

    // MARK: The phone

    /// The phone is as wide as the page, so it can be too tall for it. Then it slides, and fades where it leaves the page.
    private func stage(_ size: CGSize) -> some View {
        let inner: CGFloat = max(size.width - 2 * Self.bezel, 1), fit: CGFloat = inner / screen.size.width
        let innerHeight: CGFloat = screen.size.height * fit, height: CGFloat = innerHeight + 2 * Self.bezel
        let buttons: CGFloat = screen.foot + 50, clear: CGFloat = buttons + 18
        let whole: Bool = height <= size.height - 16 - clear
        let top: CGFloat = whole ? max((size.height - clear - height) / 2, 16) : 16
        let bottom: CGFloat = whole ? top : size.height - clear - height
        let y: CGFloat = mix(top, bottom, camera)
        let fadeTop: CGFloat = min(max(size.height * 0.24, 115), 165), fadeBottom: CGFloat = min(max(size.height * 0.24, 120), 175)
        let topShare: CGFloat = min(max((14 - y) / 50, 0), 1), bottomShare: CGFloat = min(max((y + height - (size.height - buttons - 14)) / 64, 0), 1)
        // The middle of what can be seen of the phone, for the note.
        let seenTop: CGFloat = max(y + Self.bezel, fadeTop * 0.42 * topShare)
        let seenBottom: CGFloat = min(y + height - Self.bezel, size.height - buttons - fadeBottom * 0.35 * bottomShare)
        let shift: CGFloat = (seenTop + seenBottom) / 2 - (y + height / 2)
        return ZStack(alignment: .top) {
            player(1 / fit)
                .frame(width: screen.size.width, height: screen.size.height)
                .scaleEffect(fit, anchor: .topLeading)
                .frame(width: inner, height: innerHeight, alignment: .topLeading)
                // Without a container, "not hidden" would reach every part inside and show the ones that are hidden.
                .accessibilityElement(children: .contain).accessibilityHidden(noted)
                .overlay { if noted { note.offset(y: shift).frame(maxWidth: .infinity, maxHeight: .infinity).background(Paper.card).contentShape(Rectangle()).transition(.opacity) } }
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 30))
                .padding(Self.bezel)
                .background(Color(hex: 0x3B3B3B), in: RoundedRectangle(cornerRadius: 38))
                .offset(y: y + (risen ? 0 : 28))
                .opacity(risen ? 1 : 0)
            fade([(0, 1), (0.18, 0.94), (0.4, 0.72), (0.64, 0.36), (0.84, 0.1), (1, 0)]).frame(height: fadeTop).opacity(Double(topShare))
            let solid: CGFloat = min(max((fadeBottom + 27.5) / (buttons + fadeBottom), 0.45), 0.92)
            fade([(0, 0), (solid * 0.22, 0.1), (solid * 0.45, 0.34), (solid * 0.68, 0.68), (solid * 0.88, 0.92), (solid, 1), (1, 1)])
                .frame(height: buttons + fadeBottom).opacity(Double(bottomShare)).frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }

    private func fade(_ stops: [(CGFloat, Double)]) -> some View {
        LinearGradient(stops: stops.map { .init(color: Paper.page.opacity($0.1), location: $0.0) }, startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
    }

    @ViewBuilder private func player(_ hint: CGFloat) -> some View {
        if lesson == 0 {
            TutorialEditor(task: task, hint: hint) { done += 1 }
        } else {
            TutorialPlayer(task: task, noted: noted, hint: hint) { done += 1 }
        }
    }

    private var note: some View {
        VStack(spacing: 12) {
            switch task {
            case .hold, .closeLyrics: Ic("touch_hold", 36)
            case .swipe: SwipeGlyph()
            case .card: SwipeGlyph().rotationEffect(.degrees(90))
            case .openLyrics: SwipeGlyph().rotationEffect(.degrees(-90))
            case .chevron: Ic("expand_less", 36)
            case .other: Ic("more_horiz", 36)
            case nil: Ic("check", 36)
            }
            Text(task?.text ?? Self.ends[lesson]).type(17, em: -0.04).lineSpacing(1.4).multilineTextAlignment(.center)
        }
        .foregroundStyle(Color(hex: 0xADADAD))
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tutorial-note")
    }
}

/// A finger and an arrow to the right.
private struct SwipeGlyph: View {
    var body: some View {
        Canvas { c, size in
            let middle = size.height / 2, tip = size.width - 3
            c.fill(Path(ellipseIn: CGRect(x: 2, y: middle - 11, width: 22, height: 22)), with: .foreground)
            var arrow = Path()
            arrow.move(to: CGPoint(x: 26, y: middle)); arrow.addLine(to: CGPoint(x: tip, y: middle))
            arrow.move(to: CGPoint(x: tip - 8, y: middle - 8)); arrow.addLine(to: CGPoint(x: tip, y: middle)); arrow.addLine(to: CGPoint(x: tip - 8, y: middle + 8))
            c.stroke(arrow, with: .foreground, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 56, height: 56)
        .accessibilityHidden(true)
    }
}

/// A light spot that makes the move again and again.
private struct HintDot: View {
    enum Move { case press, left, up, down }
    let move: Move
    /// The phone is drawn smaller, the spot is not.
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(paused: still)) { now in
            let t = still ? 0.45 : now.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 1.6) / 1.6
            Canvas { c, size in draw(c, CGPoint(x: size.width / 2, y: size.height / 2), CGFloat(t)) }
        }
        .frame(width: 140 * scale, height: 140 * scale)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ c: GraphicsContext, _ middle: CGPoint, _ t: CGFloat) {
        func circle(_ at: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)) }
        func part(_ from: CGFloat, _ length: CGFloat) -> CGFloat { min(max((t - from) / length, 0), 1) }
        let dot = 13 * scale, end = 1 - part(0.82, 0.18)
        if move == .press {
            let press = part(0, 0.25), ring = part(0.2, 0.6)
            c.stroke(circle(middle, dot + 26 * scale * ring), with: .color(.white.opacity(0.35 * Double(1 - ring))), lineWidth: 2.5 * scale)
            c.fill(circle(middle, dot * (1.1 - 0.15 * press)), with: .color(.white.opacity(0.9 * Double(press * end))))
            return
        }
        let way = part(0.12, 0.6), moved = way < 0.5 ? 2 * way * way : 1 - pow(2 - 2 * way, 2) / 2, shown = part(0, 0.12) * end
        let x: CGFloat = move == .left ? -1 : 0, y: CGFloat = move == .up ? -1 : move == .down ? 1 : 0, far = 46 * scale
        let from = CGPoint(x: middle.x - x * far, y: middle.y - y * far)
        let now = CGPoint(x: from.x + 2 * x * far * moved, y: from.y + 2 * y * far * moved)
        var trail = Path()
        trail.move(to: from); trail.addLine(to: now)
        c.stroke(trail, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.4 * Double(shown))]), startPoint: from, endPoint: now), style: StrokeStyle(lineWidth: dot * 1.4, lineCap: .round))
        c.fill(circle(now, dot), with: .color(.white.opacity(0.9 * Double(shown))))
    }
}

// MARK: The player

/// Mochy's own examples are other people's records, so these are made up.
private struct TutorialSong {
    let title: String, lyric: String
    var artist = "Mochy"
    var cover: Cover { .generated(title) }
    static let all = [TutorialSong(title: "Blue Afternoon", lyric: "And the whole city hums along"), TutorialSong(title: "Coffee Run", lyric: "One more cup and then we go")]
}

/// A Flagship player that only answers the move of the moment. It is laid out for the whole screen.
private struct TutorialPlayer: View {
    let task: TutorialTask?
    var noted = false
    let hint: CGFloat
    /// Shows a record instead of the wide cover, for the editor's second card.
    var record = false
    var passed: () -> Void = {}
    @Environment(\.screen) private var screen
    @State private var index = 0
    @State private var drag: CGFloat = 0
    @State private var colors = CoverColors.fallback
    /// How far the lyrics are open.
    @State private var lyrics: CGFloat = 0
    @State private var held: CGFloat?
    @State private var menu = false
    @State private var sheet = false

    private var w: CGFloat { screen.size.width }
    private var h: CGFloat { screen.size.height }
    private var song: TutorialSong { TutorialSong.all[index & 1] }
    private var coverHeight: CGFloat { h * 0.63 }
    /// The bottom of the transport buttons, and of the row with the title: TutorialPlayer.kt adds these up from below.
    private var transportBottom: CGFloat { h - 53 - (h * 0.19 + 4) / 2 }
    private var rowMiddle: CGFloat { transportBottom - (h * 0.19 + 4) / 2 - 157 }
    /// What makes room for the lyrics.
    private func gone(_ speed: CGFloat) -> Double { Double(max(1 - lyrics * speed, 0)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                AmbientBackground(colors: colors, running: false).blur(radius: 24 * lyrics).overlay(.black.opacity(0.32 * Double(lyrics)))
                covers.opacity(gone(2.5))
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.24), location: 0.46), .init(color: .black.opacity(0.24), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: h * 0.462).offset(y: h * 0.538).allowsHitTesting(false)
                row.opacity(gone(2))
                seek.offset(y: rowMiddle + 27 + 16 - 6)
                transport.offset(y: transportBottom - 76)
                if task == .openLyrics || task == .closeLyrics { controls }
                TutorialDeck(lyric: song.lyric, next: TutorialSong.all[1 - index & 1], active: task == .card, lyricsInFront: task == .openLyrics && noted, flipped: passed)
                    .overlay { if task == .card { HintDot(move: .down, scale: hint) } }
                    .padding(.horizontal, 26).opacity(gone(2)).offset(y: h - 53)
                page.allowsHitTesting(task == .closeLyrics)
                quickMenu
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: sheet ? 28 : 0))
            .scaleEffect(sheet ? 0.92 : 1)
            Color.black.opacity(sheet ? 0.35 : 0).allowsHitTesting(false)
            if sheet { options.transition(.move(edge: .bottom)) }
        }
        .foregroundStyle(.white)
        .frame(width: w, height: h, alignment: .topLeading)
        .background(.black)
        .clipped()
        .task(id: index) { colors = await Artwork.colors(song.cover) }
    }

    // MARK: Cover

    private var covers: some View {
        ZStack {
            ForEach(-1..<2, id: \.self) { place in
                picture(TutorialSong.all[(index + place) & 1]).offset(x: drag + CGFloat(place) * (w + 24))
            }
        }
        .frame(width: w, height: coverHeight)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.5) { if task == .hold { Haptic.tap(); passed() } }
        .simultaneousGesture(DragGesture(minimumDistance: 10)
            .onChanged { if task == .swipe { drag = $0.translation.width } }
            .onEnded { _ in if task == .swipe { swiped() } })
        .overlay { if task == .hold || task == .swipe { HintDot(move: task == .hold ? .press : .left, scale: hint) } }
        .accessibilityElement()
        .accessibilityLabel("Cover").accessibilityIdentifier("tutorial-cover")
        .accessibilityAction { if task == .hold { passed() } else if task == .swipe { drag = -w; swiped() } }
        .accessibilityHidden(task != .hold && task != .swipe)
    }

    @ViewBuilder private func picture(_ song: TutorialSong) -> some View {
        if record {
            Circle().fill(Color(hex: 0x101010)).overlay { CoverImage(song.cover).frame(width: w * 0.46, height: w * 0.46).clipShape(Circle()) }
                .frame(width: w - 48, height: w - 48)
        } else {
            CoverImage(song.cover, large: true).frame(width: w, height: coverHeight)
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.74), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        }
    }

    private func swiped() {
        guard abs(drag) > w * 0.22 else { return withAnimation(Motion.spring(0.8, 420)) { drag = 0 } }
        let way: CGFloat = drag < 0 ? -1 : 1
        withAnimation(.easeInOut(duration: 0.24)) { drag = way * (w + 24) } completion: {
            // The next cover now stands where this one was, so the jump can't be seen.
            index -= Int(way); drag = 0
            passed()
        }
    }

    // MARK: Song and controls

    private var row: some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).type(22, .bold).lineLimit(1)
                Text(song.artist).type(16).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(index)
            .transition(.asymmetric(insertion: .offset(x: w / 4).combined(with: .opacity), removal: .offset(x: -w / 4).combined(with: .opacity)))
            Image("heart").resizable().scaledToFit().frame(width: 17, height: 17).modifier(Disc())
            Button { if task == .chevron { Haptic.tap(); menu = true; passed() } } label: {
                Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold)).modifier(Disc()).contentShape(Rectangle().inset(by: -7))
            }
            .buttonStyle(PressBounce(scale: 0.86))
            .opacity(menu ? 0 : 1)
            .overlay { if task == .chevron { HintDot(move: .press, scale: hint) } }
            .accessibilityLabel("Quick actions").accessibilityIdentifier("tutorial-menu")
            .accessibilityHidden(task != .chevron)
        }
        .padding(.horizontal, Theme.playerInset)
        .frame(width: w, height: 54)
        .animation(.easeOut(duration: 0.32), value: index)
        .offset(y: rowMiddle - 27)
    }

    private struct Disc: ViewModifier {
        var fill = 0.22
        func body(content: Content) -> some View { content.foregroundStyle(.white.opacity(0.88)).frame(width: 34, height: 34).background(.white.opacity(fill), in: Circle()) }
    }

    private var seek: some View {
        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.34)).overlay(alignment: .leading) { Rectangle().frame(width: (w - 2 * Theme.playerInset) * 0.36) }
                .clipShape(Capsule()).frame(height: 7).frame(height: 28)
            HStack { Text("1:12"); Spacer(); Text("-2:04") }.type(12).monospacedDigit().foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 4)
        }
        .padding(.horizontal, Theme.playerInset)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var transport: some View {
        let metrics = PlayerMetrics(screen: screen), unit = metrics.unit
        return ZStack {
            SkipGlyph(unit: unit, trigger: 0).scaleEffect(x: -1).position(x: w * metrics.skipCentre, y: 38)
            PlayPauseGlyph(playing: true, height: 131 * unit).position(x: w / 2, y: 38)
            SkipGlyph(unit: unit, trigger: 0).position(x: w * (1 - metrics.skipCentre), y: 38)
        }
        .frame(width: w, height: 76)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Lyrics

    /// Pulls the lyrics up or down over the whole area of the controls.
    private var controls: some View {
        let top = h * 0.56, opens = task == .openLyrics
        return Color.clear.contentShape(Rectangle())
            .frame(width: w, height: h - top - (opens ? 53 : 0))
            .gesture(DragGesture(minimumDistance: 6)
                .onChanged { value in
                    let from = held ?? lyrics
                    held = from
                    lyrics = min(max(from - value.translation.height / 260, 0), 1)
                }
                .onEnded { _ in
                    held = nil
                    if (opens ? lyrics > 0.3 : lyrics < 0.7) { turnLyrics(opens, 0.32) } else { withAnimation(Motion.spring(0.9, 420)) { lyrics = opens ? 0 : 1 } }
                })
            .overlay { if opens { HintDot(move: .up, scale: hint) } }
            .offset(y: top)
            .accessibilityElement()
            .accessibilityLabel("Controls").accessibilityIdentifier("tutorial-lyrics")
            .accessibilityAction { turnLyrics(opens, 0.32) }
    }

    private func turnLyrics(_ open: Bool, _ seconds: Double) {
        withAnimation(.easeInOut(duration: seconds)) { lyrics = open ? 1 : 0 } completion: { passed() }
    }

    private var page: some View {
        let top = screen.top + 28
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 22) {
                Text(song.lyric).type(32, .bold).accessibilityHidden(true)
                ForEach([0.82, 0.64, 0.74] as [CGFloat], id: \.self) { RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.14)).frame(width: (w - 72) * $0, height: 26) }
            }
            .padding(.horizontal, 36).offset(y: top + 106 + (1 - lyrics) * 48).opacity(Double(lyrics))
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title).type(17, .bold)
                Text(song.artist).type(14).foregroundStyle(.white.opacity(0.6))
            }
            .lineLimit(1).frame(height: 60).offset(x: 114, y: top).opacity(Double(lyrics))
            Button { if task == .closeLyrics { Haptic.tap(); turnLyrics(false, 0.38) } } label: { CoverImage(song.cover, large: true).frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 10)) }
                .buttonStyle(.plain)
                .scaleEffect(mix(w / 60, 1, lyrics), anchor: .topLeading)
                .overlay { if task == .closeLyrics { HintDot(move: .press, scale: hint) } }
                .offset(x: 36 * lyrics, y: top * lyrics)
                .opacity(Double(min(lyrics * 3, 1)))
                .accessibilityLabel("Close lyrics").accessibilityIdentifier("tutorial-close")
                .accessibilityHidden(task != .closeLyrics)
        }
    }

    // MARK: Menu

    /// Mochy's four actions flying out of the chevron.
    private var quickMenu: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black.opacity(menu ? 0.72 : 0).animation(Motion.rise(menu ? 0.35 : 0.26), value: menu)
            VStack(alignment: .trailing, spacing: 16) {
                Button { if task == .other { Haptic.tap(); menu = false; withAnimation(.timingCurve(0.57, 0.53, 0, 1, duration: 0.44)) { sheet = true }; passed() } } label: { action(0, "Other menu", "more_horiz") }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine).accessibilityLabel("Other menu").accessibilityIdentifier("tutorial-other")
                    .accessibilityHidden(task != .other || !menu)
                ForEach(Array([("Sleep timer", "sleep_timer"), ("See video", "slow_motion_video"), ("Repeat", "repeat")].enumerated()), id: \.offset) { i, item in
                    action(i + 1, item.0, item.1).accessibilityHidden(true)
                }
            }
            .padding(.trailing, Theme.playerInset).padding(.bottom, h - rowMiddle + 17 + 14)
            Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold)).modifier(Disc(fill: 0.32))
                .rotationEffect(.degrees(menu ? 180 : 0)).scaleEffect(menu ? 0.86 : 1).opacity(menu ? 1 : 0)
                .animation(Motion.rise(0.35), value: menu)
                .padding(.trailing, Theme.playerInset).padding(.bottom, h - rowMiddle - 17)
                .accessibilityHidden(true)
        }
        .frame(width: w, height: h)
        .allowsHitTesting(menu)
    }

    private func action(_ order: Int, _ name: String, _ icon: String) -> some View {
        HStack(spacing: 18) {
            Text(name).type(14)
            Ic(icon, 17).modifier(Disc(fill: 0.16)).overlay { if order == 0, task == .other { HintDot(move: .press, scale: hint) } }
        }
        .contentShape(Rectangle())
        .scaleEffect(menu ? 1 : 0.7).offset(y: menu ? 0 : 20).opacity(menu ? 1 : 0)
        .animation(menu ? Motion.spring(0.54, 320).delay(Double(3 - order) * 0.04) : .easeInOut(duration: 0.18).delay(Double(order) * 0.025), value: menu)
    }

    private var options: some View {
        VStack(spacing: 8) {
            MenuHeader(cover: song.cover, title: song.title, detail: "by \(song.artist)") {}.padding(.bottom, 12)
            HStack(spacing: 10) { MenuCardFace(icon: "radio", title: "Start radio"); MenuCardFace(icon: "playlist_add", title: "Add to playlist") }.padding(.bottom, 2)
            HStack(spacing: 10) { MenuCardFace(icon: "download", title: "Download"); MenuCardFace(icon: "share", title: "Share") }.padding(.bottom, 8)
            MenuRow(icon: "cast", title: "Change device output")
            MenuRow(icon: "sleep_timer", title: "Sleep timer")
            MenuRow(icon: "speed", title: "Playback speed and tempo")
            MenuRow(icon: "equalizer", title: "Equalizer")
            MenuRow(icon: "edit", title: "Edit player")
        }
        .padding(.horizontal, 20).padding(.top, 42)
        .frame(width: w, height: h * 0.7, alignment: .top)
        .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.7)).frame(width: 120, height: 5).padding(.top, 13.5) }
        .background(Theme.menu)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .frame(maxHeight: .infinity, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The two cards at the bottom. A pull up or down brings the other one to the front.
private struct TutorialDeck: View {
    let lyric: String
    let next: TutorialSong
    let active: Bool
    let lyricsInFront: Bool
    let flipped: () -> Void
    @State private var songInFront = false
    @State private var drag: CGFloat = 0
    /// 0 is where a card comes from the back, 1 where it rests.
    @State private var rise: CGFloat = 1
    private static let height: CGFloat = 46, peek: CGFloat = 7

    var body: some View {
        ZStack(alignment: .top) {
            face(24 * 0.94, 0.012, 0.04).padding(.horizontal, 10).scaleEffect(x: 0.94)
                .frame(height: 140).offset(y: 53 - Self.height * 0.94 - Self.peek)
                .frame(height: Self.peek, alignment: .top).clipped()
            Group { if songInFront { song } else { Text(lyric).type(15).lineLimit(1).padding(.horizontal, 18).frame(maxWidth: .infinity, alignment: .leading) } }
                .frame(height: Self.height).frame(height: 146, alignment: .top)
                .background { face(24, 0.025, 0.08) }
                .scaleEffect(mix(0.94, 1, rise), anchor: .top)
                .offset(y: Self.peek + drag - (1 - rise) * Self.peek)
                .opacity(Double(1 - abs(drag) / (Self.height * 1.4)))
        }
        .frame(height: 53, alignment: .top)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 6).onChanged { if active { drag = $0.translation.height } }.onEnded { _ in if active { flip() } })
        .task(id: lyricsInFront) {
            guard lyricsInFront, songInFront else { return }
            try? await Task.sleep(for: .seconds(0.26))
            songInFront = false
        }
        .accessibilityElement()
        .accessibilityLabel("Bottom card").accessibilityIdentifier("tutorial-card")
        .accessibilityAction { if active { drag = 40; flip() } }
        .accessibilityHidden(!active)
    }

    private func flip() {
        guard abs(drag) >= 24 else { return withAnimation(Motion.spring(0.8, 420)) { drag = 0 } }
        withAnimation(.easeInOut(duration: 0.2)) { drag = (drag < 0 ? -1 : 1) * Self.height * 1.4 } completion: {
            songInFront.toggle(); rise = 0; drag = 0
            withAnimation(Motion.spring(0.75, 380)) { rise = 1 } completion: { flipped() }
        }
    }

    private func face(_ corner: CGFloat, _ fill: Double, _ line: Double) -> some View {
        RoundedRectangle(cornerRadius: corner).fill(.white.opacity(fill)).strokeBorder(.white.opacity(line), lineWidth: 1.15)
    }

    private var song: some View {
        HStack(spacing: 8) {
            CoverImage(next.cover).frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 8.4))
            VStack(alignment: .leading, spacing: 0) {
                Text("Next Song").type(11).foregroundStyle(.white.opacity(0.5))
                Text("\(next.title) - \(next.artist)").type(14).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: The editor

/// The player stepping back into a row of styles, once its cover is held.
private struct TutorialEditor: View {
    let task: TutorialTask?
    let hint: CGFloat
    let passed: () -> Void
    @Environment(\.screen) private var screen
    @State private var open = false

    var body: some View {
        let w = screen.size.width, h = screen.size.height, away: CGFloat = open ? 1 : 0
        let scale = mix(1, 0.72, away), up = (0.465 - 0.5) * h * away, rest = h * (0.465 + 0.36)
        ZStack(alignment: .top) {
            Color.black
            card(TutorialPlayer(task: nil, hint: hint, record: true), scale).offset(x: w * scale + 18, y: up)
                .accessibilityElement(children: .ignore).accessibilityHidden(true)
            card(TutorialPlayer(task: task, hint: hint) {
                withAnimation(Motion.spring(0.88, 210)) { open = true }
                passed()
            }, scale).offset(y: up)
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.9), location: 64 / max(h - rest, 65)), .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: h - rest).offset(y: rest + 2).opacity(Double(away)).allowsHitTesting(false)
            header.offset(y: screen.top + 10 - (1 - away) * (screen.top + 70)).opacity(Double(away))
            footer.offset(y: rest + 18 + (1 - away) * 160).opacity(Double(away))
        }
        .foregroundStyle(.white)
        .frame(width: w, height: h, alignment: .top)
    }

    private func card(_ player: TutorialPlayer, _ scale: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: open ? 34 / scale : 0)
        return player.clipShape(shape).overlay { shape.strokeBorder(.white.opacity(open ? 0.16 : 0), lineWidth: 1 / scale).allowsHitTesting(false) }.scaleEffect(scale)
    }

    private var header: some View {
        VStack(spacing: 1) {
            Text("Styles").type(16, .bold)
            Text("Flagship").type(11, .medium).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Ic("arrow_back_ios", 15).offset(x: -0.5).frame(width: 30, height: 30).background(.white.opacity(0.12), in: Circle()) }
        .padding(.horizontal, 22).frame(height: 40)
        .accessibilityHidden(true)
    }

    private var footer: some View {
        VStack(spacing: 18) {
            HStack(spacing: 6) { ForEach(PlayerStyle.columns.indices, id: \.self) { Circle().fill(.white.opacity($0 == 0 ? 1 : 0.32)).frame(width: 5, height: 5) } }
            HStack(spacing: 8) {
                ForEach(["Edit", "Set"], id: \.self) { Text($0).type(14).frame(maxWidth: .infinity).frame(height: 40).background(.white.opacity(0.15), in: Capsule()) }
            }
            .padding(.horizontal, 30)
        }
        .accessibilityHidden(true)
    }
}
