import SwiftUI

/// Where the record and its arm sit. All lengths are parts of the screen's width. Source: customize/TurntableArm.kt.
struct Turntable {
    let width: CGFloat
    static let art: CGFloat = 0.526
    private static let armLength: CGFloat = 0.876, bend = 27.0, stylus: CGFloat = 0.115

    var center: CGPoint { CGPoint(x: 0.162 * width, y: 0.703 * width) }
    var radius: CGFloat { 0.703 * width }
    var pivot: CGPoint { CGPoint(x: 0.895 * width, y: 0.125 * width) }
    var label: CGRect {
        let r = radius * Self.art
        return CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
    }

    /// The needle stands a little off the arm's own direction, because the head is bent.
    static let needle: Double = {
        let turn = bend * .pi / 180
        return atan2(Double(stylus) * sin(turn), Double(armLength) + Double(stylus) * cos(turn)) * 180 / .pi
    }()

    /// The arm's angle while the needle is `part` of the way from the middle of the record to its rim.
    private static func angle(_ part: Double) -> Double {
        let turn = bend * .pi / 180, length = Double(armLength), tip = Double(stylus)
        let reach = hypot(length + tip * cos(turn), tip * sin(turn))
        let x = 0.162 - 0.895, y = 0.703 - 0.125
        let v = hypot(x, y), r = part * 0.703
        let inner = min(max((reach * reach + v * v - r * r) / (2 * reach * v), -1), 1)
        return (atan2(y, x) - acos(inner)) * 180 / .pi - needle
    }

    static let start = angle(0.94)
    static let end = angle(Double(art) + 0.075)

    static func degrees(at part: Double) -> Double { start + (end - start) * min(max(part, 0), 1) }
    static func part(at degrees: Double) -> Double { min(max((degrees - start) / (end - start), 0), 1) }

    func degrees(of point: CGPoint) -> Double { Double(atan2(point.y - pivot.y, point.x - pivot.x)) * 180 / .pi }
}

/// The black record and the plate the arm stands on. PlayerSheet lays the cover on it as the label.
struct Vinyl: View {
    var body: some View {
        Canvas { c, size in
            let table = Turntable(width: size.width)
            base(c, size.width)
            record(c, table)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func base(_ c: GraphicsContext, _ u: CGFloat) {
        let rect = CGRect(x: 0.785 * u, y: 0.02 * u, width: 0.2 * u, height: 0.38 * u)
        for i in 1...5 {
            let grow = u * 0.007 * CGFloat(i)
            let shade = rect.insetBy(dx: -grow, dy: -grow).offsetBy(dx: u * 0.008, dy: u * 0.018)
            c.fill(Path(roundedRect: shade, cornerRadius: 0.1 * u + grow), with: .color(.black.opacity(0.075)))
        }
        let plate = Path(roundedRect: rect, cornerRadius: 0.1 * u)
        let dark = Gradient(colors: [Color(hex: 0x1A1B1E), Color(hex: 0x0F1012), Color(hex: 0x0A0B0C)])
        c.fill(plate, with: .linearGradient(dark, startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        let edge = Gradient(colors: [.white.opacity(0.11), .white.opacity(0.025), .clear])
        c.stroke(plate, with: .linearGradient(edge, startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.6)), lineWidth: 1)
    }

    private func record(_ c: GraphicsContext, _ table: Turntable) {
        let m = table.center, r = table.radius
        let runOut = Turntable.art + 0.055, rim: CGFloat = 0.972
        func ring(_ part: CGFloat) -> Path {
            let a = part * r
            return Path(ellipseIn: CGRect(x: m.x - a, y: m.y - a, width: 2 * a, height: 2 * a))
        }
        let glow = Gradient(stops: [.init(color: .black.opacity(0.55), location: 0.86), .init(color: .clear, location: 1)])
        let below = CGPoint(x: m.x, y: m.y + r * 0.035)
        c.fill(Path(ellipseIn: CGRect(x: below.x - r * 1.09, y: below.y - r * 1.09, width: r * 2.18, height: r * 2.18)),
               with: .radialGradient(glow, center: below, startRadius: 0, endRadius: r * 1.09))
        c.fill(ring(1), with: .color(Color(hex: 0x09090A)))
        let middle = (runOut + rim) / 2, band = (rim - runOut) * r
        c.stroke(ring(middle), with: Self.sheen(m, 0.2, 5, floor: 0.012), lineWidth: band)
        c.stroke(ring(middle), with: .radialGradient(Self.grooves(runOut, rim), center: m, startRadius: 0, endRadius: r), lineWidth: band)
        let fine = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.14), location: 0.5), .init(color: .clear, location: 1)])
        c.stroke(ring(middle), with: .radialGradient(fine, center: m, startRadius: 0, endRadius: 1.6, options: .repeat), lineWidth: band)
        let gap = max(1.2, r * 0.0045)
        for part: CGFloat in [0.665, 0.745, 0.83, 0.905] {
            c.stroke(ring(part), with: .color(.black.opacity(0.42)), lineWidth: gap)
            c.stroke(ring(part), with: Self.sheen(m, 0.16, 140), lineWidth: gap * 0.55)
        }
        c.stroke(ring((Turntable.art + runOut) / 2), with: Self.sheen(m, 0.06, 90), lineWidth: (runOut - Turntable.art) * r)
        c.stroke(ring(runOut), with: .color(.black.opacity(0.45)), lineWidth: max(1, r * 0.003))
        c.stroke(ring((rim + 1) / 2), with: Self.sheen(m, 0.07, 5), lineWidth: (1 - rim) * r)
        c.stroke(ring(0.991), with: Self.sheen(m, 0.32, 12, floor: 0.04), lineWidth: max(1, r * 0.0035))
    }

    /// Light lying across the record on both sides.
    private static func sheen(_ center: CGPoint, _ peak: Double, _ power: Double, floor: Double = 0) -> GraphicsContext.Shading {
        let stops: [Gradient.Stop] = (0...120).map { i in
            let part = Double(i) / 120
            let light = pow(abs(cos(part * 2 * Double.pi)), power)
            return Gradient.Stop(color: .white.opacity(floor + (peak - floor) * light), location: CGFloat(part))
        }
        return .conicGradient(Gradient(stops: stops), center: center, angle: .zero)
    }

    private static func grooves(_ from: CGFloat, _ to: CGFloat) -> Gradient {
        var stops = [Gradient.Stop(color: .clear, location: 0)]
        for i in 0...90 {
            let n = Double(i)
            let noise = sin(n * 12.9898 + 78.233) * 43758.547
            let fine = noise - noise.rounded(.down)
            let slow = 0.5 + 0.5 * sin(n * 0.23 + 1.7 * sin(n * 0.043))
            let dark = min(0.04 + 0.18 * fine * fine + 0.14 * slow, 0.4)
            stops.append(Gradient.Stop(color: .black.opacity(dark), location: from + (to - from) * CGFloat(i) / 90))
        }
        return Gradient(stops: stops)
    }
}

