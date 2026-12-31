import SwiftUI

/// A named curve. Mochy's own come from eq/data/EqPresets.kt.
struct EqPreset: Codable {
    var name: String
    var bands: [Band]
    /// Only the user's own keep one.
    var preamp: Double?

    init(name: String, bands: [Band], preamp: Double? = nil) { self.name = name; self.bands = bands; self.preamp = preamp }
    private init(_ name: String, _ gains: Double...) {
        self.init(name: name, bands: zip(Band.standard, gains).map { band, gain in var band = band; band.gain = gain; return band })
    }

    static let all: [EqPreset] = [
        .init("Flat", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0),
        .init("Acoustic", 4.5, 4.5, 3.5, 1, 1.5, 1.5, 3, 3.5, 3, 1.5),
        .init("Bass Booster", 5.5, 4.5, 3.5, 2.5, 1.2, 0, 0, 0, 0, 0),
        .init("Bass Reducer", -5.5, -4.5, -3.5, -2.5, -1.2, 0, 0, 0, 0, 0),
        .init("Classical", 4.5, 3.5, 3, 2.5, -1.5, -1.5, 0, 2, 3, 3.5),
        .init("Dance", 3.5, 6.5, 5, 0, 2, 3.5, 5, 4.5, 3.5, 0),
        .init("Deep", 5, 3.5, 1.5, 1, 3, 2.5, 1.5, -2, -3.5, -4.5),
        .init("Electronic", 4.5, 4, 1.5, 0, -2, 2, 1, 1.5, 4.5, 5),
        .init("Hip-Hop", 5, 4, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3),
        .init("Jazz", 4, 3, 1.5, 2, -1.5, -1.5, 0, 1.5, 3, 3.5),
        .init("Loudness", 6, 4, 0, 0, -2, 0, -1, -5, 5, 1),
        .init("Lounge", -3, -1.5, -0.5, 1.5, 4, 2.5, 0, -1.5, 2, 1),
        .init("Piano", 3, 2, 0, 2.5, 3, 1.5, 3.5, 4.5, 3, 3.5),
        .init("Pop", -1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5),
        .init("R&B", 2.5, 7, 5.5, 1.5, -2.5, -1.5, 2.5, 3, 3, 3.5),
        .init("Rock", 5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5),
        .init("Small Speakers", 5.5, 4, 3.5, 2.5, 1, 0, -1, -2, -3.5, -4),
        .init("Spoken Word", -3.5, -0.5, 0, 0.5, 3.5, 4.5, 5, 4, 2.5, 0),
        .init("Treble Booster", 0, 0, 0, 0, 0, 1, 2.5, 3.5, 4.5, 5.5),
        .init("Treble Reducer", 0, 0, 0, 0, 0, -1, -2.5, -3.5, -4.5, -5.5),
        .init("Vocal Booster", -1.5, -3, -3, 1.5, 3.5, 3.5, 3, 1.5, 0, -1.5),
    ]

    /// The ones the user saved.
    @MainActor static var own: [EqPreset] {
        get { UserDefaults.standard.data(forKey: Pref.eqPresets.rawValue).flatMap { try? JSONDecoder().decode([EqPreset].self, from: $0) } ?? [] }
        set { Prefs.shared.set(.eqPresets, try? JSONEncoder().encode(newValue)) }
    }
    @MainActor static func name(of bands: [Band]) -> String { (own + all).first { $0.bands == bands }?.name ?? "Custom" }

    /// The line under the switch.
    @MainActor static func status() -> String {
        guard Prefs.shared.on(.equalizer) else { return "Off" }
        let bands = Band.stored(), name = name(of: bands), fit = Pref.autoEqOn.on ? AutoEq.Fit.stored() : nil
        let flat = !bands.contains { $0.on && $0.gain != 0 }
        guard let fit else { return flat ? "On · Flat" : "On · \(name)" }
        return flat ? "On · \(fit.model)" : "On · \(name) + \(fit.model)"
    }
}

/// Source: ui/screens/equalizer/EqualizerScreen.kt.
struct EqualizerView: View {
    @State private var tab = "Graph"
    @State private var bands = Band.stored()
    @State private var chosen = 0
    @State private var job: PresetJob?
    /// The user's own preset that is picked. Changes go into it.
    @State private var mine = EqPreset.own.first { $0.bands == Band.stored() }?.name
    private let prefs = Prefs.shared
    private static let tabs = ["Graph", "Bands", "AutoEQ"]

    static func label(_ f: Double) -> String { f >= 10000 ? "\(Int(f / 1000))k" : f >= 1000 ? String(format: "%.1fk", f / 1000) : "\(Int(f))Hz" }
    static func gain(_ db: Double) -> String { (db > 0.04 ? "+" : db < -0.04 ? "−" : "") + String(format: "%.1f dB", abs(db)) }

