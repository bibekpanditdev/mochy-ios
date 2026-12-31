import AVFoundation
import SwiftUI

/// What the effects do, drawn while the song plays. Source: ui/screens/audiolab/AudioFxPictures.kt.
struct StageArt: View {
    /// Where Mochy's singers and speakers stand: left to right, up, toward you.
    private static let balls: [(x: Double, y: Double, z: Double, color: Int)] = [(0, 0.42, 0.45, 2), (0, 0.4, 0.52, 1), (-0.62, 0.4, 0.42, 5), (0.62, 0.4, 0.42, 0), (0, 0.75, -0.7, 4), (0, 0.06, 0.55, 7)]
    private static let edges: [(Int, Int)] = [(0, 1), (1, 3), (3, 2), (2, 0), (4, 5), (5, 7), (7, 6), (6, 4), (0, 4), (1, 5), (2, 6), (3, 7)]

    var body: some View {
        LabPicture { c, size, t, beat in
            let yaw = (-28 + sin(t * 0.35) * 8.8) * Double.pi / 180, pitch = Double.pi / 6
            func place(_ x: Double, _ y: Double, _ z: Double) -> (point: CGPoint, near: CGFloat) {
                let up = y - 0.42
                let side = x * cos(yaw) + z * sin(yaw), front = z * cos(yaw) - x * sin(yaw)
                let high = up * cos(pitch) + front * sin(pitch), depth = 3.4 + front * cos(pitch) - up * sin(pitch)
                let scale = Double(size.height) * 1.75 / depth
                return (CGPoint(x: size.width / 2 + CGFloat(side * scale), y: size.height / 2 - CGFloat(high * scale)), CGFloat(3.4 / depth))
            }
            let corners = (0..<8).map { i in place(i & 1 == 0 ? -1 : 1, i & 2 == 0 ? 0 : 1, i & 4 == 0 ? -1 : 1).point }
            for (a, b) in Self.edges { c.line(corners[a], corners[b], .white.opacity(0.22), 1, dash: [1, 4]) }
            let you = place(0, 0.39, -0.2)
            c.ring(you.point, 6, .white.opacity(0.8), 1.5)
            for ball in Self.balls {
                let at = place(ball.x, ball.y, ball.z), floor = place(ball.x, 0, ball.z), color = Lab.nodes[ball.color]
                c.line(at.point, floor.point, .white.opacity(0.1))
                c.dot(at.point, (8 + 3 * CGFloat(beat.punch)) * at.near, color.opacity(0.22))
                c.dot(at.point, 4.5 * at.near, color)
            }
        }
    }
}

struct MixerArt: View {
    var body: some View {
        LabPicture { c, size, _, _ in
            let slot = (size.width - 40) / 6, bar = min(slot * 0.42, 26), tall = size.height - 32
            for i in 0..<6 {
                let x = 20 + slot * CGFloat(i) + (slot - bar) / 2, h = max(tall * 0.04, bar * 0.3)
                c.fill(Path(roundedRect: CGRect(x: x, y: 16, width: bar, height: tall), cornerRadius: bar / 2), with: .color(Lab.line))
                c.fill(Path(roundedRect: CGRect(x: x, y: 16 + tall - h, width: bar, height: h), cornerRadius: h / 2), with: .color(Lab.nodes[i].opacity(0.35)))
            }
        }
    }
}

struct ReverbArt: View {
    let on: Bool
    let room: Sound.Room
    @State private var waves = Waves()
    @Environment(PlayerModel.self) private var player

    private final class Waves { var born: [(at: Double, strength: CGFloat)] = []; var next = 0.0 }

