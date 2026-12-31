import SwiftUI

/// Where Poster's disc and the seek bar around it sit. The circle swings in from the top left corner. Source: CoverRing.kt.
struct Ring {
    let width: CGFloat
    var center: CGPoint { CGPoint(x: 0.13 * width, y: 0.06 * width) }
    var radius: CGFloat { 1.14 * width }

    /// `out` is 0 while the bar is a thin line on the cover, 1 when it stands outside the rim.
    func barRadius(_ out: CGFloat) -> CGFloat { radius + mix(-15, 22, out) }

    /// The angle where a circle of radius `r` crosses `x`, on its lower side.
    func angle(x: CGFloat, r: CGFloat) -> CGFloat {
        let dx = min(max(x - center.x, -r * 0.999), r * 0.999)
        return atan2((r * r - dx * dx).squareRoot(), dx)
    }

    /// The bar's two ends: the start of the song on the left, its end on the right.
    func ends(_ out: CGFloat) -> (start: CGFloat, end: CGFloat) {
        let r = barRadius(out)
        return (angle(x: mix(26, 64, out), r: r), angle(x: width - mix(26, 52, out), r: r))
    }

    func point(_ angle: CGFloat, _ r: CGFloat) -> CGPoint {
        CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
    }

    func arc(from: CGFloat, to: CGFloat, r: CGFloat) -> Path {
        Path { path in
            path.move(to: point(from, r))
            for i in 1...64 { path.addLine(to: point(mix(from, to, CGFloat(i) / 64), r)) }
        }
    }

    /// How far along the bar a finger is, 0 to 1.
    func fraction(at finger: CGPoint) -> CGFloat {
        let (start, end) = ends(1)
        let angle = atan2(finger.y - center.y, finger.x - center.x)
        return min(max((angle - start) / (end - start), 0), 1)
    }

    /// How much of a move runs along the rim rather than across it, 0 to 1.
    func along(_ finger: CGPoint, _ move: CGSize) -> CGFloat {
        let x = finger.x - center.x, y = finger.y - center.y
        let across = (move.width * x + move.height * y) / max(hypot(x, y) * hypot(move.width, move.height), 1)
        return max(1 - across * across, 0).squareRoot()
    }
}

/// The cover's shape: `round` goes from 0, the whole picture, to 1, the great circle.
struct Disc: Shape {
    var round: CGFloat
    var animatableData: CGFloat {
        get { round }
        set { round = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let center = Ring(width: rect.width).center
        // 1.6 widths reach past every corner.
        let r = rect.width * mix(1.6, 1.14, round)
        return Path(ellipseIn: CGRect(x: rect.minX + center.x - r, y: rect.minY + center.y - r, width: 2 * r, height: 2 * r))
    }
}

/// The part of the rim that takes a finger.
private struct RingBand: Shape {
    let ring: Ring
    func path(in rect: CGRect) -> Path {
        let (start, end) = ring.ends(0)
        return ring.arc(from: start, to: end, r: ring.radius + 2).strokedPath(StrokeStyle(lineWidth: 96))
    }
}

/// The seek bar on the rim of the disc and the sound bars around it. Touch the bar and it moves out and grows.
struct PosterRing: View {
    @Binding var out: CGFloat
    @Binding var seeking: Bool
    let visible: Bool
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var held: CGFloat?
    @State private var touching = false
    /// This touch went across the bar, so it belongs to the player's own swipes.
    @State private var declined = false
    @State private var resting = true
    @State private var bars = BarLevels()
    @State private var retreat: Task<Void, Never>?

