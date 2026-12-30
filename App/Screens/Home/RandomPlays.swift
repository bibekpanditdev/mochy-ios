import SwiftUI

/// The reel of the "Random plays" card. It lives above the carousel's pages, so a roll outlives its page.
/// Numbers here and below: HeroCarousel.kt.
@MainActor @Observable
final class Reel {
    enum Phase { case idle, rolling, landed }
    private(set) var candidates: [Track] = []
    private(set) var phase = Phase.idle
    private(set) var result: Track?
    /// When the last cover passed the pointer.
    private(set) var ticked = Date.distantPast
    private(set) var won = Date.distantPast
    @ObservationIgnored private var from = 0.0
    @ObservationIgnored private var to = 0.0
    @ObservationIgnored private var began = Date.distantPast
    @ObservationIgnored private var duration = 1.0
    private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.15, y: 0.45), endControlPoint: UnitPoint(x: 0.2, y: 1))

    /// Picks the covers once, and again only while there were too few, so they never change under your eyes.
    func fill(from pool: [Track]) {
        guard phase == .idle, candidates.count < 10, pool.count > candidates.count else { return }
        candidates = Array(pool.shuffled().prefix(10))
    }

    /// How many covers have passed at a moment.
    func position(at date: Date) -> Double {
        let part = min(max(date.timeIntervalSince(began) / duration, 0), 1)
        return from + (to - from) * Self.curve.value(at: part)
    }

    /// How far a cover is from the pointer, counted in covers, the short way round.
    nonisolated static func distance(_ index: Int, at position: Double, of count: Int) -> Double {
        let all = Double(count)
        let far = (Double(index) - position).truncatingRemainder(dividingBy: all)
        return far > all / 2 ? far - all : far < -all / 2 ? far + all : far
    }

    /// Whole turns first, then on to the winner.
    nonisolated static func landing(from start: Int, winner: Int, of count: Int, seconds: Double) -> Int {
        let far = start + count * (2 + Int(seconds / 2.5))
        return far + ((winner - far) % count + count) % count
    }

    func roll(quick: Bool, then play: @escaping (Track) -> Void) {
        guard phase != .rolling, candidates.count > 1 else { return }
        let start = Int(position(at: .now).rounded()), winner = Int.random(in: candidates.indices)
        duration = quick ? 0.1 : .random(in: 3.5...9)
        from = Double(start)
        to = Double(Self.landing(from: start, winner: winner, of: candidates.count, seconds: duration))
        began = .now
        phase = .rolling
        Task {
            var last = start
            while Date.now.timeIntervalSince(began) < duration {
                try? await Task.sleep(for: .milliseconds(16))
                let now = Int(position(at: .now).rounded())
                guard now != last else { continue }
                last = now
                if Date.now.timeIntervalSince(ticked) > 0.045 { Haptic.tick() }
                ticked = .now
            }
            result = candidates[winner]
            phase = .landed
            won = .now
            Haptic.tap()
            play(candidates[winner])
        }
    }
}

struct RandomPlays: View {
    let reel: Reel
    /// Only the page in front keeps moving.
    let moving: Bool
    let roll: () -> Void
    @State private var colors: [String: CoverColors] = [:]