    var body: some View {
        let on = prefs.on(.equalizer)
        SettingsPage(title: "Equalizer", back: "Audio Lab") { _ in
            // These also change what the line under the switch says.
            let _ = (prefs.list(.eqBands), prefs.list(.autoEq), prefs.on(.autoEqOn), prefs.list(.eqPresets))
            LabCard(padding: 10) { LabToggle("Equalizer", .equalizer, detail: EqPreset.status(), dot: true) }
            LabSegments(names: Self.tabs, selected: tab) { tab = $0 }.padding(.top, 14).padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 18) {
                    if tab == "AutoEQ" { AutoEqTab() } else {
                        presets
                        if tab == "Graph" { graph } else { sliders }
                    }
                }
                .id(tab).transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 36)), removal: .opacity))
                output
            }
            .animation(Motion.spring(0.9, 420), value: tab)
            .opacity(on ? 1 : 0.45).animation(.easeInOut(duration: 0.3), value: on)
        }
        .sheet(item: $job) { PresetSheet(job: $0) }
        .onChange(of: prefs.number(.eqOutput)) { _, new in
            if let i = EqPreset.own.firstIndex(where: { $0.name == mine }) { EqPreset.own[i].preamp = new }
        }
    }

    private func store() {
        if let i = EqPreset.own.firstIndex(where: { $0.name == mine }) { EqPreset.own[i].bands = bands }
        prefs.set(.eqBands, try? JSONEncoder().encode(bands))
        if !Pref.equalizer.on { prefs.set(.equalizer, true) }
    }

    // MARK: Presets

    private var presets: some View {
        let own = EqPreset.own.map(\.name), name = mine ?? EqPreset.name(of: bands)
        return VStack(alignment: .leading, spacing: 0) {
            LabSection("Presets") {
                LabAction("Reset", "refresh") { apply("Flat"); prefs.set(.eqOutput, 0.0) }
                if own.contains(name) { LabAction("Edit", "edit") { edit(name) } }
                LabAction("Save", "add") { edit("") }
            }
            Chips(names: (name == "Custom" ? ["Custom"] : []) + own + EqPreset.all.map(\.name), selected: name,
                  dot: { i in own.indices.contains(i - (name == "Custom" ? 1 : 0)) ? .white : nil },
                  hold: { if own.contains($0) { edit($0) } }) { apply($0) }
                .padding(.horizontal, -20)
        }
    }

    private func apply(_ name: String) {
        guard let preset = (EqPreset.own + EqPreset.all).first(where: { $0.name == name }) else { return }
        mine = EqPreset.own.contains { $0.name == name } ? name : nil
        bands = preset.bands
        if let preamp = preset.preamp { prefs.set(.eqOutput, preamp) }
        chosen = min(chosen, max(bands.count - 1, 0))
        store()
    }

    /// An empty name makes a new one.
    private func edit(_ name: String) {
        job = PresetJob(place: "Equalizer", icon: "equalizer", example: "My earbuds", name: name, taken: ["Custom"] + (EqPreset.own + EqPreset.all).map(\.name), save: { new in
            if let i = EqPreset.own.firstIndex(where: { $0.name == name }) { EqPreset.own[i].name = new } else { EqPreset.own.append(EqPreset(name: new, bands: bands, preamp: Pref.eqOutput.number)) }
            mine = new
        }, delete: name.isEmpty ? nil : { EqPreset.own.removeAll { $0.name == name }; mine = nil })
    }

    // MARK: Graph

    private var graph: some View {
        let order = bands.indices.sorted { bands[$0].frequency < bands[$1].frequency }
        let names = order.map { Self.label(bands[$0].frequency) }
        return VStack(alignment: .leading, spacing: 0) {
            LabSection("Graph editor")
            LabCard(padding: 12) {
                HStack {
                    Text("FREQUENCY RESPONSE").type(12, .bold, em: 0.1).foregroundStyle(Lab.soft)
                    Spacer()
                    if bands.indices.contains(chosen) {
                        Text("\(Self.label(bands[chosen].frequency)) \(Self.gain(bands[chosen].gain))").type(12, .bold).monospacedDigit().foregroundStyle(Self.color(chosen))
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 4)
                EqGraph(bands: $bands, chosen: $chosen, changed: store).padding(.top, 8).padding(.bottom, 10)
                Text("Drag a node to shape the sound · double-tap to add one").type(12, .regular).foregroundStyle(Lab.faint).padding(.horizontal, 6)
            }
            .padding(.bottom, 12)
            // Two nodes may stand at the same frequency, so the chosen one is found by its place.
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(order.enumerated()), id: \.offset) { place, i in
                        let on = i == chosen
                        Button { Haptic.tick(); chosen = i } label: {
                            HStack(spacing: 8) { Circle().fill(Self.color(i)).frame(width: 8, height: 8); Text(names[place]).type(14, .semibold, em: -0.02).monospacedDigit() }
                                .foregroundStyle(on ? .black : .white).padding(.horizontal, 16).frame(height: 38).background(on ? .white : Lab.chip, in: Capsule())
                        }
                        .buttonStyle(PressBounce(scale: 0.95)).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if bands.count < 16 {
                        Button { Haptic.tap(); add(at: widestGap, gain: 0) } label: { Ic("add", 18).foregroundStyle(.white).frame(width: 38, height: 38).background(Lab.chip, in: Circle()) }
                            .buttonStyle(PressBounce(scale: 0.95)).accessibilityLabel("Add a band")
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -20).padding(.bottom, 12)
            if bands.indices.contains(chosen) { node }
        }
    }

    static func color(_ i: Int) -> Color { Lab.nodes[i % Lab.nodes.count] }

    private func add(at frequency: Double, gain: Double) {
        guard bands.count < 16 else { return }
        bands.append(Band(frequency: frequency, gain: gain)); chosen = bands.count - 1; store()
    }
    /// The middle of the widest stretch without a node.
    private var widestGap: Double {
        let logs = (bands.map { log10($0.frequency) } + [log10(20), log10(20000)]).sorted()
        let gap = zip(logs, logs.dropFirst()).max { $0.1 - $0.0 < $1.1 - $1.0 }
        return gap.map { pow(10, ($0.0 + $0.1) / 2).rounded() } ?? 1000
    }

    private var node: some View {
        let band = bands[chosen]
        func bind(_ get: @escaping (Band) -> Double, _ set: @escaping (inout Band, Double) -> Void) -> Binding<Double> {
            Binding(get: { bands.indices.contains(chosen) ? get(bands[chosen]) : 0 }, set: { new in
                guard bands.indices.contains(chosen) else { return }
                set(&bands[chosen], new); store()
            })
        }
        return LabCard(padding: 18) {
            HStack(spacing: 10) {
                Circle().fill(Self.color(chosen)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Self.label(band.frequency)) node").type(20, .bold, em: -0.02).foregroundStyle(.white)
                    Text("\(band.kind.rawValue.lowercased()) · Q \(String(format: "%.1f", band.q)) · \(Self.gain(band.gain))").type(13, .regular).foregroundStyle(Lab.soft)
                }
                Spacer()
                Button { Haptic.tick(); bands[chosen].on.toggle(); store() } label: { MochySwitch(on: band.on) }.buttonStyle(.plain).accessibilityLabel("This node").accessibilityValue(band.on ? "On" : "Off")
            }
            .padding(.bottom, 16)
            HStack(spacing: 10) {
                ForEach(Band.Kind.allCases, id: \.self) { kind in
                    let on = band.kind == kind
                    Button { Haptic.tick(); bands[chosen].kind = kind; store() } label: {
                        Text(kind.rawValue).type(14, .semibold, em: -0.02).foregroundStyle(on ? .black : .white).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 46)
                            .background(on ? Lab.pale : .clear, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? .clear : Lab.line, lineWidth: 1)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.bottom, 18)
            VStack(spacing: 10) {
                LabSlider("GAIN", bind({ $0.gain }, { $0.gain = $1 }), -12...12, step: 0.1) { Self.gain($0) }
                LabSlider("FREQUENCY", bind({ log10($0.frequency) }, { $0.frequency = pow(10, $1).rounded() }), log10(20)...log10(20000)) { let f = pow(10, $0); return f >= 1000 ? String(format: "%.2f kHz", f / 1000) : "\(Int(f.rounded())) Hz" }
                LabSlider("Q", bind({ log10($0.q) }, { $0.q = pow(10, $1) }), -1...1) { String(format: "%.2f", pow(10, $0)) }
            }
            if bands.count > 1 {
                Button {
                    Haptic.tap()
                    bands.remove(at: chosen); chosen = max(chosen - 1, 0); store()
                } label: {
                    Text("Remove node").type(14, .semibold, em: -0.02).foregroundStyle(Lab.warn).frame(maxWidth: .infinity, minHeight: 44).background(Lab.row, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressBounce(scale: 0.98)).padding(.top, 14)
            }
        }
    }

    // MARK: Bands

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabSection("Bands")
            LabCard(padding: 12) {
                EqBands(bands: $bands, changed: store).padding(.bottom, 10)
                Text("Sweep across the sliders to draw a curve").type(12, .regular).foregroundStyle(Lab.faint).padding(.horizontal, 6)
            }
        }
    }

    private var output: some View {
        let _ = (prefs.list(.eqBands), prefs.list(.autoEq), prefs.on(.autoEqOn))
        let auto = prefs.on(.eqAuto)
        let fit = Pref.autoEqOn.on ? AutoEq.Fit.stored()?.filters ?? [] : []
        let room = auto ? Band.headroom(bands + fit) : 0
        let detail = !auto ? "Off: louder, but big boosts get squashed on loud songs" : room > 0.05 ? "Lowering by \(String(format: "%.1f", room)) dB, the limiter catches the rest" : "Nothing to lower, the limiter catches any peaks"
        return VStack(alignment: .leading, spacing: 0) {
            LabSection("Output")
            LabCard(padding: 16) {
                LabSlider("Preamp", .eqOutput, -12...6, step: 0.5) { Lab.signed($0) + " dB" }.padding(.bottom, 6)
                LabToggle("Auto preamp", .eqAuto, detail: detail)
            }
        }
    }
}