/// The tonearm, lying along the x axis from its pivot at the middle of the drawing. Source: customize/TurntableArt.kt.
private struct Tonearm: View {
    var body: some View {
        Canvas { c, size in
            var c = c
            let u = size.width / 2
            c.translateBy(x: u, y: size.height / 2)
            Self.draw(&c, u)
        }
    }

    private static let steel = Gradient(stops: [
        .init(color: Color(hex: 0x55585C), location: 0), .init(color: Color(hex: 0x6F7277), location: 0.1), .init(color: Color(hex: 0x8B8E93), location: 0.3),
        .init(color: Color(hex: 0xA3A6AA), location: 0.52), .init(color: Color(hex: 0xBDC0C3), location: 0.66), .init(color: Color(hex: 0xD6D8DB), location: 0.76),
        .init(color: Color(hex: 0xC3C5C8), location: 0.84), .init(color: Color(hex: 0x919498), location: 0.93), .init(color: Color(hex: 0x606368), location: 1)])
    private static let black = Gradient(stops: [
        .init(color: Color(hex: 0x09090A), location: 0), .init(color: Color(hex: 0x161618), location: 0.4), .init(color: Color(hex: 0x26272A), location: 0.68),
        .init(color: Color(hex: 0x3A3B3F), location: 0.8), .init(color: Color(hex: 0x242528), location: 0.9), .init(color: Color(hex: 0x0F0F11), location: 1)])

