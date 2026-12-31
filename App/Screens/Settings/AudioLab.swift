import SwiftUI

/// Source: ui/screens/audiolab/AudioLabScreen.kt.
struct AudioLabView: View {
    @Environment(Router.self) private var router
    @State private var route = AudioRoute.now()
    private let prefs = Prefs.shared
    private static let sketch = Color(hex: 0x6A6A70)

    var body: some View {
        LabPage(LabHeading(first: "Audio", second: "Lab")) { VStack(spacing: 12) {
            big("Equalizer", curve, on: prefs.on(.equalizer), .equalizer) { EqSketch() }
            big("Audio Effect", effects, on: effects != "ALL OFF", .audioFX) {
                Text("FX").font(.system(size: 128, weight: .ultraLight)).italic().foregroundStyle(Self.sketch).fixedSize()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).offset(x: 18, y: 4)
            }
            small("Transition", prefs.text(.transition).uppercased(), .transition) { FadeSketch().stroke(Self.sketch.opacity(prefs.text(.transition) != "Off" ? 1 : 0.4), style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 42, height: 38) }
            small("Audio Pass", route.external ? route.name.uppercased() : "NOT CONNECTED", .audioPass) { PlugSketch().stroke(Self.sketch.opacity(route.external ? 1 : 0.4), lineWidth: 2).frame(width: 58, height: 26) }
        } }
        .onAppear { route = .now() }
    }

    private var curve: String {
        let _ = (prefs.list(.eqBands), prefs.list(.autoEq), prefs.on(.autoEqOn))
        guard prefs.on(.equalizer) else { return "OFF" }
        let name = EqPreset.name(of: Band.stored()), fit = Pref.autoEqOn.on ? AutoEq.Fit.stored()?.model : nil
        return (fit.map { "\(name) · \($0)" } ?? name).uppercased()
    }

    private var effects: String {
        let on = AudioFXView.active.map { $0.uppercased() }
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
