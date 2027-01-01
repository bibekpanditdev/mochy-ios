import SwiftUI

/// The song's name beside the small cover, above the lyrics and the queue.
struct PageHeader: View {
    let track: Track
    let page: PlayerPage
    let video: Bool

    var body: some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 5) {
                Text(track.title).type(18, .bold).lineLimit(1)
                Text(track.artist).type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if page == .queue { LikeButton(track: track) }
        }
        .foregroundStyle(.white)
        .padding(.leading, video ? 36 : 36 + 60 + 18)
        .padding(.trailing, Theme.playerInset)
    }
}

/// The round buttons above the seek bar on the lyrics and the queue.
struct PageButtons: View {
    let track: Track
    let page: PlayerPage
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 7) {
            RoundButton(icon: "chevron.up", label: "More", lit: false) { router.menu = MenuTarget(track: track, fromPlayer: true) }
            if page == .queue {
                RoundButton(icon: "shuffle", label: "Shuffle", lit: player.queue.shuffled) { player.toggleShuffle() }
                RoundButton(icon: player.queue.repeatMode == .one ? "repeat.1" : "repeat", label: repeatLabel,
                            lit: player.queue.repeatMode != .off) { player.cycleRepeat() }
            } else {
                LikeButton(track: track)
            }
        }
    }

    private var repeatLabel: String {
        switch player.queue.repeatMode {
        case .off: "Repeat, off"
        case .all: "Repeat, all songs"
        case .one: "Repeat, this song"
        }
    }
}

struct LyricsPage: View {
    @Binding var controlsHidden: Bool
    let tint: SIMD3<Double>
    let bottom: CGFloat
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set while the user scrolls, so the page stops following the song.
    @State private var browsing = false
    @State private var touches = 0
    /// How far the page has followed the song in all.
    @State private var travelled: CGFloat = 0
    @State private var places = Places()
    private static let top: CGFloat = 74

    /// Where the lines stand, for working out how far the next scroll goes. Nothing on the page depends on it.
    private final class Places {
        var marks: [Int: CGFloat] = [:]
        var scrolled: CGFloat = 0
    }

    var body: some View {
        Group {
            switch player.lyrics.state {
            case .synced(let lines): synced(lines)
            case .plain(let text):
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(text).type(22, .bold, em: -0.03).lineSpacing(9).foregroundStyle(.white)
                        LyricsFooter()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 36).padding(.vertical, 24)
                }
                .contentMargins(.bottom, bottom + 60, for: .scrollContent)
                .scrollIndicators(.hidden)
            case .loading:
                note("Looking for lyrics…")
            case .none:
                note("No lyrics found")
            case .failed:
                VStack(spacing: 14) {
                    note("Lyrics could not be loaded")
                    LightPill(title: "Retry") { player.lyrics.retry() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(touches)|\(player.lyrics.isSynced)|\(player.current?.id ?? "")") {
            // Three and a half quiet seconds: hide the controls and go back to the line being sung.
            guard player.lyrics.isSynced else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            browsing = false
            if player.isPlaying, !UIAccessibility.isVoiceOverRunning { withAnimation(Motion.tabs) { controlsHidden = true } }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(16, .semibold).foregroundStyle(.white.opacity(0.6)).padding(.bottom, bottom * 0.6)
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        let current = player.lyrics.current
        return GeometryReader { geo in ScrollViewReader { proxy in
            // The line being sung always starts this far down, with room for the last one above it.
            let anchor = UnitPoint(x: 0.5, y: Self.top / max(geo.size.height, Self.top))
            let style = LyricStyle(rawValue: Prefs.shared.text(.lyricsStyle)) ?? .motion
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        // Scrolling goes to these marks, because a line's own height would move it.
                        Color.clear.frame(height: 0).id(line.id)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("lyrics")).minY } action: { places.marks[line.id] = $0 }
                        LyricRow(line: line, next: lines.indices.contains(line.id + 1) ? lines[line.id + 1].time : player.duration,
                                 words: player.lyrics.script.words(of: line.id), distance: line.id - (current ?? -1), sharp: browsing, tint: Prefs.shared.on(.softLight) ? tint : nil)
                            .modifier(Trails(row: style == .motion && !reduceMotion ? line.id - (current ?? -1) : 0, travelled: travelled))
                            .onTapGesture {
                                browsing = false
                                touches += 1
                                player.seek(to: line.time)
                            }
                    }
                    LyricsFooter().padding(.horizontal, 36)
                }
                .padding(.top, Self.top).padding(.bottom, 420)
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(name: "lyrics")
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { places.scrolled = $0 }
            }
            .scrollIndicators(.hidden)
            .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { _ in
                if !browsing { browsing = true }
                if controlsHidden { withAnimation(Motion.tabs) { controlsHidden = false } }
            }.onEnded { _ in touches += 1 })
            .simultaneousGesture(TapGesture().onEnded {
                touches += 1
                withAnimation(Motion.tabs) { controlsHidden = false }
            })
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                       .init(color: .black, location: controlsHidden ? 0.72 : 0.42),
                                       .init(color: .clear, location: controlsHidden ? 1 : 0.64)],
                               startPoint: .top, endPoint: .bottom)
            }
            .onAppear { proxy.scrollTo(mark(lines, current), anchor: anchor) }
            .onChange(of: current) { if !browsing { follow(proxy, mark(lines, current), anchor) } }
            .onChange(of: browsing) { if !browsing { follow(proxy, mark(lines, current), anchor) } }
        } }
    }

    /// After a break the line slides up into the place of the dots, so its mark is theirs.
    private func mark(_ lines: [LyricLine], _ line: Int?) -> Int {
        let line = line ?? 0
        return lines.indices.contains(line - 1) && lines[line - 1].text.isEmpty ? line - 1 : line
    }

    private func follow(_ proxy: ScrollViewProxy, _ mark: Int, _ anchor: UnitPoint) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Trailing.scroll) {
            // On a jump to another part of the song all lines go together.
            if let place = places.marks[mark], abs(place - Self.top - places.scrolled) < 700 { travelled += place - Self.top - places.scrolled }
            proxy.scrollTo(mark, anchor: anchor)
        }
    }
}