// MARK: The graph

/// Where frequencies and decibels are on a graph.
struct EqPlot {
    let size: CGSize
    var range = 12.0
    static let low = log10(20.0), high = log10(20000.0)
    var box: CGRect { CGRect(x: 30, y: 10, width: max(size.width - 40, 1), height: max(size.height - 34, 1)) }

    func x(_ f: Double) -> CGFloat { box.minX + box.width * CGFloat((log10(f) - Self.low) / (Self.high - Self.low)) }
    func y(_ db: Double) -> CGFloat { box.midY - CGFloat(db / range) * box.height / 2 }
    func frequency(_ x: CGFloat) -> Double { min(max(pow(10, Self.low + Double((x - box.minX) / box.width) * (Self.high - Self.low)), 20), 20000) }
    func gain(_ y: CGFloat) -> Double { min(max(Double((box.midY - y) / (box.height / 2)) * range, -range), range) }
    /// Whole tenths, and nothing at all near the middle.
    static func snap(_ db: Double) -> Double { abs(db) < 0.35 ? 0 : (db * 10).rounded() / 10 }

    func path(_ points: [(Double, Double)]) -> Path {
        Path { path in
            for (i, point) in points.enumerated() {
                let at = CGPoint(x: x(point.0), y: y(point.1))
                if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
            }
        }
    }