    private static func draw(_ c: inout GraphicsContext, _ u: CGFloat) {
        tube(c, 0.09 * u, 0.826 * u, 0.0145 * u, steel)
        tube(c, 0.821 * u, 0.88 * u, 0.0175 * u, black)
        tube(c, 0.034 * u, 0.1 * u, 0.0188 * u, black)
        block(c, CGRect(x: -0.052 * u, y: -0.058 * u, width: 0.094 * u, height: 0.146 * u), 0.012 * u, 0.011 * u, (0x2B2C2F, 0x18191B, 0x0C0C0E))
        line(c, CGPoint(x: -0.006 * u, y: -0.046 * u), CGPoint(x: -0.006 * u, y: 0.086 * u), .black.opacity(0.55), 1.4)
        block(c, CGRect(x: -0.1 * u, y: -0.026 * u, width: 0.06 * u, height: 0.084 * u), 0.01 * u, 0.008 * u, (0x303135, 0x1B1C1E, 0x0D0D0F))
        for k in 1...3 {
            let x = (-0.092 + CGFloat(k) * 0.012) * u
            line(c, CGPoint(x: x, y: -0.016 * u), CGPoint(x: x, y: 0.054 * u), .black.opacity(0.35), 1)
        }
        c.translateBy(x: 0.876 * u, y: 0)
        c.rotate(by: .degrees(27))
        let lift = Path { $0.move(to: CGPoint(x: 0.112 * u, y: -0.024 * u)); $0.addLine(to: CGPoint(x: 0.127 * u, y: -0.067 * u)) }
        c.stroke(lift, with: .color(Color(hex: 0x7A7D82)), style: StrokeStyle(lineWidth: 0.0105 * u, lineCap: .round))
        block(c, CGRect(x: -0.014 * u, y: -0.032 * u, width: 0.159 * u, height: 0.064 * u), 0.009 * u, 0.008 * u, (0x34353A, 0x1F2023, 0x111113))
        line(c, CGPoint(x: 0.014 * u, y: -0.022 * u), CGPoint(x: 0.014 * u, y: 0.03 * u), .black.opacity(0.5), 1)
        line(c, CGPoint(x: 0.126 * u, y: 0.008 * u), CGPoint(x: 0.126 * u, y: 0.026 * u), .black.opacity(0.6), 1.6)
    }

    private static func tube(_ c: GraphicsContext, _ from: CGFloat, _ to: CGFloat, _ half: CGFloat, _ colors: Gradient) {
        c.fill(Path(CGRect(x: from, y: -half, width: to - from, height: half * 2)),
               with: .linearGradient(colors, startPoint: CGPoint(x: 0, y: -half), endPoint: CGPoint(x: 0, y: half)))
    }

    private static func block(_ c: GraphicsContext, _ rect: CGRect, _ corner: CGFloat, _ depth: CGFloat, _ colors: (lit: UInt32, shade: UInt32, side: UInt32)) {
        c.fill(Path(roundedRect: rect, cornerRadius: corner), with: .color(Color(hex: colors.side)))
        let face = CGRect(x: rect.minX, y: rect.minY + depth, width: rect.width - depth, height: rect.height - depth)
        let from = CGPoint(x: rect.minX, y: rect.maxY), to = CGPoint(x: rect.maxX, y: rect.minY)
        let path = Path(roundedRect: face, cornerRadius: corner)
        c.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: colors.lit), Color(hex: colors.shade)]), startPoint: from, endPoint: to))
        c.stroke(path, with: .linearGradient(Gradient(colors: [.white.opacity(0.16), .white.opacity(0.03), .clear]), startPoint: from, endPoint: to), lineWidth: 0.6)
    }

    private static func line(_ c: GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ color: Color, _ width: CGFloat) {
        c.stroke(Path { $0.move(to: from); $0.addLine(to: to) }, with: .color(color), lineWidth: width)
    }
}

/// The part of the arm that takes a finger.
private struct ArmBand: Shape {
    let degrees: Double
    func path(in rect: CGRect) -> Path {
        let table = Turntable(width: rect.width)
        let joint = table.pivot.around(0.876 * rect.width, degrees)
        return Path {
            $0.move(to: table.pivot.around(0.12 * rect.width, degrees))
            $0.addLine(to: joint)
            $0.addLine(to: joint.around(0.145 * rect.width, degrees + 27))
        }
        .strokedPath(StrokeStyle(lineWidth: 52, lineCap: .round, lineJoin: .round))
    }
}

/// The time around the record, seen while the arm is held and for a moment when a song starts.
private struct TimeArc: View {
    let width: CGFloat
    let part: Double
    let grown: CGFloat
    let at: String
    let length: String