/// The end of the lyrics: where they come from, and a button for another source. Source: LyricsSourceFooter.kt.
/// Unison asks for this line, with both links, from every app that shows its lyrics.
private struct LyricsFooter: View {
    @Environment(PlayerModel.self) private var player
    @State private var picking = false

    var body: some View {
        if let credit = player.lyrics.credit {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    fact("Source", credit.source, credit.link)
                    Button { Haptic.tap(); picking = true } label: { pill("arrow.up.arrow.down", "Switch", .white.opacity(0.55), .white.opacity(0.08), RoundedRectangle(cornerRadius: 8)) }
                        .buttonStyle(PressBounce(scale: 0.94)).accessibilityIdentifier("lyrics-switch")
                }
                if !credit.by.isEmpty { fact("Submitted by", credit.by, credit.byLink) }
                if let project = LyricsSource(rawValue: credit.source)?.project, let link = URL(string: project) {
                    HStack(spacing: 10) {
                        fact(credit.source, nil, "")
                        Link(destination: link) { pill("star.fill", "Star on GitHub", .white.opacity(0.85), .white.opacity(0.12), Capsule()) }.buttonStyle(PressBounce(scale: 0.94))
                    }
                }
            }
            .padding(.top, 36)
            .sheet(isPresented: $picking) { if let track = player.current { LyricsProviderSheet(track: track) } }
        }
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?, _ link: String) -> some View {
        let text = Text(label).foregroundStyle(.white.opacity(0.55)).fontWeight(.bold) + Text(value.map { " " + $0 } ?? "").foregroundStyle(.white.opacity(0.38)).underline(!link.isEmpty)
        if let url = URL(string: link) { Link(destination: url) { text.type(17, .regular, em: -0.01).lineLimit(1) } } else { text.type(17, .regular, em: -0.01).lineLimit(1) }
    }

    private func pill(_ icon: String, _ text: String, _ ink: Color, _ ground: Color, _ shape: some InsettableShape) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(icon == "star.fill" ? Color(hex: 0xFFD60A) : ink)
            Text(text).type(13, .semibold).foregroundStyle(ink).fixedSize()
        }
        .padding(.horizontal, 10).padding(.vertical, 6).background(ground, in: shape)
    }
}

/// Style 1: the lines below the one being sung hold back when the page scrolls, the further down the longer, and catch up on their own.
private struct Trails: ViewModifier {
    /// Rows below the line being sung. 0 and less go with the page.
    let row: Int
    let travelled: CGFloat