    func grid(_ context: GraphicsContext, _ labels: [(Double, String)] = [(12, "+12"), (6, "+6"), (0, "0"), (-6, "-6"), (-12, "-12")]) {
        func text(_ text: String) -> Text { Text(text).font(.custom(Inter.regular.rawValue, fixedSize: 10)).foregroundColor(Lab.faint) }
        for (db, label) in labels {
            context.line(CGPoint(x: box.minX, y: y(db)), CGPoint(x: box.maxX, y: y(db)), .white.opacity(label == "0" ? 0.16 : 0.06))
            context.draw(text(label), at: CGPoint(x: box.minX - 6, y: y(db)), anchor: .trailing)
        }
        for (f, label) in [(20.0, "20"), (50, "50"), (100, "100"), (200, "200"), (500, "500"), (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k"), (20000, "20k")] {
            context.line(CGPoint(x: x(f), y: box.minY), CGPoint(x: x(f), y: box.maxY), .white.opacity(0.06))
            context.draw(text(label), at: CGPoint(x: min(x(f), box.maxX - 9), y: box.maxY + 6), anchor: .top)
        }
    }
}

private struct EqGraph: View {
    @Binding var bands: [Band]
    @Binding var chosen: Int
    let changed: () -> Void
    @State private var held = false
    /// From the finger to the middle of the node it took.
    @State private var grip = CGSize.zero
    private static let steps = (0...150).map { pow(10, EqPlot.low + Double($0) / 150 * (EqPlot.high - EqPlot.low)) }

    var body: some View {
        GeometryReader { geo in
            let plot = EqPlot(size: geo.size)
            Canvas { context, size in draw(context, plot) }
                .background { LiveCurve() }
                .contentShape(Rectangle())
                .overlay { NodeTouch(hit: { nearest($0, plot, 30) != nil }, began: { grab($0, plot) }, moved: { move($0, plot) }, ended: { held = false }, tapped: { point in
                    if let hit = nearest(point, plot, 44) { Haptic.tick(); chosen = hit }
                }, doubled: { point in
                    guard nearest(point, plot, 30) == nil, bands.count < 16 else { return }
                    Haptic.tap()
                    bands.append(Band(frequency: plot.frequency(point.x).rounded(), gain: EqPlot.snap(plot.gain(point.y)))); chosen = bands.count - 1; changed()
                }) }
        }
        .frame(height: 300).background(Lab.stage).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lab.line, lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement().accessibilityLabel("Frequency response").accessibilityHint("Use the sliders below to change a node").accessibilityIdentifier("eq-graph")
    }

    private func nearest(_ point: CGPoint, _ plot: EqPlot, _ reach: CGFloat) -> Int? {
        func away(_ i: Int) -> CGFloat { hypot(plot.x(bands[i].frequency) - point.x, plot.y(bands[i].gain) - point.y) }
        return bands.indices.filter { away($0) < reach }.min { away($0) < away($1) }
    }
    private func grab(_ point: CGPoint, _ plot: EqPlot) {
        guard let hit = nearest(point, plot, 30) else { return }
        chosen = hit; held = true
        grip = CGSize(width: point.x - plot.x(bands[hit].frequency), height: point.y - plot.y(bands[hit].gain))
        Haptic.tick()
    }
    private func move(_ point: CGPoint, _ plot: EqPlot) {
        guard held, bands.indices.contains(chosen) else { return }
        let gain = EqPlot.snap(plot.gain(point.y - grip.height))
        if gain == 0, bands[chosen].gain != 0 { Haptic.tick() }
        bands[chosen].frequency = plot.frequency(point.x - grip.width).rounded()
        bands[chosen].gain = gain
        changed()
    }