    var body: some View {
        let rolling = reel.phase == .rolling
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: rolling ? nil : 1.0 / 30, paused: !moving && !rolling)) { context in
                scene(geo.size, context.date)
            }
        }
        .task(id: reel.candidates.map(\.id)) {
            for song in reel.candidates where colors[song.id] == nil { colors[song.id] = await Artwork.colors(song.cover) }
        }
    }

    private func scene(_ size: CGSize, _ date: Date) -> some View {
        let unit = size.height / 527, focus = 221 * unit
        let at = reel.position(at: date)
        let middle = CGPoint(x: size.width + 28 * unit - focus / 2, y: 230.5 * unit)
        return ZStack(alignment: .topLeading) {
            wash(at, date, size, middle, focus)
            covers(at, date, middle, unit)
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .black.opacity(0.26), location: 0.18),
                                   .init(color: .clear, location: 0.44), .init(color: .clear, location: 0.56),
                                   .init(color: .black.opacity(0.5), location: 0.78), .init(color: .black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            pointer(date, unit)
            Color.clear.frame(width: focus, height: focus).contentShape(Rectangle())
                .onTapGesture(perform: roll)
                .position(middle)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    // MARK: Colours

    /// The colours of the two covers next to the pointer, one fading into the other.
    private func wash(_ at: Double, _ date: Date, _ size: CGSize, _ middle: CGPoint, _ focus: CGFloat) -> some View {
        let base = Int(at.rounded(.down))
        let time = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
        let glow = UnitPoint(x: middle.x / size.width, y: middle.y / size.height)
        return ZStack {
            layer(tint(base), time, glow, focus)
            layer(tint(base + 1), time, glow, focus).opacity(at - Double(base))
        }
    }

    private func tint(_ place: Int) -> CoverColors {
        guard !reel.candidates.isEmpty else { return .fallback }
        return colors[reel.candidates[place % reel.candidates.count].id] ?? .fallback
    }

    private func layer(_ tint: CoverColors, _ time: Double, _ glow: UnitPoint, _ focus: CGFloat) -> some View {
        let sway: Double = 0.12 * sin(time * 0.35), breath: Double = 1.05 + 0.05 * sin(time * 1.4)
        return tint.deep
            .overlay {
                LinearGradient(colors: [tint.light.opacity(0.55), tint.light.opacity(0.22), .clear],
                               startPoint: UnitPoint(x: 0.85 + sway, y: 0), endPoint: UnitPoint(x: 0.15 - sway, y: 1))
            }
            .overlay {
                RadialGradient(stops: [.init(color: tint.light.opacity(0.75), location: 0), .init(color: tint.light.opacity(0.32), location: 0.45),
                                       .init(color: tint.light.opacity(0), location: 1)],
                               center: glow, startRadius: 0, endRadius: focus * CGFloat(breath))
            }
    }

    // MARK: Covers and pointer

    private func covers(_ at: Double, _ date: Date, _ middle: CGPoint, _ unit: CGFloat) -> some View {
        let sinceWin = date.timeIntervalSince(reel.won)
        let bounce: Double = exp(-5 * sinceWin) * cos(17 * sinceWin)
        let pop: Double = sinceWin < 2 ? 1 + 0.1 * bounce : 1
        return ForEach(Array(reel.candidates.enumerated()), id: \.element.id) { index, song in
            let away = Reel.distance(index, at: at, of: reel.candidates.count)
            let near: Double = max(1 - abs(away), 0)
            let slide: Double = away * 207 + 17 * min(max(away, -1), 1)
            let scale: Double = (187 + 34 * near) / 221 * (near > 0.5 ? pop : 1)
            CoverImage(song.cover)
                .frame(width: 221 * unit, height: 221 * unit)
                .clipShape(RoundedRectangle(cornerRadius: 25 * unit))
                .rotation3DEffect(.degrees(min(max(-away * 18, -50), 50)), axis: (x: 1, y: 0, z: 0), perspective: 0.3)
                .scaleEffect(scale, anchor: .trailing)
                .opacity(min(max(2.7 - abs(away), 0), 1))
                .position(x: middle.x, y: middle.y + CGFloat(slide) * unit)
        }
    }

    /// Every cover that passes knocks the pointer back a little.
    private func pointer(_ date: Date, _ unit: CGFloat) -> some View {
        let since = date.timeIntervalSince(reel.ticked)
        let kick: Double = since < 1 ? exp(-12 * since) * cos(27.5 * since) : 0
        return Image("playGlyph").resizable().scaledToFit()
            .foregroundStyle(Color(hex: 0xF0908D))
            .frame(width: 68 * unit, height: 75 * unit)
            .rotationEffect(.degrees(-kick * 9))
            .offset(x: -kick * 7)
            .position(x: 120 * unit, y: 236 * unit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The light pill with a die that tumbles while something is being picked.
struct DiePill: View {
    let title: String
    let spinning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                TimelineView(.animation(paused: !spinning)) { context in
                    let turns = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.62) / 0.62
                    die.rotationEffect(.degrees(spinning ? turns * 360 : 0))
                }
                Text(title).type(16, .bold, em: -0.06).lineLimit(1).fixedSize()
            }
            .foregroundStyle(Theme.pillContent)
            .padding(.leading, 11).padding(.trailing, 13)
            .frame(height: 33)
            .background(Theme.pill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressBounce())
        .disabled(spinning)
        .animation(Motion.spring(0.75, 520), value: title)
    }

    private var die: some View {
        Canvas { context, size in
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4.5), with: .color(.white))
            let spots: [(CGFloat, CGFloat)] = [(0.28, 0.28), (0.72, 0.28), (0.5, 0.5), (0.28, 0.72), (0.72, 0.72)]
            for spot in spots {
                let dot = CGRect(x: size.width * spot.0 - 2.1, y: size.height * spot.1 - 2.1, width: 4.2, height: 4.2)
                context.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0x3C3C3C)))
            }
        }
        .frame(width: 21, height: 21)
        .accessibilityHidden(true)
    }
}