    var body: some View {
        let table = Turntable(width: width), r: CGFloat = 1.03 * width
        let done: CGFloat = min(grown, max(CGFloat(part), 0.001)), late: CGFloat = (grown - 0.7) / 0.3
        let from = Turntable.start + Turntable.needle, to = Turntable.end + Turntable.needle
        ZStack {
            arc(table, r, from, to).trim(from: 0, to: grown).stroke(.white.opacity(0.32), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            arc(table, r, from, to).trim(from: 0, to: done).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Text(at).position(table.pivot.around(r, from - 3.5))
            Text(length).position(table.pivot.around(r, to + 3.5)).opacity(Double(late.clamped))
        }
        .type(11, .semibold, em: 0).monospacedDigit().foregroundStyle(.white)
    }

    private func arc(_ table: Turntable, _ r: CGFloat, _ from: Double, _ to: Double) -> Path {
        Path { $0.addArc(center: table.pivot, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false) }
    }
}

/// Mochy's Turntable: the cover is the label of a record, and the arm is the seek bar. Source: TurntableControls.kt.
struct TurntablePlayer: View {
    let track: Track
    let metrics: PlayerMetrics
    let visible: Bool
    /// Where in the song the finger has moved the arm to.
    @Binding var held: Double?
    @Binding var seeking: Bool
    let show: (PlayerPage) -> Void
    let openArtist: () -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen
    @State private var grabbed: Double?
    @State private var peek = false
    @State private var grown: CGFloat = 1

    private var part: Double { held ?? (player.duration > 0 ? player.time / player.duration : 0) }

    var body: some View {
        let w = screen.size.width, table = Turntable(width: w), degrees = Turntable.degrees(at: part)
        let lifted: CGFloat = held == nil ? 0 : 1
        let shadeX: CGFloat = w * (0.0066 + 0.0132 * lifted), shadeY: CGFloat = w * (0.0132 + 0.0264 * lifted)
        let at: TimeInterval = part * player.duration, soft: Double = held == nil ? 0.8 : 0.6
        ZStack(alignment: .topLeading) {
            Group {
                Tonearm().colorMultiply(.black).blur(radius: 5).opacity(soft)
                    .offset(x: shadeX, y: shadeY)
                Tonearm().scaleEffect(1 + 0.012 * lifted)
            }
            .frame(width: 2 * w, height: 0.6 * w)
            .rotationEffect(.degrees(degrees))
            .position(table.pivot)
            .animation(held == nil ? Motion.spring(0.9, 120) : nil, value: degrees)
            .animation(.easeOut(duration: 0.18), value: held == nil)
            .allowsHitTesting(false)
            TimeArc(width: w, part: part, grown: held == nil ? grown : 1, at: at.clock, length: player.duration.clock)
                .opacity(peek || held != nil ? 1 : 0)
                .animation(.easeInOut(duration: 0.32), value: peek || held != nil)
                .allowsHitTesting(false)
            Color.clear.contentShape(ArmBand(degrees: degrees)).gesture(arm(table))
            VStack(spacing: 0) {
                PlayerPills(track: track).frame(maxWidth: .infinity, alignment: .trailing).padding(.bottom, 15)
                title
            }
            .padding(.horizontal, 30)
            .padding(.bottom, metrics.deckHeight + 14)
            .frame(maxHeight: .infinity, alignment: .bottom)
            CardDeck(metrics: metrics, page: nil, open: show)
                .frame(height: metrics.deckHeight)
                .frame(maxHeight: .infinity, alignment: .bottom)
            PlayerMenu(track: track, visible: visible, size: 43, inset: metrics.deckHeight + 16, low: true, show: show)
        }
        .frame(width: w, height: screen.size.height)
        .task(id: "\(track.id) \(player.isPlaying) \(visible)") {
            guard player.isPlaying, visible else { peek = false; return }
            grown = 0
            peek = true
            withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.76)) { grown = 1 }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { peek = false }
        }
        .overlay {
            // Everything the arm does, for VoiceOver.
            Color.clear.frame(width: 60, height: 60).allowsHitTesting(false)
                .accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(player.time.clock) of \(player.duration.clock)")
                .accessibilityAdjustableAction { player.seek(to: player.time + ($0 == .increment ? 10 : -10)) }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(track.title).type(27, .bold).lineLimit(1)
                FormatBadge(track: track)
            }
            Button(action: openArtist) { Text(track.artist).type(17, .semibold).foregroundStyle(.white.opacity(0.55)).lineLimit(1) }
                .buttonStyle(PressBounce(scale: 0.97))
                .accessibilityHint("Opens the artist")
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        // The menu's chevron stands here.
        .padding(.leading, 43 + 14)
    }

    private func arm(_ table: Turntable) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard player.duration > 0 else { return }
                let finger = table.degrees(of: value.location)
                if grabbed == nil {
                    Haptic.tap()
                    seeking = true
                    grabbed = Turntable.degrees(at: part) - finger
                }
                let new = Turntable.part(at: finger + (grabbed ?? 0))
                if let held, Int(held * player.duration / 10) != Int(new * player.duration / 10) { Haptic.tick() }
                held = new
            }
            .onEnded { _ in
                if let held { player.seek(to: held * player.duration) }
                grabbed = nil
                held = nil
                seeking = false
            }
    }
}