    private func draw(_ context: GraphicsContext, _ plot: EqPlot) {
        plot.grid(context)
        let curves = bands.map { band -> [Double] in
            guard band.on, band.gain != 0 else { return Self.steps.map { _ in 0 } }
            let filter = Biquad(band, rate: 48000)
            return Self.steps.map { filter.gain(at: $0, rate: 48000) }
        }
        var inside = context
        inside.clip(to: Path(plot.box))
        for (i, curve) in curves.enumerated() where bands[i].on {
            let line = plot.path(Array(zip(Self.steps, curve))), light = i == chosen ? 1 : 0.55
            var area = line
            area.addLine(to: CGPoint(x: plot.box.maxX, y: plot.y(0))); area.addLine(to: CGPoint(x: plot.box.minX, y: plot.y(0))); area.closeSubpath()
            inside.fill(area, with: .color(EqualizerView.color(i).opacity(0.16 * light)))
            inside.stroke(line, with: .color(EqualizerView.color(i).opacity(0.75 * light)), lineWidth: 1.2)
        }
        let total = Self.steps.indices.map { step in (Self.steps[step], curves.reduce(0.0) { $0 + $1[step] }) }
        inside.stroke(plot.path(total), with: .color(.white), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        for (i, band) in bands.enumerated() {
            let at = CGPoint(x: plot.x(band.frequency), y: plot.y(band.gain)), picked = i == chosen
            let color = band.on ? EqualizerView.color(i) : Lab.faint, r: CGFloat = picked ? (held ? 11.5 : 8.5) : 6.5
            if picked { context.dot(at, r * 2.1, color.opacity(held ? 0.28 : 0.18)) }
            context.dot(at, r + 2, .black)
            context.dot(at, r, color)
            if picked { context.ring(at, r + 2, .white, 1.5) }
        }
    }
}

/// The song itself, faintly behind the curves.
private struct LiveCurve: View {
    @State private var bars = BarLevels()
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying || still)) { now in
            let levels = bars.step(to: now.date, count: 40, track: player.current, time: player.now, playing: player.isPlaying, stream: player.stream.tap)
            Canvas { context, size in
                let box = EqPlot(size: size).box, height = box.height * 0.55
                guard levels.contains(where: { $0 > 0.01 }) else { return }
                var line = Path()
                for (i, level) in levels.enumerated() {
                    let at = CGPoint(x: box.minX + box.width * CGFloat(i) / CGFloat(levels.count - 1), y: box.maxY - level * height)
                    if i == 0 { line.move(to: at) } else { line.addLine(to: at) }
                }
                var area = line
                area.addLine(to: CGPoint(x: box.maxX, y: box.maxY)); area.addLine(to: CGPoint(x: box.minX, y: box.maxY)); area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [.white.opacity(0.09), .white.opacity(0.01)]), startPoint: CGPoint(x: 0, y: box.maxY - height), endPoint: CGPoint(x: 0, y: box.maxY)))
                context.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
        }
    }
}

/// Takes the finger only where there is something to hold, so the page still scrolls everywhere else.
struct NodeTouch: UIViewRepresentable {
    let hit: (CGPoint) -> Bool
    let began: (CGPoint) -> Void
    let moved: (CGPoint) -> Void
    let ended: () -> Void
    var tapped: ((CGPoint) -> Void)?
    var doubled: ((CGPoint) -> Void)?

