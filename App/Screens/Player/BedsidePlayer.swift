import SwiftUI

/// The clock's parts, as Mochy writes them.
private struct BedsideTime {
    let date: Date
    var hours: String { String(format: "%02d", Calendar.current.component(.hour, from: date)) }
    var minutes: String { String(format: "%02d", Calendar.current.component(.minute, from: date)) }
    var hourTurn: Double { Double(Calendar.current.component(.hour, from: date) % 12) * 30 + minuteTurn / 12 }
    var minuteTurn: Double { Double(Calendar.current.component(.minute, from: date)) * 6 }
    var short: String { date.formatted(.dateTime.day().weekday(.abbreviated)).lowercased() }
    var long: String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
}

private struct Digits: View {
    let text: String
    let size: CGFloat
    var soft = false
    var body: some View {
        Text(text).font(.custom(Inter.extrabold.rawValue, fixedSize: size)).tracking(size * -0.04).monospacedDigit()
            .foregroundStyle(.white.opacity(soft ? 0.55 : 1))
            .contentTransition(.numericText())
            .animation(Motion.spring(0.85, 260), value: text)
            .lineLimit(1).fixedSize()
            // Large digits stand close together.
            .frame(height: size * 0.86)
    }
}

/// An analog clock. The ring has 60 equal marks, the other one longer marks for the hours.
private struct Dial: View {
    let time: BedsideTime
    var ring = false
    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2, m = CGPoint(x: size.width / 2, y: size.height / 2)
            for i in 0..<60 {
                let hour = !ring && i % 5 == 0
                let inner: CGFloat = ring ? 0.86 : hour ? 0.84 : 0.92
                let width: CGFloat = ring ? 0.03 : hour ? 0.022 : 0.01
                let turn = Double(i) * 6 - 90
                hand(c, m.around(r * inner, turn), m.around(r * 0.98, turn), r * width, .white.opacity(hour ? 1 : ring ? 0.55 : 0.35))
            }
            hand(c, m, m.around(r * 0.48, time.hourTurn - 90), r * (ring ? 0.075 : 0.055), .white)
            hand(c, m, m.around(r * 0.74, time.minuteTurn - 90), r * (ring ? 0.06 : 0.032), .white)
        }
        .accessibilityHidden(true)
    }

    private func hand(_ c: GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ color: Color) {
        c.stroke(Path { $0.move(to: from); $0.addLine(to: to) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

private struct BedsideBars: View {
    let visible: Bool
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bars = BarLevels()

    var body: some View {
        GeometryReader { geo in
            let count = min(max(Int((geo.size.width + 7) / 15), 4), 24)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !visible || !player.isPlaying)) { now in
                let levels = bars.step(to: now.date, count: count, track: player.current, time: player.now, playing: player.isPlaying && !reduceMotion, stream: player.stream.tap)
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(levels.indices, id: \.self) { i in Capsule().frame(width: 8, height: 8 + (geo.size.height - 8) * levels[i]) }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Small dots at the side, for pages that lie below each other.
private struct SideDots: View {
    let count: Int
    let at: Int
    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in Circle().fill(.white.opacity(i == at ? 1 : 0.32)).frame(width: 5, height: 5) }
        }
        .animation(.easeInOut(duration: 0.2), value: at)
        .accessibilityHidden(true)
    }
}

/// Pages below each other, one at a time.
private struct Pages<Content: View>: View {
    let axis: Axis
    let count: Int
    @Binding var at: Int
    @ViewBuilder let page: (Int) -> Content

    var body: some View {
        GeometryReader { geo in
            ScrollView(axis == .vertical ? .vertical : .horizontal) {
                let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    ForEach(0..<count, id: \.self) { i in page(i).frame(width: geo.size.width, height: geo.size.height).clipped().id(i) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: Binding(get: { at }, set: { at = $0 ?? at }))
        }
    }
}

/// The song on a tile: small cover, words, line and buttons. Source: BedsideMusicTile.kt.
private struct BedsideSong: View {
    let track: Track
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library
    @State private var held: Double?

    var body: some View {
        let part = held ?? Double(player.played)
        VStack(spacing: 12) {
            HStack(spacing: 11) {
                CoverImage(track.cover).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).type(20, .bold).lineLimit(1)
                    Text(track.artist).type(13, .medium, em: -0.03).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                let liked = library.isLiked(track.id)
                Button { Haptic.tap(); library.toggleLike(track) } label: {
                    Image(liked ? "heartFill" : "heart").resizable().scaledToFit().frame(width: 22, height: 22).frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(liked ? "Unlike" : "Like")
            }
            VStack(spacing: 5) {
                HStack {
                    Text((part * player.duration).clock)
                    Spacer()
                    Text(player.duration.clock)
                }
                .type(12, .semibold, em: 0).monospacedDigit()
                MochySlider(value: Binding(get: { part }, set: { held = $0 }), range: 0...1, height: 4) { if let held { player.seek(to: held * player.duration) }; held = nil }
                    .accessibilityLabel("Position")
            }
            HStack(spacing: 36) {
                Button { Haptic.tap(); player.previous() } label: { SkipGlyph(unit: 0.17, trigger: 0).scaleEffect(x: -1).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Previous song")
                Button { Haptic.tap(); player.toggle() } label: { PlayPauseGlyph(playing: player.isPlaying, height: 24).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                Button { Haptic.tap(); player.next() } label: { SkipGlyph(unit: 0.17, trigger: 0).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Next song")
            }
        }
        .buttonStyle(PressBounce(scale: 0.85))
        .foregroundStyle(.white)
    }
}

/// The nightstand as two tiles: the music above, lyrics or a clock below, each with pages of its own. Source: BedsideTilesStyle.kt.
struct BedsideTiles: View {
    let track: Track
    let visible: Bool
    @Environment(\.screen) private var screen
    @AppStorage("bedsideMusic") private var music = 0
    @AppStorage("bedsideInfo") private var info = 1

    var body: some View {
        let half = screen.size.height / 2
        VStack(spacing: 0) {
            Pages(axis: .vertical, count: 2, at: $music) { page in
                if page == 0 {
                    // The cover itself is PlayerSheet's, right behind this page.
                    BedsideSong(track: track).padding(.horizontal, 22).padding(.bottom, 14)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .background(LinearGradient(stops: [.init(color: .black.opacity(0.15), location: 0), .init(color: .black.opacity(0.2), location: 0.5), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom))
                } else {
                    BedsideSong(track: track).padding(20)
                        .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 26))
                        .padding(.horizontal, 20).padding(.top, screen.top)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black)
                }
            }
            .overlay(alignment: .trailing) { SideDots(count: 2, at: music).padding(.trailing, 8) }
            .frame(height: half)
            TimelineView(.everyMinute) { now in
                Pages(axis: .vertical, count: 5, at: $info) { page in
                    face(page, BedsideTime(date: now.date), CGSize(width: screen.size.width, height: half))
                }
            }
            .overlay(alignment: .trailing) { SideDots(count: 5, at: info).padding(.trailing, 8) }
            .frame(height: half)
            .background(.black)
        }
        .overlay(alignment: .topTrailing) { BedsideMore(track: track) }
    }

    @ViewBuilder private func face(_ page: Int, _ time: BedsideTime, _ size: CGSize) -> some View {
        let small = min(size.height * 0.17, size.width * 0.15)
        switch page {
        case 0: BedsideLyrics(track: track)
        case 1:
            let line = min(size.height * 0.3, size.width * 0.36)
            VStack(spacing: 0) {
                Text(time.short).type(line * 0.17, .bold, em: -0.02).foregroundStyle(.white).padding(.bottom, line * 0.1)
                Digits(text: time.hours, size: line)
                Digits(text: time.minutes, size: line)
            }
            .accessibilityElement(children: .combine)
        case 2: Dial(time: time, ring: true).frame(width: min(size.height * 0.76, size.width * 0.72), height: min(size.height * 0.76, size.width * 0.72))
        default:
            VStack {
                Group {
                    if page == 3 { Digits(text: time.hours + ":" + time.minutes, size: small) } else { Dial(time: time, ring: true).frame(width: small * 1.6, height: small * 1.6) }
                }
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 34).padding(.top, 30)
                Spacer()
                BedsideBars(visible: visible && info == page).frame(height: size.height * 0.4).padding(.horizontal, 24).padding(.bottom, screen.bottom)
            }
        }
    }
}

private struct BedsideMore: View {
    let track: Track
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    var body: some View {
        Button { Haptic.tap(); router.menu = MenuTarget(track: track, fromPlayer: true) } label: {
            Ic("more_horiz", 18).foregroundStyle(.white).frame(width: 34, height: 34).background(.black.opacity(0.35), in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.86))
        .padding(.trailing, 11).padding(.top, screen.top - 4)
        .accessibilityLabel("More")
        .accessibilityIdentifier("player-menu")
    }
}

/// The line being sung and the ones around it.
private struct BedsideLyrics: View {
    let track: Track
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if case .synced(let lines) = player.lyrics.state {
            let at = player.lyrics.current.flatMap { id in lines.firstIndex { $0.id == id } } ?? 0
            VStack(alignment: .leading, spacing: 14) {
                ForEach(lines[max(at - 1, 0)..<min(at + 4, lines.count)]) { line in
                    Text(line.text.isEmpty ? "♪" : line.text).type(24, .bold)
                        .foregroundStyle(.white.opacity(line.id == lines[at].id ? 1 : 0.35))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.leading, 22).padding(.trailing, 34)
            .animation(Motion.spring(0.9, 160), value: at)
        } else {
            Text("No lyrics for this song").type(16, .semibold).foregroundStyle(.white.opacity(0.55))
        }
    }
}

/// A big quiet clock. Swipe sideways for another face, up for the song. Source: BedsideClock.kt.
struct BigClock: View {
    let track: Track
    @Environment(\.screen) private var screen
    @AppStorage("bedsideFace") private var face = 0
    @State private var page = 0

    var body: some View {
        Pages(axis: .vertical, count: 2, at: $page) { page in
            if page == 0 {
                TimelineView(.everyMinute) { now in
                    Pages(axis: .horizontal, count: 4, at: $face) { drawing($0, BedsideTime(date: now.date)) }
                }
            } else {
                VStack(spacing: 28) {
                    CoverImage(track.cover, large: true).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 22))
                    BedsideSong(track: track)
                }
                .padding(.horizontal, 30)
            }
        }
        .background(.black)
        .overlay(alignment: .trailing) { SideDots(count: 2, at: page).padding(.trailing, 8) }
        .overlay(alignment: .topTrailing) { BedsideMore(track: track) }
    }

    @ViewBuilder private func drawing(_ face: Int, _ time: BedsideTime) -> some View {
        let w = screen.size.width, h = screen.size.height
        switch face {
        case 0:
            VStack(spacing: w * 0.02) {
                Text(time.long).type(w * 0.045, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                Digits(text: time.hours + ":" + time.minutes, size: w / 3.1)
            }
        case 1:
            let line = min(w * 0.5, h * 0.3)
            VStack(spacing: 0) {
                Digits(text: time.hours, size: line)
                Digits(text: time.minutes, size: line, soft: true)
                Text(time.long).type(line * 0.12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)).padding(.top, line * 0.12)
            }
        case 2:
            VStack(spacing: w * 0.08) {
                Dial(time: time).frame(width: w * 0.78, height: w * 0.78)
                Text(time.long).type(w * 0.055, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
            }
        default:
            VStack(spacing: w * 0.02) {
                Text(time.long).type(w * 0.045, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                CoverImage(track.cover, large: true).frame(width: w, height: w / 2.75)
                    .mask { Digits(text: time.hours + ":" + time.minutes, size: w / 2.9) }
            }
        }
    }
}