    func body(content: Content) -> some View {
        // The outer offset takes the page's scroll back, the inner one makes the same way at the row's own pace. At rest they cancel out.
        content
            .offset(y: -travelled)
            .animation(row > 0 ? Animation(Trailing(row: row)) : Trailing.scroll, value: travelled)
            .offset(y: travelled)
    }
}

/// The page's scroll as a row behind it makes it: on a spring that chases the page. Source: LyricsStagger.kt.
struct Trailing: CustomAnimation {
    static let seconds = 0.95
    static let scroll = Animation.timingCurve(0.5, 0.45, 0, 1, duration: seconds)
    static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.5, y: 0.45), endControlPoint: UnitPoint(x: 0, y: 1))
    let row: Int

    private static let step = 1.0 / 120
    /// How far each of the nine rows has come, 120 times a second.
    private static let paths: [[Double]] = (1...9).map { row in
        let omega = 1000 / (55 * Double(row)), fall = exp(-omega * step)
        var path = [0.0], page = 0.0, lag = 0.0, speed = 0.0
        while page < 1 || lag > 0.001 {
            let time = Double(path.count) * step
            let now = time < seconds ? curve.value(at: time / seconds) : 1
            lag += now - page
            page = now
            let push = (speed + omega * lag) * step
            lag = (lag + push) * fall
            speed = (speed - omega * push) * fall
            path.append(page - lag)
        }
        return path
    }

    /// 0 at the start, 1 there. Nil once the row has arrived.
    func share(at time: TimeInterval) -> Double? {
        let path = Self.paths[min(max(row, 1), 9) - 1], place = max(time, 0) / Self.step, i = Int(place)
        guard i + 1 < path.count else { return nil }
        return path[i] + (path[i + 1] - path[i]) * (place - Double(i))
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        share(at: time).map { value.scaled(by: $0) }
    }
}

/// Mochy's four ways to light up a line.
enum LyricStyle: String {
    case motion = "Style 1", wave = "Style 2", boring = "Boring", plain = "Plain"
    /// Words rise into place as they are sung.
    var rises: Bool { self == .motion || self == .boring }
    /// With blur and glow.
    var shaded: Bool { self == .motion || self == .wave }
}

/// shortcut: held notes don't swell, use a TextRenderer once the app needs iOS 18 and a source times single words.
struct LyricRow: View {
    let line: LyricLine
    let next: TimeInterval
    let words: [TimedWord]
    /// 0 is the line being sung, 1 the one after it.
    let distance: Int
    let sharp: Bool
    /// Mochy sets waiting lines in soft light. This is what white looks like in it. Nil with Tinted lyrics off.
    let tint: SIMD3<Double>?
    @Environment(PlayerModel.self) private var player
    private var style: LyricStyle { LyricStyle(rawValue: Prefs.shared.text(.lyricsStyle)) ?? .motion }

    var body: some View {
        let style = style, glows = distance == 0 && style.shaded && Prefs.shared.on(.bloom)
        Group {
            if line.text.isEmpty {
                // A short gap needs no dots.
                if next - line.time >= 4 { InterludeDots(line: line, next: next, active: distance == 0) } else { Color.clear.frame(height: 0) }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Group {
                        if distance == 0 {
                            TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { _ in lit(at: player.now, rises: style.rises) }
                        } else {
                            Text(line.text).foregroundStyle(tint.map { Color($0) } ?? .white)
                        }
                    }
                    .type(32, .bold, em: -0.045)
                    .lineSpacing(1)
                    .shadow(color: .white.opacity(glows ? 0.3 : 0), radius: 9)
                    if let under = line.under { Text(under).type(17, .semibold, em: -0.03).opacity(0.72) }
                }
                .padding(.vertical, 16)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(opacity)
        .scaleEffect(scale, anchor: .leading)
        .softBlur(sharp || !style.shaded ? 0 : [0, 1.2, 2.7][min(abs(distance), 2)])
        .padding(.horizontal, 36)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.42), value: distance)
        .animation(.easeInOut(duration: 0.3), value: sharp)
        .accessibilityAddTraits(distance == 0 ? [.isButton, .isSelected] : .isButton)
        .accessibilityHidden(line.text.isEmpty)
    }

    private func lit(at time: TimeInterval, rises: Bool) -> Text {
        words.enumerated().reduce(Text("")) { text, item in
            let sung = item.element.sung(time)
            let low: CGFloat = rises ? 3 * (1 - smoothstep(0, 1, CGFloat(sung))) : 0
            return text + Text(item.offset == 0 ? "" : " ") + letters(item.element.text, sung).baselineOffset(-low)
        }
    }

    /// The light runs through the word letter by letter. In scripts that join their letters, such as Arabic and Hindi, the word lights up as one.
    private func letters(_ word: String, _ sung: Double) -> Text {
        let joined = word.unicodeScalars.contains { (0x0590...0x1FFF).contains($0.value) }
        guard sung > 0, sung < 1, !joined else { return Text(word).foregroundStyle(ink(sung)) }
        let edge = sung * Double(word.count + 2)
        return word.enumerated().reduce(Text("")) { text, letter in
            let light = min(max((edge - Double(letter.offset)) / 2, 0), 1)
            return text + Text(String(letter.element)).foregroundStyle(ink(light))
        }
    }

    /// Words still to come are the tint with a little white in it.
    private func ink(_ sung: Double) -> Color {
        guard let tint else { return .white.opacity(0.36 + 0.64 * sung) }
        let light = 0.22 + 0.78 * sung
        let ink: SIMD3<Double> = tint + (SIMD3<Double>(repeating: 1) - tint) * light
        return Color(ink)
    }

    private var opacity: Double { distance == 0 ? 1 : distance == 1 ? 0.6 : distance < 0 ? 0.29 : 0.46 }
    private var scale: CGFloat { distance == 0 ? 1.06 : distance == 1 ? 0.98 : distance < 0 ? 0.93 : 0.95 }
}

