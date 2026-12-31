import CoreImage.CIFilterBuiltins
import SwiftUI

/// The user's local profile: a name, a picture, a made-up card number and the day they started.
@MainActor @Observable
final class Profile {
    static let shared = Profile()
    private(set) var photo: UIImage?
    @ObservationIgnored private let file = URL.applicationSupportDirectory.appending(path: "profile.jpg")

    private init() { photo = UIImage(contentsOfFile: file.path) }

    func setPhoto(_ image: UIImage?) {
        guard let image else {
            photo = nil
            try? FileManager.default.removeItem(at: file)
            return
        }
        // 600 points are plenty for a round picture of 84.
        let side = min(image.size.width, image.size.height)
        let size = CGSize(width: 600, height: 600)
        let small = UIGraphicsImageRenderer(size: size).image { _ in
            let scale = 600 / max(side, 1)
            image.draw(in: CGRect(x: (600 - image.size.width * scale) / 2, y: (600 - image.size.height * scale) / 2, width: image.size.width * scale, height: image.size.height * scale))
        }
        photo = small
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? small.jpegData(compressionQuality: 0.85)?.write(to: file, options: .atomic)
    }

    static var number: String {
        if Pref.cardNumber.text.isEmpty { Prefs.shared.set(.cardNumber, String(Int.random(in: 10_000_000_000...99_999_999_999))) }
        return Pref.cardNumber.text
    }

    static var joined: Date {
        if Pref.joined.number == 0 { Prefs.shared.set(.joined, Date().timeIntervalSince1970) }
        return Date(timeIntervalSince1970: Pref.joined.number)
    }
}

/// Mochy's ID card. Every size is a share of its width, drawn for 332. Source: ProfileIdCard.kt.
struct IdCard: View {
    static let aspect: CGFloat = 1.89
    private static let english = Locale(identifier: "en_US")
    let name: String
    var silver = false
    /// Where the light on the metal card is, 0 to 1.
    var sheen: CGFloat = 0.5
    @State private var number = Profile.number
    @State private var joined = Profile.joined

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 332
            let muted = Color(hex: silver ? 0x3A3A40 : 0x8A8A8A)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Image("mochyMark").resizable().scaledToFit().frame(width: 14 * u, height: 15.5 * u).foregroundStyle(muted)
                    Spacer(minLength: 0)
                    HStack(spacing: 16 * u) {
                        Avatar(size: 84 * u)
                        VStack(alignment: .leading, spacing: 2 * u) {
                            if silver { Text("ID CARD OF").font(.system(size: 9.5 * u, design: .monospaced)).foregroundStyle(muted) }
                            Text(name.isEmpty ? "{username}" : name).type(26 * u, .bold, em: -0.025).foregroundStyle(Color(hex: silver ? 0x111114 : 0xE0E0E0)).lineLimit(1)
                            Text(silver ? "joined at \(joined.formatted(.dateTime.month(.abbreviated).day().year().locale(Self.english)))" : joined.formatted(.dateTime.month(.twoDigits).day(.twoDigits).year(.twoDigits).locale(Self.english))).type(11 * u, .medium, em: 0).foregroundStyle(muted)
                        }
                    }
                    Spacer(minLength: 0)
                    Text("USR #\(number)").font(.system(size: 10.5 * u, design: .monospaced)).foregroundStyle(muted).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.leading, 20 * u).padding(.top, 15 * u).padding(.trailing, 10 * u).padding(.bottom, 14 * u)
                Marquee(size: 16.5 * u, color: silver ? Color(hex: 0x2B2B30, opacity: 0.78) : Color(hex: 0xDCDCDC), back: silver ? .black.opacity(0.16) : Color(hex: 0x222222))
                    .frame(width: 42 * u)
            }
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
        .background { if silver { Metal(sheen: sheen) } else { Color(hex: 0x171717) } }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }
}

