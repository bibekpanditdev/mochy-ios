import SwiftUI

/// The frame of the Audio Lab's pages: a grainy header with a two-line title, and a black sheet that slides over it.
/// Source: ui/screens/audiolab/AudioLabPage.kt.
struct LabPage<Content: View>: View {
    let first: String
    let second: String
    @ViewBuilder let content: Content
    @State private var fold = Fold()
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .frame(maxWidth: .infinity, minHeight: screen.size.height - 220, alignment: .topLeading)
                    .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 20)
                    .background(.black, in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32))
                    .padding(.top, screen.top + 178)
                    .onGeometryChange(for: CGFloat.self) { (-$0.frame(in: .scrollView).minY / 130).clamped } action: { fold.amount = $0 }
            }
            .clearsBars()
            .ignoresSafeArea(edges: .top)
            .background(alignment: .top) { LabTitle(first: first, second: second, fold: fold) }
            .background { VStack(spacing: 0) { Color(hex: 0x101012).frame(height: screen.top + 240); Color.black }.ignoresSafeArea() }
            .overlay(alignment: .topLeading) {
                LinearGradient(colors: [.black.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom).frame(height: screen.top + 60).opacity(Double(fold.amount)).allowsHitTesting(false)
                RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back").offset(x: 20, y: screen.top + 8)
            }
            .ignoresSafeArea(edges: .top)
            .task {
                guard let wanted = router.highlight else { return }
                router.highlight = nil
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Motion.fade) { proxy.scrollTo(wanted, anchor: .center) }
            }
        }
    }
}

private struct LabTitle: View {
    let first: String
    let second: String
    let fold: Fold
    @Environment(\.screen) private var screen
    var body: some View {
        Text("\(first)\n\(second)").type(44, .bold).lineSpacing(-4).foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 26).padding(.top, screen.top + 62)
            .blur(radius: fold.amount * 14).opacity(Double(1 - fold.amount * 0.8))
            .background(alignment: .top) { DotGrid().frame(height: screen.top + 240).opacity(0.6) }
            .accessibilityAddTraits(.isHeader)
    }
}

struct AudioLabView: View {
    @Environment(Router.self) private var router
    @State private var route = AudioRoute.now()
    private let prefs = Prefs.shared
    private static let sketch = Color(hex: 0x6A6A70)

    var body: some View {
        LabPage(first: "Audio", second: "Lab") {
            big("Equalizer", prefs.on(.equalizer) ? EqPreset.name(of: Band.stored()).uppercased() : "OFF", on: prefs.on(.equalizer), .equalizer) { EqSketch() }
            big("Audio Effect", effects, on: effects != "ALL OFF", .audioFX) {
                Text("FX").font(.system(size: 128, weight: .ultraLight)).italic().foregroundStyle(Self.sketch).fixedSize()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).offset(x: 18, y: 4)
            }
            small("Transition", prefs.on(.fade) ? "FADE" : "OFF", .transition) { FadeSketch().stroke(Self.sketch.opacity(prefs.on(.fade) ? 1 : 0.4), style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 42, height: 38) }
            small("Audio Pass", route.external ? route.name.uppercased() : "NOT CONNECTED", .audioPass) { PlugSketch().stroke(Self.sketch.opacity(route.external ? 1 : 0.4), lineWidth: 2).frame(width: 58, height: 26) }
        }
        .onAppear { route = .now() }
    }

    private var effects: String {
        let names: [(Pref, String)] = [(.reverb, "REVERB"), (.loudness, "LOUDNESS"), (.normalize, "NORMALIZATION"), (.eightD, "8D AUDIO"), (.spatial, "SPATIAL"), (.mono, "MONO"), (.volumeCurve, "VOLUME")]
        var on = names.filter { prefs.on($0.0) }.map(\.1)
        if prefs.number(.speed) != 1 || prefs.number(.pitch) != 0 { on.append("PLAYBACK") }
        return on.isEmpty ? "ALL OFF" : on.count < 3 ? on.joined(separator: ", ") : on.prefix(2).joined(separator: ", ") + " and \(on.count - 2) more"
    }

    private func big<Art: View>(_ title: String, _ status: String, on: Bool, _ place: Place, @ViewBuilder art: () -> Art) -> some View {
        Button { Haptic.tap(); router.open(.setting(place)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: on ? 0x8BE07A : 0x5C5C63)).frame(width: 7, height: 7)
                    Text(status).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color(hex: 0x8A8A8E)).lineLimit(1)
                }
                Spacer()
                Text(title).type(30, .bold, em: -0.03).foregroundStyle(.white)
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 18)
            .frame(maxWidth: .infinity, minHeight: 136, maxHeight: 136, alignment: .leading)
            .background { art() }
            .background(Color(hex: 0x1E1E20))
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .contentShape(RoundedRectangle(cornerRadius: 26))
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .accessibilityIdentifier("lab-" + place.rawValue)
        .accessibilityLabel(title).accessibilityValue(status)
    }

    private func small<Art: View>(_ title: String, _ status: String, _ place: Place, @ViewBuilder art: () -> Art) -> some View {
        Button { Haptic.tap(); router.open(.setting(place)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).type(18, .bold, em: -0.03).foregroundStyle(.white)
                    Text(status).font(.system(size: 9, design: .monospaced)).foregroundStyle(Color(hex: 0x8A8A8E)).lineLimit(1)
                }
                Spacer()
                art()
            }
            .padding(.horizontal, 20).frame(height: 78)
            .background(Color(hex: 0x1E1E20), in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .accessibilityIdentifier("lab-" + place.rawValue)
    }
}