    var body: some View {
        let ring = Ring(width: screen.size.width)
        let length = max(player.duration, 0)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: resting || !visible)) { context in
            let at = held.map { TimeInterval($0) * length } ?? player.now
            RingDrawing(ring: ring, out: out, fraction: length > 0 ? CGFloat(min(max(at / length, 0), 1)) : 0,
                        at: at.clock, length: length.clock,
                        levels: bars.step(to: context.date, count: RingDrawing.count(ring), track: player.current, time: at,
                                          playing: player.isPlaying && visible && !reduceMotion, stream: player.stream.tap))
        }
        .contentShape(RingBand(ring: ring))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard length > 0, !declined else { return }
                if !touching {
                    touching = true
                    move(out: true)
                }
                if held == nil {
                    guard hypot(value.translation.width, value.translation.height) >= 8 else { return }
                    guard ring.along(value.location, value.translation) >= 0.55 else {
                        declined = true
                        return
                    }
                    seeking = true
                    Haptic.tick()
                }
                let new = ring.fraction(at: value.location)
                // A tick every ten seconds of the song.
                if let held, Int(TimeInterval(held) * length / 10) != Int(TimeInterval(new) * length / 10) { Haptic.tick() }
                held = new
            }
            .onEnded { _ in
                if let held { player.seek(to: TimeInterval(held) * length) }
                held = nil
                seeking = false
                touching = false
                declined = false
                peek(1.4)
            })
        .task(id: player.isPlaying) {
            // After a pause the bars need a moment to sink.
            if player.isPlaying { resting = false } else {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { resting = true }
            }
        }
        .onChange(of: "\(player.isPlaying) \(player.current?.id ?? "") \(visible)") {
            if player.isPlaying, visible, !touching { peek(3) }
        }
        .accessibilityHidden(true)
        .overlay(alignment: .top) {
            // VoiceOver gets a band along the rim. The drawing fills the screen and would cover the buttons.
            Color.clear.frame(height: 96).padding(.top, ring.center.y + ring.radius - 48)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Position")
                .accessibilityValue("\(player.time.clock) of \(length.clock)")
                .accessibilityAdjustableAction { direction in
                    player.seek(to: player.time + (direction == .increment ? 10 : -10))
                }
                .accessibilityIdentifier("seek-bar")
        }
    }

    private func move(out open: Bool) {
        retreat?.cancel()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : open ? Motion.spring(0.7, 340) : Motion.spring(0.9, 170)) { out = open ? 1 : 0 }
    }

    /// Shows the full bar for a while.
    private func peek(_ seconds: Double) {
        move(out: true)
        retreat = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { move(out: false) }
        }
    }
}

private struct RingDrawing: View, Animatable {
    let ring: Ring
    var out: CGFloat
    let fraction: CGFloat
    let at: String
    let length: String
    let levels: [CGFloat]

    var animatableData: CGFloat {
        get { out }
        set { out = newValue }
    }

    private static func span(_ ring: Ring) -> (start: CGFloat, end: CGFloat) {
        (ring.angle(x: 14, r: ring.radius), ring.angle(x: ring.width - 10, r: ring.radius))
    }

    /// One bar every 21 points of rim.
    static func count(_ ring: Ring) -> Int {
        let (start, end) = span(ring)
        return min(max(Int(ring.radius * abs(start - end) / 21), 12), 40)
    }

    var body: some View {
        Canvas { context, _ in
            let (first, last) = Self.span(ring)
            var strokes = Path()
            for (i, level) in levels.enumerated() {
                let t = CGFloat(i) / CGFloat(max(levels.count - 1, 1))
                let angle = mix(first, last, t)
                let inner = ring.radius + 13 + 34 * out
                // The left bars stand over the words, so they stay a little shorter.
                let taper = 0.65 + 0.35 * min(t, 0.3) / 0.3
                strokes.move(to: ring.point(angle, inner))
                strokes.addLine(to: ring.point(angle, inner + 4 + 46 * level * taper))
            }
            context.stroke(strokes, with: .color(.white.opacity(0.55 - 0.275 * Double(out))), style: StrokeStyle(lineWidth: 5, lineCap: .round))

            let r = ring.barRadius(out)
            let (start, end) = ring.ends(out)
            let ink = mix(0.3, 1, min(max(out, 0), 1))
            let line = StrokeStyle(lineWidth: mix(3, 7, out), lineCap: .round)
            context.stroke(ring.arc(from: start, to: end, r: r), with: .color(.white.opacity(0.38 * ink)), style: line)
            context.stroke(ring.arc(from: start, to: mix(start, end, max(fraction, 0.0005)), r: r), with: .color(.white.opacity(0.96 * ink)), style: line)

            let shown = min(max((out - 0.3) / 0.7, 0), 1)
            guard shown > 0 else { return }
            label(at, beside: start, away: 1, r: r, shown: shown, in: context)
            label(length, beside: end, away: -1, r: r, shown: shown, in: context)
        }
    }

    /// A time just past one end of the bar, turned along the rim.
    private func label(_ text: String, beside end: CGFloat, away: CGFloat, r: CGFloat, shown: CGFloat, in context: GraphicsContext) {
        let label = context.resolve(Text(text).font(.custom(Inter.semibold.rawValue, fixedSize: 12)).foregroundStyle(.white))
        let gap = label.measure(in: CGSize(width: 200, height: 40)).width / 2 + 8 + 10 * (1 - shown)
        let angle = end + away * gap / r
        let place = ring.point(angle, r)
        var turned = context
        turned.opacity = shown
        turned.translateBy(x: place.x, y: place.y)
        turned.rotate(by: .radians(angle - .pi / 2))
        turned.scaleBy(x: 0.86 + 0.14 * shown, y: 0.86 + 0.14 * shown)
        turned.draw(label, at: .zero)
    }
}