/// Brushed metal with a stripe of light.
struct Metal: View {
    let sheen: CGFloat
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            LinearGradient(stops: [.init(color: Color(hex: 0xBFC1C6), location: 0), .init(color: Color(hex: 0xE9EAEE), location: 0.35), .init(color: Color(hex: 0xA9ABB2), location: 0.55),
                                   .init(color: Color(hex: 0xD7D9DE), location: 0.8), .init(color: Color(hex: 0x9C9EA5), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(width: w * 0.5).offset(x: (min(max(sheen, -0.2), 1.2) - 0.5) * w)
                        .blendMode(.screen)
                }
        }
        .clipped()
    }
}

/// MOCHY running up the side, on a strip with a wavy edge.
struct Marquee: View {
    let size: CGFloat
    let color: Color
    var back: Color?
    /// Seconds for one word to pass.
    var period = 5.2
    var weight = Inter.bold
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            Canvas { context, area in
                if let back { context.fill(Self.waves(area), with: .color(back)) }
                let word = context.resolve(Text(verbatim: "MOCHY").font(.custom(weight.rawValue, size: size)).tracking(0.8).foregroundStyle(color))
                let step = word.measure(in: CGSize(width: 4000, height: 1000)).width + size * 0.85
                let moved = CGFloat((time.date.timeIntervalSinceReferenceDate / period).truncatingRemainder(dividingBy: 1)) * step
                let inset = back == nil ? 0 : area.width * 0.14
                context.translateBy(x: inset + (area.width - inset) / 2, y: area.height)
                context.rotate(by: .degrees(-90))
                for x in stride(from: moved - step, to: area.height + step, by: step) { context.draw(word, at: CGPoint(x: x, y: 0), anchor: .leading) }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private static func waves(_ size: CGSize) -> Path {
        var path = Path()
        let wave = size.height / 6, amp = min(size.width * 0.16, 8), c = wave * 0.18
        path.move(to: CGPoint(x: amp, y: 0))
        for i in 0..<6 {
            let y = CGFloat(i) * wave, middle = y + wave / 2
            path.addCurve(to: CGPoint(x: 0, y: middle), control1: CGPoint(x: amp, y: y + c), control2: CGPoint(x: 0, y: middle - c))
            path.addCurve(to: CGPoint(x: amp, y: y + wave), control1: CGPoint(x: 0, y: middle + c), control2: CGPoint(x: amp, y: y + wave - c))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: size.width, y: 0))
        path.closeSubpath()
        return path
    }
}

/// The dotted dark page behind the card, with the big letters going up on the right.
struct MochyBackdrop: View {
    var body: some View {
        Color(hex: 0x0A0A0A)
            .overlay { Canvas { context, size in
                var dots = Path()
                for x in stride(from: 9.0, to: size.width, by: 18) { for y in stride(from: 9.0, to: size.height, by: 18) { dots.addEllipse(in: CGRect(x: x, y: y, width: 2, height: 2)) } }
                context.fill(dots, with: .color(Color(hex: 0x161616)))
            } }
            .overlay(alignment: .trailing) { Marquee(size: 150, color: Color(hex: 0x131313), period: 26, weight: .extrabold).frame(width: 150) }
            .clipped()
            .accessibilityHidden(true)
    }
}

// MARK: The back of the card

/// The barcode, its scanner and the stamp. Source: IdCardBack.kt.
struct IdCardBack: View {
    enum Verdict { case valid, invalid }
    let payload: String
    let caption: String
    /// The scanner's way, 0 to 1.
    let scan: CGFloat
    let verdict: Verdict?
    let bars: [Bool]

    init(payload: String, caption: String, scan: CGFloat, verdict: Verdict?) {
        self.payload = payload; self.caption = caption; self.scan = scan; self.verdict = verdict
        bars = Self.code(payload)
    }