    var body: some View {
        let live = player.isPlaying
        LabPicture { c, size, t, beat in
            let w = size.width, h = size.height
            let shown = beat.ease("on", on ? 1 : 0), wide = beat.ease("room", Double(room.size), speed: 5)
            let speaker = w * 0.15, back = w * 0.05, wall = w * (0.52 + 0.4 * wide)
            if waves.born.isEmpty { waves.born = [2.4, 1.1].map { (t - $0, 0.75) }; waves.next = t + 0.2 }
            if t >= waves.next || waves.next - t > 3 {
                waves.born.append((t, live ? 0.55 + 0.45 * CGFloat(min(1, beat.level + beat.punch)) : 0.75))
                waves.next = t + (live ? 0.9 : 1.3)
            }
            waves.born.removeAll { t - $0.at > 8 || t < $0.at }

            let mirror = (0.35 + 0.55 * CGFloat(room.size)) * (1 - 0.55 * CGFloat(room.damp))
            let strength = shown * (0.35 + 0.65 * CGFloat(room.wet)) * (0.4 + 0.6 * CGFloat(room.mix))
            let first = wall - speaker, span = wall - back
            var flash: CGFloat = 0
            for wave in waves.born {
                let far = CGFloat(t - wave.at) * w * 0.42
                if far <= first || shown < 0.01 {
                    let light = wave.strength * exp(-far / (w * 1.6)) * (far > first ? 1 - shown : 1)
                    if speaker + far < w + 20 { Self.arc(c, speaker + far, h, far, light, right: true, soft: 0) }
                    continue
                }
                let past = far - first, bounces = 1 + Int(past / span), leg = past.truncatingRemainder(dividingBy: span)
                let right = bounces % 2 == 0, light = wave.strength * pow(mirror, CGFloat(bounces)) * exp(-far / (w * 2.2)) * strength
                guard light > 0.02 else { continue }
                if leg < span * 0.08, !right { flash = max(flash, light * (1 - leg / (span * 0.08))) }
                Self.arc(c, right ? back + leg : wall - leg, h, far, light, right: right, soft: CGFloat(room.damp))
            }
            let tall = h * 0.62, lit = min(0.18 + 0.55 * shown + 0.6 * flash, 1)
            c.fill(Path(roundedRect: CGRect(x: wall, y: (h - tall) / 2, width: 5, height: tall), cornerRadius: 2.5), with: .color(.white.opacity(lit)))
            Self.speaker(c, CGPoint(x: speaker, y: h / 2), 9 * (1 + 0.12 * CGFloat(beat.punch)))
        }
    }

    private static func arc(_ c: GraphicsContext, _ x: CGFloat, _ h: CGFloat, _ far: CGFloat, _ light: CGFloat, right: Bool, soft: CGFloat) {
        guard light > 0.005 else { return }
        let reach = min(h * 0.42, 14 + far * 0.18), bulge = reach * (right ? 0.42 : -0.42)
        let path = Path { $0.move(to: CGPoint(x: x - bulge * 0.2, y: h / 2 - reach)); $0.addQuadCurve(to: CGPoint(x: x - bulge * 0.2, y: h / 2 + reach), control: CGPoint(x: x + bulge, y: h / 2)) }
        if soft > 0.15 { c.stroke(path, with: .color(.white.opacity(light * 0.25 * soft)), style: StrokeStyle(lineWidth: 7 * soft, lineCap: .round)) }
        c.stroke(path, with: .color(.white.opacity(min(light, 1))), style: StrokeStyle(lineWidth: 2.2 - soft, lineCap: .round))
    }

    private static func speaker(_ c: GraphicsContext, _ at: CGPoint, _ s: CGFloat) {
        let points: [(CGFloat, CGFloat)] = [(-1.1, -0.45), (-0.4, -0.45), (0.5, -1.1), (0.5, 1.1), (-0.4, 0.45), (-1.1, 0.45)]
        c.stroke(Path { path in
            path.addLines(points.map { CGPoint(x: at.x + $0.0 * s, y: at.y + $0.1 * s) })
            path.closeSubpath()
        }, with: .color(.white.opacity(0.92)), lineWidth: 1.6)
    }
}