/// Three dots that fill up during a break in the singing.
struct InterludeDots: View {
    let line: LyricLine
    let next: TimeInterval
    let active: Bool
    /// Poster has bigger ones.
    var size: CGFloat = 12
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: size * 0.58) {
            ForEach(0..<3, id: \.self) { i in
                Circle().frame(width: size, height: size).opacity(fill(i)).offset(y: bob(i))
            }
        }
        .opacity(active ? 1 : 0)
        .frame(height: active ? 56 : 0)
    }

    private func fill(_ dot: Int) -> Double {
        let done = (player.time - line.time) / max((next - line.time) * 0.88, 0.1)
        return 0.3 + 0.7 * min(max(done * 3 - Double(dot), 0), 1)
    }

    private func bob(_ dot: Int) -> CGFloat {
        guard active, !reduceMotion else { return 0 }
        return CGFloat(1.8 * sin(player.time / 2.6 * 2 * Double.pi + Double(dot) * 0.9))
    }
}

struct QueuePage: View {
    @Binding var controlsHidden: Bool
    let bottom: CGFloat
    @Environment(PlayerModel.self) private var player
    @Environment(SearchModel.self) private var search
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 0) {
            if Prefs.shared.on(.queueMoods), search.online, (!player.radioChips.isEmpty || YouTubeMusic.allowed || Audius.allowed) { moods }
            list
        }
    }

    /// Live YouTube Music Up Next mood/discovery chips (`All`, `Popular`, `Discover`, `Deep cuts`, `Romance`, `Chill`, `Workout`, etc.),
    /// falling back to YouTube Music / Audius mood pills when no radio chips are active yet. Source: QueueScreen.kt.
    private var moods: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !player.radioChips.isEmpty {
                    ForEach(player.radioChips) { chip in
                        let on = player.activeChip == chip.title || (player.activeChip == nil && chip.selected)
                        Button { Haptic.tick(); Task { await chooseChip(chip) } } label: {
                            Text(chip.title).type(12.5, on ? .bold : .semibold, em: -0.016).foregroundStyle(on ? Color.black : Color.white.opacity(0.88)).lineLimit(1)
                                .padding(.horizontal, 13).frame(height: 30)
                                .background(on ? Color.white : Color.white.opacity(0.14), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressBounce(scale: 0.95)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                } else {
                    ForEach(Audius.moods, id: \.name) { mood in
                        let on = player.queue.title == mood.name
                        Button { Haptic.tick(); Task { await choose(mood.name, mood.word) } } label: {
                            Text(mood.name).type(12.5, on ? .bold : .semibold, em: -0.016).foregroundStyle(on ? Color.black : Color.white.opacity(0.88)).lineLimit(1)
                                .padding(.horizontal, 13).frame(height: 30)
                                .background(on ? Color.white : Color.white.opacity(0.14), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressBounce(scale: 0.95)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .contentMargins(.horizontal, 36, for: .scrollContent)
        .scrollIndicators(.hidden)
        .frame(height: 30).padding(.bottom, 8)
        .disabled(choosing || player.radioLoading).opacity(choosing || player.radioLoading ? 0.5 : 1)
    }

    private func chooseChip(_ chip: YouTubeMusic.QueueChip) async {
        choosing = true
        defer { choosing = false }
        await player.applyQueueChip(chip)
    }

    private func choose(_ name: String, _ word: String) async {
        choosing = true
        defer { choosing = false }
        do {
            let playing = player.current?.id
            var songs: [Track] = []
            if YouTubeMusic.allowed, let yt = try? await YouTubeMusic.moodSongs(name), !yt.isEmpty {
                songs = yt.filter { $0.id != playing }
            }
            if songs.isEmpty, Audius.allowed {
                songs = try await Audius.songs(mood: word).filter { $0.id != playing }.shuffled()
            }
            guard !songs.isEmpty else { player.notice = "No songs for this mood"; return }
            player.editQueue { $0.followPreservingManual(with: songs, title: name) }
        } catch { player.notice = error.localizedDescription }
    }

    private var list: some View {
        let queue = player.queue
        let manual = queue.upcoming.prefix { $0.manual }
        return List {
            if !queue.history.isEmpty {
                header("History") {
                    Button("Clear") { player.editQueue { $0.clearHistory() } }
                        .type(13, .semibold, em: -0.02)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(.white.opacity(0.12), in: Capsule())
                        .buttonStyle(.plain)
                }
                ForEach(Array(queue.history)) { item in
                    row(item).opacity(0.6)
                        .swipeActions(edge: .trailing) { removeButton(item) }
                }
            }
            if let current = queue.current {
                header("Now Playing") {}
                row(current, playing: true)
            }
            if queue.upcoming.isEmpty {
                header("Continue Playing") {}
                if player.radioLoading {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white.opacity(0.65)).scaleEffect(0.85)
                        Text("Finding related songs…").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                    }
                    .queueRow()
                } else {
                    Text("The queue is empty").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45))
                        .queueRow()
                }
            } else {
                header(manual.isEmpty ? "Continue Playing" : "Next in queue", subtitle: manual.isEmpty ? from : nil) {}
                ForEach(Array(queue.upcoming)) { item in
                    row(item, handle: true)
                        .swipeActions(edge: .trailing) { removeButton(item) }
                        .swipeActions(edge: .leading) {
                            Button { player.editQueue { $0.playNext(id: item.id) } } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
                                .tint(.indigo)
                        }
                }
                .onMove { from, to in player.editQueue { $0.moveUpcoming(from: from, to: to) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.bottom, bottom + 40, for: .scrollContent)
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                   .init(color: .black, location: controlsHidden ? 0.86 : 0.48),
                                   .init(color: .clear, location: controlsHidden ? 1 : 0.64)],
                           startPoint: .top, endPoint: .bottom)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            let down = value.translation.height < 0
            if down != controlsHidden { withAnimation(Motion.tabs) { controlsHidden = down } }
        })
    }

    private var from: String? { player.queue.title.isEmpty ? nil : "Queue from \(player.queue.title)" }

    private func removeButton(_ item: QueueItem) -> some View {
        Button(role: .destructive) { player.editQueue { $0.remove(id: item.id) } } label: { Label("Remove", systemImage: "minus.circle") }
    }

    private func header(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).type(17, .bold)
                if let subtitle {
                    Text(subtitle).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .foregroundStyle(.white)
        .padding(.top, 16).padding(.bottom, 8)
        .queueRow()
    }

    private func row(_ item: QueueItem, playing: Bool = false, handle: Bool = false) -> some View {
        Button { playing ? player.toggle() : player.jump(to: item) } label: {
            HStack(spacing: 12) {
                CoverImage(item.track.cover)
                    .overlay { if playing { PlayingBars(playing: player.isPlaying) } }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner(8)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.track.title).type(15, .semibold, em: -0.03).lineLimit(1)
                    Text(item.track.artist).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if handle {
                    Image(systemName: "line.3.horizontal").font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5)).frame(width: 34, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            if playing { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.07)).padding(.horizontal, -26) }
        }
        .queueRow()
    }
}

private extension View {
    func queueRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 36, bottom: 0, trailing: 32))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