    func makeCoordinator() -> Hand { Hand(self) }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.touch = self }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(), hand = context.coordinator
        let hold = UILongPressGestureRecognizer(target: hand, action: #selector(Hand.hold))
        hold.minimumPressDuration = 0; hold.allowableMovement = .infinity; hold.delegate = hand
        view.addGestureRecognizer(hold)
        let tap = UITapGestureRecognizer(target: hand, action: #selector(Hand.tap))
        let double = UITapGestureRecognizer(target: hand, action: #selector(Hand.double))
        double.numberOfTapsRequired = 2
        view.addGestureRecognizer(tap); view.addGestureRecognizer(double)
        hand.taps = [tap, double]
        return view
    }

    final class Hand: NSObject, UIGestureRecognizerDelegate {
        var touch: NodeTouch
        var taps: [UIGestureRecognizer] = []
        init(_ touch: NodeTouch) { self.touch = touch }
        @objc func hold(_ g: UIGestureRecognizer) {
            switch g.state {
            case .began: touch.began(g.location(in: g.view))
            case .changed: touch.moved(g.location(in: g.view))
            default: touch.ended()
            }
        }
        @objc func tap(_ g: UIGestureRecognizer) { touch.tapped?(g.location(in: g.view)) }
        @objc func double(_ g: UIGestureRecognizer) { touch.doubled?(g.location(in: g.view)) }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { touch.hit(g.location(in: g.view)) }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { taps.contains(other) }
    }
}

// MARK: Bands

private struct EqBands: View {
    @Binding var bands: [Band]
    let changed: () -> Void
    @State private var active: Int?
    @State private var last: (column: Int, gain: Double)?

    var body: some View {
        let columns = bands.indices.sorted { bands[$0].frequency < bands[$1].frequency }
        GeometryReader { geo in
            Canvas { context, size in draw(context, size, columns) }
                .overlay { NodeTouch(hit: { _ in true }, began: { drag($0, geo.size, columns) }, moved: { drag($0, geo.size, columns) }, ended: { active = nil; last = nil }) }
        }
        .frame(height: 280).background(Lab.stage).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lab.line, lineWidth: 1).allowsHitTesting(false))
        .accessibilityElement(children: .ignore).accessibilityIdentifier("eq-bands").accessibilityLabel("Bands")
        .accessibilityChildren {
            ForEach(columns, id: \.self) { i in
                Text(EqualizerView.label(bands[i].frequency)).accessibilityValue(EqualizerView.gain(bands[i].gain)).accessibilityAdjustableAction { way in
                    bands[i].gain = min(max(bands[i].gain + (way == .increment ? 0.5 : -0.5), -12), 12); changed()
                }
            }
        }
    }

    private func drag(_ point: CGPoint, _ size: CGSize, _ columns: [Int]) {
        guard !columns.isEmpty else { return }
        let column = min(max(Int(point.x / size.width * CGFloat(columns.count)), 0), columns.count - 1)
        let share = ((point.y - 30) / (size.height - 60)).clamped
        let half = ((12 - Double(share) * 24) * 2).rounded() / 2, gain = abs(half) < 0.5 ? 0 : half
        if last?.column != column { Haptic.tick() }
        // A quick sweep skips columns. They get what lies between.
        if let last, abs(column - last.column) > 1 {
            for c in min(column, last.column) + 1..<max(column, last.column) {
                let t = Double(c - last.column) / Double(column - last.column)
                bands[columns[c]].gain = ((last.gain + (gain - last.gain) * t) * 2).rounded() / 2
            }
        }
        active = column; last = (column, gain)
        guard bands[columns[column]].gain != gain else { return }
        bands[columns[column]].gain = gain
        changed()
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ columns: [Int]) {
        guard !columns.isEmpty else { return }
        let top: CGFloat = 30, bottom = size.height - 30, wide = size.width / CGFloat(columns.count)
        func y(_ db: Double) -> CGFloat { top + CGFloat((12 - db) / 24) * (bottom - top) }
        func x(_ c: Int) -> CGFloat { wide * (CGFloat(c) + 0.5) }
        func text(_ text: String, _ color: Color) -> Text { Text(text).font(.custom(Inter.semibold.rawValue, fixedSize: 10)).foregroundColor(color) }
        context.line(CGPoint(x: 10, y: y(0)), CGPoint(x: size.width - 10, y: y(0)), .white.opacity(0.14), 1, dash: [6, 6])
        let points = columns.enumerated().map { CGPoint(x: x($0), y: y(bands[$1].gain)) }
        context.stroke(Path { path in
            path.move(to: points[0])
            for k in points.indices.dropLast() {
                let p0 = points[max(k - 1, 0)], p1 = points[k], p2 = points[k + 1], p3 = points[min(k + 2, points.count - 1)]
                path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6), control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
            }
        }, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        for (c, i) in columns.enumerated() {
            let band = bands[i], held = c == active, color = band.on ? EqualizerView.color(i) : Lab.faint, at = y(band.gain)
            context.fill(Path(roundedRect: CGRect(x: x(c) - 2, y: top, width: 4, height: bottom - top), cornerRadius: 2), with: .color(.white.opacity(0.08)))
            context.fill(Path(roundedRect: CGRect(x: x(c) - 2, y: min(at, y(0)), width: 4, height: abs(at - y(0))), cornerRadius: 2), with: .color(color.opacity(band.on ? 0.9 : 0.4)))
            let thumb = held ? CGSize(width: 28, height: 14) : CGSize(width: 24, height: 12)
            context.fill(Path(roundedRect: CGRect(x: x(c) - thumb.width / 2, y: at - thumb.height / 2, width: thumb.width, height: thumb.height), cornerRadius: thumb.height / 2), with: .color(.white))
            let value = (band.gain > 0 ? "+" : "") + (band.gain == band.gain.rounded() ? "\(Int(band.gain))" : String(format: "%.1f", band.gain))
            context.draw(text(value, held ? .white : Lab.soft), at: CGPoint(x: x(c), y: top - 8), anchor: .bottom)
            context.draw(text(EqualizerView.label(band.frequency).replacingOccurrences(of: "Hz", with: ""), Lab.faint), at: CGPoint(x: x(c), y: bottom + 9), anchor: .top)
        }
    }
}

// MARK: AutoEQ