/// The 8D card's compass. It has no stage around it.
struct OrbitArt: View {
    let on: Bool
    let hertz: Double
    let depth: Double
    @State private var beat = Beat()
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: !on || still)) { now in
            let _ = beat.step(to: now.date.timeIntervalSinceReferenceDate, heard: 0, still: !on || still)
            Canvas { c, size in
                let middle = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(size.width * 0.34, size.height * 0.43)
                for i in 1...3 { c.ring(middle, radius * CGFloat(i) / 3, Lab.line) }
                c.line(CGPoint(x: middle.x - radius, y: middle.y), CGPoint(x: middle.x + radius, y: middle.y), Lab.line)
                c.line(CGPoint(x: middle.x, y: middle.y - radius), CGPoint(x: middle.x, y: middle.y + radius), Lab.line)
                let angle = beat.run("angle", hertz * 2 * .pi) - .pi / 2, far = radius * (0.25 + CGFloat(depth) * 0.75)
                let source = CGPoint(x: middle.x + cos(angle) * far, y: middle.y + sin(angle) * far)
                c.line(middle, source, .white.opacity(on ? 0.32 : 0.12))
                c.dot(source, 5, .white.opacity(on ? 1 : 0.35))
                let ear = radius * 0.22
                c.stroke(Path { $0.addArc(center: middle, radius: ear, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false) }, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                for x in [middle.x - ear, middle.x + ear - 5] { c.fill(Path(CGRect(x: x, y: middle.y - 2, width: 5, height: 13)), with: .color(.white)) }
            }
        }
        .frame(height: 148).accessibilityHidden(true)
    }
}

struct LoudArt: View {
    let on: Bool
    let press: Sound.Press

    var body: some View {
        LabPicture { c, size, _, beat in
            let shown = beat.ease("on", on ? 1 : 0), top: CGFloat = 18, bottom = size.height - 14, middle = (top + bottom) / 2
            func half(_ db: CGFloat) -> CGFloat { ((db + 42) / 42).clamped * (bottom - top) / 2 }
            let threshold = CGFloat(press.threshold), slope = 1 - 1 / CGFloat(press.ratio), lift = CGFloat(press.lift)
            let step = (size.width - 24) / CGFloat(beat.trail.count), width = step * 0.62
            for (i, value) in beat.trail.enumerated() {
                let heard = 20 * log10(max(CGFloat(value), 0.0001)), held = heard > threshold ? (threshold - heard) * slope : 0
                let out = min(heard + (lift + held) * shown, -0.5), x = 12 + CGFloat(i) * step
                for (level, light) in [(half(heard), 0.12), (half(out), shown > 0.5 && out > -0.6 ? 1 : 0.72)] {
                    c.fill(Path(roundedRect: CGRect(x: x, y: middle - level, width: width, height: level * 2), cornerRadius: width / 2), with: .color(.white.opacity(light)))
                }
            }
            for y in [middle - half(-0.5), middle + half(-0.5)] { c.line(CGPoint(x: 10, y: y), CGPoint(x: size.width - 10, y: y), .white.opacity(0.3 * shown + 0.08), 1, dash: [4, 4]) }
        }
    }
}

struct HeadArt: View {
    let on: Bool
    let speakers: Bool
    let angle: Double
    let feed: Double
    let amount: Double