    /// The black and white of a Code 128 barcode, one value per line.
    static func code(_ text: String) -> [Bool] {
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = Data(text.utf8)
        filter.quietSpace = 0
        guard let image = filter.outputImage, let picture = CIContext().createCGImage(image, from: image.extent) else { return [] }
        var row = [UInt8](repeating: 0, count: picture.width)
        row.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: picture.width, height: 1, bitsPerComponent: 8, bytesPerRow: picture.width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: 1))
        }
        return row.map { $0 < 128 }
    }

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 332
            HStack(spacing: 0) {
                Canvas { context, size in draw(&context, size, u) }
                Marquee(size: 16.5 * u, color: Color(hex: 0x6B6B6B), back: Color(hex: 0x222222)).frame(width: 42 * u)
            }
        }
        .aspectRatio(IdCard.aspect, contentMode: .fit)
        .background(Color(hex: 0x171717))
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private static let green = Color(hex: 0x52FF7A), red = Color(hex: 0xFF4D4D)

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ u: CGFloat) {
        let area = CGRect(x: 30 * u, y: 46 * u, width: size.width - 60 * u, height: 72 * u)
        lines(&c, area, Color(hex: 0xD9D9D9))
        c.draw(Text(caption).font(.system(size: 8.6 * u, design: .monospaced)).foregroundStyle(Color(hex: 0xD9D9D9)), at: CGPoint(x: size.width / 2, y: area.maxY + 6 * u), anchor: .top)
        guard scan > 0 else { return }
        let tint = verdict == .invalid && scan > 0.74 ? Self.red : Self.green
        let frame = CGRect(x: area.minX - 10 * u, y: area.minY - 10 * u, width: area.width + 20 * u, height: area.height + 32 * u)
        let come = 1 - pow(1 - min(scan / 0.15, 1), 3)
        var corners = Path()
        let grown = frame.insetBy(dx: -(1 - come) * 14 * u, dy: -(1 - come) * 14 * u), arm = 16 * u
        for (x, y, dx, dy) in [(grown.minX, grown.minY, 1.0, 1.0), (grown.maxX, grown.minY, -1, 1), (grown.minX, grown.maxY, 1, -1), (grown.maxX, grown.maxY, -1, -1)] {
            corners.move(to: CGPoint(x: x + arm * dx, y: y)); corners.addLine(to: CGPoint(x: x, y: y)); corners.addLine(to: CGPoint(x: x, y: y + arm * dy))
        }
        c.stroke(corners, with: .color(tint.opacity(Double(come))), style: StrokeStyle(lineWidth: 3 * u, lineCap: .round))
        if scan > 0.15, scan < 0.76 {
            let t = (scan - 0.15) / 0.61
            let way = smoothstep(0, 1, t < 0.5 ? t * 2 : 2 - t * 2)
            let y = mix(frame.minY, frame.maxY, way)
            c.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: t < 0.5 ? y : size.height)))
                lines(&layer, area, tint)
            }
            var beam = Path()
            beam.move(to: CGPoint(x: frame.minX - 6 * u, y: y)); beam.addLine(to: CGPoint(x: frame.maxX + 6 * u, y: y))
            c.stroke(beam, with: .color(tint), style: StrokeStyle(lineWidth: 2.5 * u, lineCap: .round))
        } else if scan >= 0.76 {
            lines(&c, area, tint)
        }
        guard let verdict, scan >= 0.86 else { return }
        let p = min((scan - 0.86) / 0.14, 1), pop = 1 + 2.7 * pow(p - 1, 3) + 1.7 * pow(p - 1, 2)
        let color = verdict == .valid ? Self.green : Self.red
        let stamp = c.resolve(Text(verdict == .valid ? "VERIFIED" : "INVALID").font(.system(size: 22 * u, weight: .bold, design: .monospaced)).tracking(3 * u).foregroundStyle(color))
        let word = stamp.measure(in: size)
        c.translateBy(x: area.midX, y: area.midY)
        c.rotate(by: .degrees(-8))
        c.scaleBy(x: 1.6 - 0.6 * pop, y: 1.6 - 0.6 * pop)
        let box = Path(roundedRect: CGRect(x: -word.width / 2 - 10 * u, y: -word.height / 2 - 4 * u, width: word.width + 20 * u, height: word.height + 8 * u), cornerRadius: 8 * u)
        c.fill(box, with: .color(Color(hex: 0x151515, opacity: 0.92 * Double(p))))
        c.stroke(box, with: .color(color.opacity(Double(p))), lineWidth: 2 * u)
        c.opacity = Double(p)
        c.draw(stamp, at: .zero)
    }

    private func lines(_ c: inout GraphicsContext, _ area: CGRect, _ color: Color) {
        guard !bars.isEmpty else { return }
        let m = area.width / CGFloat(bars.count)
        var path = Path()
        for (i, dark) in bars.enumerated() where dark { path.addRect(CGRect(x: area.minX + CGFloat(i) * m, y: area.minY, width: m + 0.2, height: area.height)) }
        c.fill(path, with: .color(color))
    }
}