/// The tilted panel with three faders. They stand where the equalizer's low, middle and high bands are.
private struct EqSketch: View {
    var body: some View {
        let bands = Pref.equalizer.on ? Band.stored().filter(\.on) : []
        func level(_ range: Range<Double>) -> CGFloat {
            let part = bands.filter { range.contains($0.frequency) }
            return part.isEmpty ? 0 : CGFloat(part.reduce(0) { $0 + $1.gain } / Double(part.count)) / 12
        }
        let levels = [level(0..<250), level(250..<4000), level(4000..<30000)]
        return Canvas { c, size in
            let grey = GraphicsContext.Shading.color(Color(hex: 0x6A6A70))
            let panel = size.height * 1.05, x0 = size.width - panel * 0.78, y0 = size.height * 0.05
            c.translateBy(x: x0 + panel / 2, y: y0 + panel / 2); c.rotate(by: .degrees(-14)); c.translateBy(x: -x0 - panel / 2, y: -y0 - panel / 2)
            c.stroke(Path(roundedRect: CGRect(x: x0, y: y0, width: panel, height: panel), cornerRadius: panel * 0.2), with: grey, lineWidth: 3.5)
            let top = y0 + panel * 0.16, bottom = y0 + panel * 0.84
            for i in 0..<3 {
                let x = x0 + panel * (0.25 + CGFloat(i) * 0.22)
                let still: [CGFloat] = [-0.3, -0.1, 0.05]
                let y = (top + bottom) / 2 - (levels[i] == 0 && bands.isEmpty ? still[i] : levels[i]) * (bottom - top) / 2
                c.stroke(Path { $0.move(to: CGPoint(x: x, y: top)); $0.addLine(to: CGPoint(x: x, y: bottom)) }, with: grey, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                let knob = Path(ellipseIn: CGRect(x: x - 11, y: y - 11, width: 22, height: 22))
                c.fill(knob, with: .color(Color(hex: 0x1E1E20)))
                c.stroke(knob, with: bands.isEmpty ? grey : .color(Color(hex: 0x9A9AA0)), lineWidth: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Two crossing curves: one song leaving, one arriving.
struct FadeSketch: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY), control1: CGPoint(x: r.midX, y: r.minY), control2: CGPoint(x: r.midX, y: r.maxY))
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.minY), control1: CGPoint(x: r.midX, y: r.maxY), control2: CGPoint(x: r.midX, y: r.minY))
        }
    }
}