    var body: some View {
        LabPicture { c, size, t, beat in
            let shown = beat.ease("on", on ? amount : 0), mode = beat.ease("mode", speakers ? 1 : 0, speed: 7), turn = beat.ease("angle", angle) * .pi / 180
            let head = CGPoint(x: size.width / 2, y: size.height * 0.66), r: CGFloat = 17, pulse = 5 + 2 * CGFloat(beat.punch)
            let left = CGPoint(x: head.x - r, y: head.y), right = CGPoint(x: head.x + r, y: head.y)
            c.ring(head, r, .white.opacity(0.9), 1.6)
            c.stroke(Path { $0.addLines([CGPoint(x: head.x - 4, y: head.y - r + 1), CGPoint(x: head.x, y: head.y - r - 6), CGPoint(x: head.x + 4, y: head.y - r + 1)]) }, with: .color(.white.opacity(0.9)), lineWidth: 1.6)
            c.dot(left, 3, .white); c.dot(right, 3, .white)
            if shown < 0.99 {
                c.dot(CGPoint(x: head.x - r * 0.45, y: head.y), pulse, Lab.blue.opacity(0.7 * (1 - shown)))
                c.dot(CGPoint(x: head.x + r * 0.45, y: head.y), pulse, Lab.pink.opacity(0.7 * (1 - shown)))
            }
            let front = shown * mode, across = shown * (1 - mode)
            if front > 0.01 {
                let ring = min(size.width * 0.36, size.height * 0.55), dx = sin(turn) * ring, y = head.y - cos(turn) * ring
                for (box, near, far, color) in [(CGPoint(x: head.x - dx, y: y), left, right, Lab.blue), (CGPoint(x: head.x + dx, y: y), right, left, Lab.pink)] {
                    Self.flow(c, box, near, color.opacity(0.8 * front), t, 1)
                    Self.flow(c, box, far, color.opacity(0.32 * front), t - 0.08, 0.6)
                    c.fill(Path(roundedRect: CGRect(x: box.x - 6, y: box.y - 8, width: 12, height: 16), cornerRadius: 3), with: .color(color.opacity(front)))
                }
            }
            if across > 0.01 {
                // The strongest feed is 1 dB quieter than the near ear, the weakest 15 dB.
                let strength = min(max(1 - (CGFloat(feed) - 1) / 14, 0.2), 1), lift = r * 2.4
                for (from, to, color) in [(left, right, Lab.blue), (right, left, Lab.pink)] {
                    let arc = Path { $0.move(to: CGPoint(x: from.x, y: from.y - 4)); $0.addCurve(to: CGPoint(x: to.x, y: to.y - 4), control1: CGPoint(x: from.x, y: from.y - lift), control2: CGPoint(x: to.x, y: to.y - lift)) }
                    c.stroke(arc, with: .color(color.opacity(0.55 * across * strength)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [5, 5], dashPhase: -CGFloat(t * 40).truncatingRemainder(dividingBy: 10)))
                }
                c.dot(CGPoint(x: left.x - 10, y: head.y), pulse, Lab.blue.opacity(0.8 * across))
                c.dot(CGPoint(x: right.x + 10, y: head.y), pulse, Lab.pink.opacity(0.8 * across))
            }
        }
    }

    private static func flow(_ c: GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ color: Color, _ t: Double, _ weight: CGFloat) {
        c.line(from, to, color.opacity(0.35), 1.2 * weight)
        for k in 0..<3 {
            let p = CGFloat((t * 0.9 + Double(k) / 3 + 1).truncatingRemainder(dividingBy: 1))
            c.dot(CGPoint(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p), 2.2 * weight, color)
        }
    }
}

struct AtmosArt: View {
    let on: Bool