/// What has been rubbed off the silver field.
struct Scratches: Equatable {
    static let columns = 28, rows = 8
    private(set) var path = Path()
    private(set) var cells = Set<Int>()
    private var last: CGPoint?
    var share: Double { Double(cells.count) / Double(Self.columns * Self.rows) }

    /// `size` is the silver field's, `brush` the width of the finger.
    mutating func rub(_ point: CGPoint, in size: CGSize, brush: CGFloat) {
        let from = last ?? point
        if last == nil { path.move(to: point) }
        path.addLine(to: CGPoint(x: point.x + (last == nil ? 0.1 : 0), y: point.y))
        let steps = max(Int(hypot(point.x - from.x, point.y - from.y) / (brush * 0.4)), 1)
        let w = size.width / CGFloat(Self.columns), h = size.height / CGFloat(Self.rows), reach = brush / 2 + min(w, h) / 2
        for step in 1...steps {
            let t = CGFloat(step) / CGFloat(steps), x = mix(from.x, point.x, t), y = mix(from.y, point.y, t)
            for row in 0..<Self.rows { for column in 0..<Self.columns where hypot((CGFloat(column) + 0.5) * w - x, (CGFloat(row) + 0.5) * h - y) <= reach { cells.insert(row * Self.columns + column) } }
        }
        last = point
    }
    mutating func lift() { last = nil }
}

/// The silver field over the barcode.
struct ScratchField: View {
    @Binding var scratches: Scratches
    let done: () -> Void
    @State private var travelled: CGFloat = 0
    @State private var before: CGPoint?

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                let field = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.width * 0.045)
                context.fill(field, with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0xB9BBC1), location: 0), .init(color: Color(hex: 0xE6E7EB), location: 0.35), .init(color: Color(hex: 0xA6A8AF), location: 0.55),
                                                                           .init(color: Color(hex: 0xD5D7DC), location: 0.8), .init(color: Color(hex: 0x9A9CA3), location: 1)]),
                                                          startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                let small = context.resolve(Text(verbatim: "SCRATCH · MOCHY · SCRATCH · MOCHY · SCRATCH · MOCHY").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2).foregroundStyle(Color(hex: 0x8E9096, opacity: 0.55)))
                context.drawLayer { layer in
                    layer.clip(to: field)
                    for row in 0..<3 { layer.draw(small, at: CGPoint(x: -CGFloat(row) * 37, y: size.height * (0.18 + 0.32 * CGFloat(row))), anchor: .leading) }
                }
                context.blendMode = .destinationOut
                context.stroke(scratches.path, with: .color(.black), style: StrokeStyle(lineWidth: 26, lineCap: .round, lineJoin: .round))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                scratches.rub(drag.location, in: geo.size, brush: 26)
                travelled += before.map { hypot(drag.location.x - $0.x, drag.location.y - $0.y) } ?? 0
                before = drag.location
                if travelled > 22 { travelled = 0; Haptic.tick() }
                if scratches.share >= 0.55 { done() }
            }.onEnded { _ in scratches.lift(); before = nil })
        }
        .accessibilityElement()
        .accessibilityLabel("Scratch field")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { done() }
        .accessibilityIdentifier("scratch-field")
    }
}