/// Source: ui/screens/equalizer/AutoEqTab.kt.
private struct AutoEqTab: View {
    @State private var fit = AutoEq.Fit.stored()
    @State private var models: [AutoEq.Model] = []
    @State private var failed: String?
    @State private var query = ""
    @State private var open: String?
    /// The profile that is loading.
    @State private var busy: String?
    @State private var error: String?
    @State private var tuning: Task<Void, Never>?
    private let prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            correction
            if let fit { headphones(fit) }
            database
        }
        .task { if models.isEmpty { await load() } }
    }

    private func load(fresh: Bool = false) async {
        failed = nil
        do { models = try await AutoEq.models(fresh: fresh) } catch { failed = error.localizedDescription }
    }

    private func pick(_ model: AutoEq.Model, _ entry: AutoEq.Entry) {
        busy = entry.path; error = nil
        Task {
            do {
                let new = try await AutoEq.fit(model, entry)
                // Another one may have been tapped meanwhile.
                guard busy == entry.path else { return }
                keep(new)
                prefs.set(.autoEqOn, true); prefs.set(.equalizer, true)
            } catch { if busy == entry.path { self.error = "Couldn't load “\(model.name)”" } }
            if busy == entry.path { busy = nil }
        }
    }
    private func keep(_ new: AutoEq.Fit?) { withAnimation(Motion.fade) { fit = new }; prefs.set(.autoEq, new.flatMap { try? JSONEncoder().encode($0) }) }

    private func tune(_ change: (inout AutoEq.Fit) -> Void) {
        guard var new = fit else { return }
        change(&new)
        let wish = new
        fit = wish
        tuning?.cancel()
        tuning = Task {
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            var done = wish
            done.filters = await Task.detached { wish.fitted() }.value
            guard !Task.isCancelled else { return }
            keep(done)
        }
    }

    private var correction: some View {
        LabCard(padding: 12) {
            HStack(spacing: 10) {
                Text("HEADPHONE CORRECTION").type(12, .bold, em: 0.1).foregroundStyle(Lab.soft).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                ForEach([("Original", 0x6B9BF2), ("Target", 0x9A9AA0), ("Corrected", 0xF28BA8)], id: \.0) { name, color in
                    HStack(spacing: 4) { Circle().fill(Color(hex: UInt32(color))).frame(width: 7, height: 7); Text(name).type(11, .regular).foregroundStyle(Lab.soft).fixedSize() }
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            CorrectionGraph(fit: fit).padding(.top, 8)
            if fit == nil { Text("Pick your headphones below").type(12, .regular).foregroundStyle(Lab.faint).padding(.top, 10).padding(.leading, 6) }
            if let error { Text(error).type(13, .regular).foregroundStyle(Lab.warn).padding(.top, 10).padding(.leading, 6) }
        }
    }

    private func headphones(_ fit: AutoEq.Fit) -> some View {
        let can = !fit.curve.isEmpty
        let tag = fit.path.contains("in-ear") ? "IEM" : fit.path.contains("earbud") ? "BUD" : ""
        return LabCard(padding: 16) {
            HStack(spacing: 12) {
                Ic("headset_applemusic", 20).foregroundStyle(.white).frame(width: 40, height: 40).background(Color(hex: 0x2C2C2E), in: Circle())
                    .overlay(alignment: .bottom) { Text(tag).type(7, .bold).foregroundStyle(.white).padding(.bottom, 2) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(fit.model).type(17, .bold, em: -0.02).foregroundStyle(.white)
                    Text("by \(fit.source) · \(fit.filters.count) filter\(fit.filters.count == 1 ? "" : "s")").type(12, .regular).foregroundStyle(Lab.soft)
                }
                .lineLimit(1)
            }
            .padding(.bottom, 8)
            LabToggle("Apply correction", .autoEqOn).padding(.bottom, 10)
            VStack(alignment: .leading, spacing: 0) {
                LabSection("Filter bands")
                Chips(names: [5, 8, 10, 15].map { "\($0) bands" }, selected: "\(fit.count) bands", inset: 16) { name in tune { $0.count = Int(name.prefix { $0.isNumber }) ?? 10 } }.padding(.horizontal, -16).padding(.bottom, 12)
                LabSection("Correct up to")
                Chips(names: ["10 kHz", "16 kHz", "20 kHz"], selected: "\(Int(fit.most / 1000)) kHz", inset: 16) { name in tune { $0.most = (Double(name.prefix(2)) ?? 16) * 1000 } }.padding(.horizontal, -16).padding(.bottom, 12)
                LabSlider("Bass", Binding(get: { fit.bass }, set: { new in tune { $0.bass = new } }), -6...6, step: 1) { Lab.signed($0, 0) + " dB" }.padding(.bottom, 6)
                LabSlider("Tilt", Binding(get: { fit.tilt }, set: { new in tune { $0.tilt = (new * 10).rounded() / 10 } }), -1...1, step: 0.1) { Lab.signed($0) + " dB/oct" }
            }
            .opacity(can ? 1 : 0.4).disabled(!can)
            HStack {
                if !fit.isPublished { LabAction("Use AutoEq's fit", "refresh", on: can) { tune { $0.count = 10; $0.most = 16000; $0.bass = 0; $0.tilt = 0 } } }
                Spacer()
                LabAction("Remove", "close") { tuning?.cancel(); keep(nil) }
            }
            .padding(.top, 10)
        }
    }

    private var database: some View {
        LabCard {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Database").type(17, .bold, em: -0.02).foregroundStyle(.white)
                    Text("AutoEq · measured by reviewers").type(12, .regular).foregroundStyle(Lab.soft)
                }
                Spacer()
                if !models.isEmpty { Text("\(models.count.formatted()) models").type(13, .semibold).foregroundStyle(Lab.soft) }
            }
            .padding(.horizontal, 4).padding(.bottom, 12)
            HStack {
                TextField("Search model", text: $query, prompt: Text("Search model (e.g. HD 600)").foregroundStyle(Lab.faint)).type(15, .regular).foregroundStyle(.white)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).accessibilityIdentifier("autoeq-search")
                if !query.isEmpty { Button { query = "" } label: { Ic("close", 18).foregroundStyle(Lab.soft).frame(width: 34, height: 44) }.accessibilityLabel("Clear search") }
            }
            .padding(.horizontal, 16).frame(height: 48).background(Lab.row, in: Capsule()).padding(.bottom, 10)
            list.frame(maxWidth: .infinity).frame(height: 420).background(Lab.stage).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lab.line, lineWidth: 1).allowsHitTesting(false))
        }
    }

    @ViewBuilder private var list: some View {
        let found = AutoEq.search(models, query)
        if let failed, models.isEmpty {
            VStack(spacing: 12) {
                Text(failed).type(14, .regular).foregroundStyle(Lab.soft).multilineTextAlignment(.center)
                LabAction("Try again", "refresh") { Task { await load(fresh: true) } }
            }
            .padding(24)
        } else if models.isEmpty {
            ProgressView().tint(.white)
        } else if found.isEmpty {
            Text("No headphones match “\(query)”").type(14, .regular).foregroundStyle(Lab.soft).padding(24)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(found) { row($0) } }
            }
            .id(query)
        }
    }

    private func row(_ model: AutoEq.Model) -> some View {
        let one = model.entries.count == 1 ? model.entries.first : nil
        return VStack(spacing: 0) {
            Button {
                Haptic.tick()
                if let one { pick(model, one) } else { withAnimation(.easeInOut(duration: 0.2)) { open = open == model.name ? nil : model.name } }
            } label: {
                HStack(spacing: 12) {
                    Ic("headset_applemusic", 18).foregroundStyle(Lab.soft)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.name).type(15, .semibold, em: -0.02).foregroundStyle(.white)
                        Text(one?.source ?? "\(model.entries.count) profiles").type(12, .regular).foregroundStyle(Lab.soft)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if let one { mark(one) } else { Ic("navigate_next", 18).foregroundStyle(Lab.faint).rotationEffect(.degrees(open == model.name ? 90 : 0)) }
                }
                .padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
            }
            .buttonStyle(RowPress())
            if open == model.name {
                ForEach(model.entries, id: \.path) { entry in
                    Button { Haptic.tick(); pick(model, entry) } label: {
                        HStack { Text(entry.source).type(13, .regular).foregroundStyle(.white).lineLimit(1); Spacer(); mark(entry) }
                            .padding(.horizontal, 12).padding(.vertical, 10).background(entry.path == fit?.path ? Color(hex: 0x34343A) : Lab.row, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain).padding(.leading, 44).padding(.trailing, 10).padding(.bottom, 4)
                }
            }
        }
    }

    @ViewBuilder private func mark(_ entry: AutoEq.Entry) -> some View {
        if busy == entry.path { ProgressView().controlSize(.small).tint(.white) } else if entry.path == fit?.path { Ic("check", 18).foregroundStyle(.white) }
    }
}