    var body: some View {
        LabPicture { c, size, t, beat in
            let shown = beat.ease("on", on ? 1 : 0, speed: 7)
            let middle = CGPoint(x: size.width / 2, y: size.height * 0.74), rx = size.width * 0.36, ry = size.height * 0.2, dome = size.height * 0.56
            let light = 0.12 + 0.2 * shown, ear = CGPoint(x: middle.x, y: middle.y - 4)
            c.stroke(Path(ellipseIn: CGRect(x: middle.x - rx, y: middle.y - ry, width: rx * 2, height: ry * 2)), with: .color(.white.opacity(light)), lineWidth: 1)
            let roof = Path { path in
                path.move(to: CGPoint(x: middle.x - rx, y: middle.y))
                path.addCurve(to: CGPoint(x: middle.x + rx, y: middle.y), control1: CGPoint(x: middle.x - rx, y: middle.y - dome * 1.3), control2: CGPoint(x: middle.x + rx, y: middle.y - dome * 1.3))
            }
            c.stroke(roof, with: .color(.white.opacity(light * shown)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            func around(_ degrees: CGFloat, _ part: CGFloat, _ up: CGFloat) -> CGPoint {
                let a = (degrees - 90) * .pi / 180
                return CGPoint(x: middle.x + cos(a) * rx * part, y: middle.y + sin(a) * ry * part - up)
            }
            for degrees: CGFloat in [-30, 30, 0, -110, 110, -150, 150] { c.dot(around(degrees, 1, 0), 2.6, .white.opacity(0.25 + 0.45 * shown)) }
            for degrees: CGFloat in [-45, 45, -135, 135] { c.dot(around(degrees, 0.62, dome * 0.72), 2.6, .white.opacity(0.55 * shown)) }
            c.ring(ear, 9, .white.opacity(0.9), 1.5)
            for (k, color) in [Lab.blue, Lab.pink, Lab.green].enumerated() {
                let n = Double(k), phase = t * (0.35 + n * 0.17) + n * 2.1, depth = CGFloat(sin(phase))
                let high = (0.5 + 0.25 * CGFloat(sin(phase * 1.3 + n))) * dome * shown
                let x = middle.x + CGFloat(cos(phase)) * rx * 0.82 * (0.35 + 0.65 * shown)
                let y = middle.y + depth * ry * 0.82 * shown - high - 4 * (1 - shown), scale = 1 + 0.35 * depth * shown
                c.dot(CGPoint(x: x, y: y), 9 * scale, color.opacity(0.25 + 0.2 * beat.punch))
                c.dot(CGPoint(x: x, y: y), 4 * scale, color)
                c.line(CGPoint(x: x, y: y), ear, color.opacity(0.35 * shown))
            }
        }
    }
}

struct SpeedArt: View {
    let speed: Double
    /// How many semitones the song is moved.
    let shift: Double

    var body: some View {
        LabPicture { c, size, _, beat in
            let now = Double(beat.ease("speed", speed, speed: 6)), pitch = beat.ease("pitch", pow(2, shift / 12), speed: 6)
            let angle = beat.run("angle", now * 200), phase = beat.run("wave", now * 2.4)
            let disc = size.height * 0.36, middle = CGPoint(x: disc + 18, y: size.height / 2)
            c.dot(middle, disc, Color(hex: 0x16161A))
            for g in 1...5 { c.ring(middle, disc * (0.45 + CGFloat(g) * 0.1), .white.opacity(0.06)) }
            let shine = Path { $0.move(to: middle); $0.addArc(center: middle, radius: disc, startAngle: .degrees(Double(angle)), endAngle: .degrees(Double(angle) + 70), clockwise: false); $0.closeSubpath() }
            c.fill(shine, with: .conicGradient(Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.22), location: 0.1), .init(color: .clear, location: 0.2)]), center: middle, angle: .degrees(Double(angle))))
            c.dot(middle, disc * 0.3, .white.opacity(0.9))
            let turn = angle * .pi / 180
            c.dot(CGPoint(x: middle.x + sin(turn) * disc * 0.16, y: middle.y - cos(turn) * disc * 0.16), disc * 0.06, .black)
            c.dot(middle, disc * 0.05, .black)
            let left = middle.x + disc + 22, right = size.width - 16, tall = size.height * (0.16 + 0.12 * CGFloat(min(beat.level, 1)))
            c.curve(left, right, .white.opacity(0.9), 2) { x in
                let p = (x - left) / (right - left)
                return size.height / 2 + sin(p * 5 * pitch * .pi - phase) * tall * sin(p * .pi)
            }
        }
    }
}

struct VolumeArt: View {
    let exponent: Double
    let limit: Double
    @State private var volume = 0.5

    var body: some View {
        LabPicture { c, size, _, beat in
            let power = beat.ease("exp", exponent), most = beat.ease("limit", limit), spot = beat.ease("volume", volume, speed: 14)
            let box = CGRect(x: 16, y: 14, width: size.width - 32, height: size.height - 28)
            func y(_ p: CGFloat) -> CGFloat { box.maxY - most * pow(p, power) * box.height }
            func at(_ p: CGFloat) -> CGPoint { CGPoint(x: box.minX + p * box.width, y: y(p)) }
            c.line(CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.minY), .white.opacity(0.16), 1, dash: [4, 4])
            if most < 0.999 { c.line(CGPoint(x: box.minX, y: y(1)), CGPoint(x: box.maxX, y: y(1)), .white.opacity(0.3), 1, dash: [2, 3]) }
            var area = Path()
            area.move(to: CGPoint(x: box.minX, y: box.maxY))
            for i in 0...60 { area.addLine(to: at(CGFloat(i) / 60)) }
            area.addLine(to: CGPoint(x: box.maxX, y: box.maxY)); area.closeSubpath()
            c.fill(area, with: .linearGradient(Gradient(colors: [.white.opacity(0.14), .clear]), startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
            c.curve(box.minX, box.maxX, .white, 2.2) { y(($0 - box.minX) / box.width) }
            for i in 1...9 { let p = at(CGFloat(i) / 10); c.line(CGPoint(x: p.x, y: box.maxY), p, .white.opacity(0.25)) }
            c.dot(at(spot.clamped), 11, .white.opacity(0.18 + 0.2 * beat.punch))
            c.dot(at(spot.clamped), 5, .white)
        }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume).receive(on: RunLoop.main)) { volume = Double($0) }
    }
}