private struct PlugSketch: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: CGRect(x: r.minX, y: r.midY - r.height * 0.18, width: r.width * 0.18, height: r.height * 0.36), cornerRadius: 1.5)
        p.addPath(Path(roundedRect: CGRect(x: r.minX + r.width * 0.18, y: r.midY - r.height * 0.4, width: r.width * 0.42, height: r.height * 0.8), cornerRadius: 4))
        p.move(to: CGPoint(x: r.minX + r.width * 0.6, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

// MARK: Equalizer

/// Ready-made curves for the ten standard bands.
struct EqPreset: Identifiable {
    var id: String { name }
    let name: String
    let gains: [Double]
    static let all: [EqPreset] = [
        .init(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        .init(name: "Bass boost", gains: [6, 5.5, 4, 2, 0, 0, 0, 0, 0, 0]),
        .init(name: "Treble boost", gains: [0, 0, 0, 0, 0, 1, 2.5, 4, 5, 5.5]),
        .init(name: "Vocal", gains: [-2, -1.5, -1, 1, 3, 4, 3.5, 2, 0.5, 0]),
        .init(name: "Rock", gains: [4.5, 3.5, 2, 0.5, -1, -0.5, 1.5, 3, 4, 4]),
        .init(name: "Electronic", gains: [5, 4.5, 2, 0, -1.5, 1, 0.5, 2, 4, 5]),
        .init(name: "Acoustic", gains: [3, 3, 2, 1, 1.5, 1.5, 2.5, 3, 2.5, 1.5]),
        .init(name: "Late night", gains: [-3, -2, 0, 1.5, 2.5, 2.5, 1.5, 0, -1.5, -3]),
    ]
    static func name(of bands: [Band]) -> String {
        all.first { $0.bands == bands.map { Band(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, kind: $0.kind, frequency: $0.frequency, gain: $0.gain, q: $0.q, on: $0.on) } }?.name ?? "Custom"
    }
    private var bands: [Band] {
        zip(Band.standard, gains).map { Band(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, kind: $0.kind, frequency: $0.frequency, gain: $1, q: $0.q, on: true) }
    }
    var fresh: [Band] { zip(Band.standard, gains).map { band, gain in var b = band; b.gain = gain; return b } }
}

struct EqualizerView: View {
    @State private var bands = Band.stored()
    @State private var chosen = 0
    private let prefs = Prefs.shared
    static let colors = [0xE57373, 0xE59A73, 0xD9C063, 0x9CCB6B, 0x63C98E, 0x5BC4C9, 0x639BE5, 0x7D7BE8, 0xB07BE8, 0xE56BA8].map { Color(hex: UInt32($0)) }

    var body: some View {
        SettingsPage(title: "Equalizer") { _ in
            HStack {
                Text("Equalizer").type(16, .semibold, em: -0.03)
                Spacer()
                Button { Haptic.tick(); prefs.set(.equalizer, !Pref.equalizer.on) } label: { MochySwitch(on: prefs.on(.equalizer)) }
                    .accessibilityLabel("Equalizer").accessibilityValue(prefs.on(.equalizer) ? "On" : "Off").accessibilityIdentifier("switch-equalizer")
            }
            .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 64).background(Theme.field, in: RoundedRectangle(cornerRadius: 28)).padding(.bottom, 12)
            Chips(names: EqPreset.all.map(\.name), selected: EqPreset.name(of: bands)) { name in
                bands = EqPreset.all.first { $0.name == name }?.fresh ?? bands
                chosen = min(chosen, bands.count - 1)
                store(on: true)
            }
            .padding(.horizontal, -20).padding(.bottom, 14)
            Group {
                graph
                Chips(names: bands.map { Self.label($0.frequency) }, selected: bands.indices.contains(chosen) ? Self.label(bands[chosen].frequency) : "",
                      dots: bands.indices.map(color)) { name in chosen = bands.firstIndex { Self.label($0.frequency) == name } ?? chosen }
                    .padding(.horizontal, -20).padding(.vertical, 14)
                if bands.indices.contains(chosen) { card }
                output
            }
            .opacity(prefs.on(.equalizer) ? 1 : 0.45)
            .animation(.easeInOut(duration: 0.3), value: prefs.on(.equalizer))
        }
    }

    private func color(_ i: Int) -> Color { Self.colors[i % Self.colors.count] }
    static func label(_ f: Double) -> String { f < 1000 ? "\(Int(f.rounded()))Hz" : "\((f / 1000).formatted(.number.precision(.fractionLength(0...1))))kHz" }
    private func store(on: Bool = false) {
        prefs.set(.eqBands, try? JSONEncoder().encode(bands))
        if on, !Pref.equalizer.on { prefs.set(.equalizer, true) }
    }

    private var graph: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("FREQUENCY RESPONSE").font(.system(size: 11, design: .monospaced)).tracking(1)
                Spacer()
                if bands.indices.contains(chosen) { Text("\(Self.label(bands[chosen].frequency)) \(bands[chosen].gain.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) dB").font(.system(size: 11, design: .monospaced)) }
            }
            .foregroundStyle(Color(hex: 0x8A8A8E))
            EqGraph(bands: $bands, chosen: $chosen, output: prefs.number(.eqOutput), color: color) { store(on: true) }
                .frame(height: 280).background(Color(hex: 0x0B0B0C), in: RoundedRectangle(cornerRadius: 20))
            Text("Drag a node to shape the sound, pinch to change its width.").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.35))
        }
        .padding(16).background(Theme.field, in: RoundedRectangle(cornerRadius: 28))
    }

    private var card: some View {
        let band = $bands[chosen]
        func bind(_ path: WritableKeyPath<Band, Double>) -> Binding<Double> { Binding(get: { bands.indices.contains(chosen) ? bands[chosen][keyPath: path] : 0 }, set: { bands[chosen][keyPath: path] = $0; store(on: true) }) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Circle().fill(color(chosen)).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Self.label(band.wrappedValue.frequency)) node").type(18, .bold, em: -0.03)
                    Text("\(band.wrappedValue.kind.rawValue.lowercased()) · Q \(band.wrappedValue.q.formatted(.number.precision(.fractionLength(1)))) · \(band.wrappedValue.gain.formatted(.number.precision(.fractionLength(1)))) dB")
                        .type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Button { Haptic.tick(); bands[chosen].on.toggle(); store() } label: { MochySwitch(on: band.wrappedValue.on) }.accessibilityLabel("This node").accessibilityValue(band.wrappedValue.on ? "On" : "Off")
            }
            HStack(spacing: 8) {
                ForEach(Band.Kind.allCases, id: \.self) { kind in
                    let on = band.wrappedValue.kind == kind
                    Button { Haptic.tick(); bands[chosen].kind = kind; store(on: true) } label: {
                        Text(kind.rawValue).type(14, .semibold, em: -0.03).foregroundStyle(on ? .black : .white).frame(maxWidth: .infinity, minHeight: 44)
                            .background(on ? .white : Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            LabSlider(title: "Gain", value: bind(\.gain), range: -12...12, step: 0.1) { "\($0.formatted(.number.precision(.fractionLength(1)))) dB" }
            LabSlider(title: "Frequency", value: Binding(get: { log10(band.wrappedValue.frequency) }, set: { bands[chosen].frequency = pow(10, $0); store(on: true) }), range: log10(20)...log10(20000)) { Self.label(pow(10, $0)) }
            LabSlider(title: "Q", value: bind(\.q), range: 0.3...8, step: 0.1) { $0.formatted(.number.precision(.fractionLength(1))) }
            HStack(spacing: 10) {
                WideButton(title: "Add node", dark: true) {
                    guard bands.count < 16 else { return }
                    bands.append(Band(frequency: 700)); chosen = bands.count - 1; store()
                }
                WideButton(title: "Remove node", dark: true, red: true) {
                    guard bands.count > 1 else { return }
                    bands.remove(at: chosen); chosen = min(chosen, bands.count - 1); store()
                }
            }
        }
        .foregroundStyle(.white).padding(18).background(Theme.field, in: RoundedRectangle(cornerRadius: 28))
    }

    private var output: some View {
        LabSlider(title: "Output", value: Binding(get: { prefs.number(.eqOutput) }, set: { prefs.set(.eqOutput, $0) }), range: -12...6, step: 0.5) { "\($0.formatted(.number.precision(.fractionLength(1)))) dB" }
            .padding(18).background(Theme.field, in: RoundedRectangle(cornerRadius: 28)).padding(.top, 12)
    }
}

private struct EqGraph: View {
    @Binding var bands: [Band]
    @Binding var chosen: Int
    let output: Double
    let color: (Int) -> Color
    let changed: () -> Void
    @State private var held = false
    @State private var startQ: Double?
    private static let low = log10(20.0), high = log10(20000.0), most = 15.0

    private static func x(_ f: Double, _ w: CGFloat) -> CGFloat { 16 + (w - 32) * CGFloat((log10(f) - low) / (high - low)) }
    private static func y(_ db: Double, _ h: CGFloat) -> CGFloat { h / 2 - CGFloat(db / most) * (h / 2 - 16) }

    var body: some View {
        GeometryReader { geo in
            Canvas { c, size in
                var grid = Path()
                for db in [-12.0, -6, 0, 6, 12] { grid.move(to: CGPoint(x: 0, y: Self.y(db, size.height))); grid.addLine(to: CGPoint(x: size.width, y: Self.y(db, size.height))) }
                for f in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] { grid.move(to: CGPoint(x: Self.x(f, size.width), y: 0)); grid.addLine(to: CGPoint(x: Self.x(f, size.width), y: size.height)) }
                c.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 1)
                for f in [100.0, 1000, 10000] {
                    c.draw(Text(EqualizerView.label(f)).font(.system(size: 9, design: .monospaced)).foregroundColor(.white.opacity(0.3)), at: CGPoint(x: Self.x(f, size.width), y: size.height - 9))
                }
                let filters = bands.filter(\.on).map { Biquad($0, rate: 48000) }
                var curve = Path()
                for px in stride(from: 0, through: size.width, by: 2) {
                    let f = pow(10, Self.low + Double((px - 16) / (size.width - 32)) * (Self.high - Self.low))
                    let db = filters.reduce(output) { $0 + $1.gain(at: min(max(f, 10), 23000), rate: 48000) }
                    let p = CGPoint(x: px, y: Self.y(min(max(db, -Self.most), Self.most), size.height))
                    if px == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
                }
                var fill = curve
                fill.addLine(to: CGPoint(x: size.width, y: size.height / 2)); fill.addLine(to: CGPoint(x: 0, y: size.height / 2)); fill.closeSubpath()
                c.fill(fill, with: .color(.white.opacity(0.08)))
                c.stroke(curve, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                for (i, band) in bands.enumerated() {
                    let p = CGPoint(x: Self.x(band.frequency, size.width), y: Self.y(band.gain, size.height))
                    let r: CGFloat = i == chosen ? 9 : 6
                    if i == chosen { c.stroke(Path(ellipseIn: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26)), with: .color(color(i)), lineWidth: 1.5) }
                    c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color(i).opacity(band.on ? 1 : 0.35)))
                }
            }
            .contentShape(Rectangle())
            // Above the page's own scrolling, because nodes move up and down.
            .highPriorityGesture(DragGesture(minimumDistance: 3).onChanged { drag in
                if !held {
                    held = true
                    let from = drag.startLocation
                    chosen = bands.indices.min { a, b in
                        hypot(Self.x(bands[a].frequency, geo.size.width) - from.x, Self.y(bands[a].gain, geo.size.height) - from.y) <
                            hypot(Self.x(bands[b].frequency, geo.size.width) - from.x, Self.y(bands[b].gain, geo.size.height) - from.y)
                    } ?? 0
                    Haptic.tick()
                }
                guard bands.indices.contains(chosen) else { return }
                bands[chosen].frequency = min(max(pow(10, Self.low + Double((drag.location.x - 16) / (geo.size.width - 32)) * (Self.high - Self.low)), 20), 20000)
                bands[chosen].gain = min(max(Double((geo.size.height / 2 - drag.location.y) / (geo.size.height / 2 - 16)) * Self.most, -12), 12)
                changed()
            }.onEnded { _ in held = false })
            .simultaneousGesture(MagnifyGesture().onChanged { pinch in
                guard bands.indices.contains(chosen) else { return }
                if startQ == nil { startQ = bands[chosen].q }
                bands[chosen].q = min(max((startQ ?? 1.4) / Double(pinch.magnification), 0.3), 8)
                changed()
            }.onEnded { _ in startQ = nil })
        }
        .accessibilityElement()
        .accessibilityLabel("Frequency response")
        .accessibilityHint("Use the sliders below to change a node")
    }
}

/// A sideways row of capsules, the chosen one white.
struct Chips: View {
    let names: [String]
    let selected: String
    var dots: [Color] = []
    let pick: (String) -> Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                    let on = name == selected
                    Button { Haptic.tick(); pick(name) } label: {
                        HStack(spacing: 8) {
                            if dots.indices.contains(i) { Circle().fill(dots[i]).frame(width: 7, height: 7) }
                            Text(name).type(14, .semibold, em: -0.03)
                        }
                        .foregroundStyle(on ? .black : .white.opacity(0.85))
                        .padding(.horizontal, 16).frame(height: 38)
                        .background(on ? .white : Color(hex: 0x1C1C1E), in: Capsule())
                    }
                    .buttonStyle(PressBounce(scale: 0.95))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }
}

/// A named slider with its value on the right.
struct LabSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    let label: (Double) -> String
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).type(14, .semibold, em: -0.03)
                Spacer()
                Text(label(value)).type(14, .semibold, em: -0.03).monospacedDigit()
            }
            .foregroundStyle(.white)
            MochySlider(value: $value, range: range, step: step, height: 6).accessibilityLabel(title).accessibilityValue(label(value))
        }
    }
}