private struct CorrectionGraph: View {
    let fit: AutoEq.Fit?

    var body: some View {
        Canvas { context, size in
            guard let fit, !fit.curve.isEmpty else { return EqPlot(size: size, range: 15).grid(context, [-15, -10, -5, 0, 5, 10, 15].map { (Double($0), "\($0)") }) }
            let f = fit.curve.map { $0[0] }, raw = fit.curve.map { $0[1] }, target = fit.target
            let filters = fit.filters.map { Biquad($0, rate: 48000) }
            let corrected = f.indices.map { i in raw[i] + filters.reduce(0.0) { $0 + $1.gain(at: f[i], rate: 48000) } }
            func middle(_ values: [Double]) -> Double { let some = f.indices.filter { (300...3000).contains(f[$0]) }; return some.isEmpty ? 0 : some.reduce(0.0) { $0 + values[$1] } / Double(some.count) }
            let level = middle(target), shifted = [raw, corrected].map { line in let off = level - middle(line); return line.map { $0 + off } }
            let all = target + shifted[0] + shifted[1]
            let low = ((all.min() ?? -10) / 5).rounded(.down) * 5 - 5, high = ((all.max() ?? 10) / 5).rounded(.up) * 5 + 5
            let centre = (low + high) / 2, step = high - low > 40 ? 10.0 : 5.0
            let plot = EqPlot(size: size, range: (high - low) / 2)
            plot.grid(context, stride(from: (low / step).rounded(.up) * step, through: high, by: step).map { ($0 - centre, "\(Int($0))") })
            var inside = context
            inside.clip(to: Path(plot.box))
            func line(_ values: [Double]) -> Path { plot.path(Array(zip(f, values.map { $0 - centre }))) }
            inside.stroke(line(target), with: .color(Lab.soft), style: StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
            inside.stroke(line(shifted[0]), with: .color(Color(hex: 0x6B9BF2)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            inside.stroke(line(shifted[1]), with: .color(Lab.pink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        .frame(height: 230).background(Lab.stage).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lab.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}