// MARK: The cards in the header

/// The effects that are on, as cards that take turns in front. Source: ui/screens/audiolab/FxCardStack.kt.
struct CardStack: View {
    let names: [String]
    @State private var front = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let cards = names.isEmpty ? [""] : names, count = cards.count
        ZStack(alignment: .bottomLeading) {
            if count > 3 {
                Text("and \(count - 3) other").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(hex: 0x7E7E84)).padding(.leading, 26).padding(.bottom, 232)
            }
            ForEach(cards, id: \.self) { name in
                let place = cards.firstIndex(of: name) ?? 0
                let depth = ((place - front) % count + count) % count
                HeaderCard(name: name, place: "\(place + 1) of \(count)", depth: depth)
                    .scaleEffect(1 - 0.04 * CGFloat(depth)).rotationEffect(.degrees(-10 + 5 * Double(depth)))
                    .offset(x: 20 * CGFloat(depth), y: -10 * CGFloat(depth))
                    .opacity(Double(min(max(3 - depth, 0), 1)))
                    .zIndex(-Double(depth))
                    .padding(.leading, 22).padding(.bottom, 18)
                    .transition(still ? .opacity : .offset(y: 266))
            }
        }
        .animation(Motion.spring(0.82, 170), value: front)
        .animation(Motion.spring(0.86, 120), value: names)
        .contentShape(Rectangle())
        .onTapGesture { if count > 1 { front += 1 } }
        .task(id: count) {
            while count > 1, !still {
                try? await Task.sleep(for: .seconds(3.2))
                if Task.isCancelled { return }
                front += 1
            }
        }
        .accessibilityElement().accessibilityLabel(names.isEmpty ? "No effect is on" : "On: " + names.joined(separator: ", "))
    }
}

private struct HeaderCard: View {
    let name: String
    let place: String
    let depth: Int
    private let ink = Color(hex: 0x7E7E84)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !name.isEmpty {
                HStack { Text("ON"); Spacer(); Text(place) }.font(.system(size: 9, design: .monospaced)).foregroundStyle(ink)
                Text(name.uppercased()).type(max(20 * min(7 / CGFloat(name.count), 1), 13), .medium, em: -0.01).foregroundStyle(Color(hex: 0xA2A2A8)).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 8).padding(.bottom, 10)
            }
            LabBars().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x141416), in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(12).opacity(depth == 0 ? 1 : 0)
        .frame(width: 128, height: 186)
        .overlay(alignment: .topTrailing) {
            Text(name.uppercased()).font(.system(size: 9, design: .monospaced)).tracking(0.7).foregroundStyle(ink).lineLimit(1).fixedSize()
                .rotationEffect(.degrees(90), anchor: .topLeading).frame(width: 11, height: 100, alignment: .topLeading).offset(x: 11).padding(.top, 18).padding(.trailing, 6)
                .opacity(depth == 0 ? 0 : 1)
        }
        .background(Color(hex: 0x1C1C1F), in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color(hex: 0x36363C), lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }
}

/// Ten bars that follow the song.
private struct LabBars: View {
    @State private var bars = BarLevels()
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying || still)) { now in
            let levels = bars.step(to: now.date, count: 10, track: player.current, time: player.now, playing: player.isPlaying, stream: player.stream.tap)
            Canvas { c, size in
                let step = (size.width - 20) / 10, width = step * 0.42
                for (i, level) in levels.enumerated() {
                    let h = max(level * (size.height - 24), width), x = 10 + step * CGFloat(i) + (step - width) / 2
                    c.fill(Path(roundedRect: CGRect(x: x, y: size.height - 12 - h, width: width, height: h), cornerRadius: width / 2), with: .color(Color(hex: 0x5A5A60)))
                }
            }
        }
    }
}
