import SwiftUI

/// Interactive 3D Sims room editor: drag sound objects and listener head in a 2D room projection,
/// switch HRTF room presets, wall materials, and individual source gain/height/mute/solo.
struct StageRoomView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var selectedID: Int? = 0
    @State private var draggingListener = false
    @State private var levels: [Float] = [Float](repeating: 0, count: Int(MOCHY_STAGE_KIND_COUNT))
    private let store = StageStore.shared

    var body: some View {
        let settings = store.settings
        LabPage(LabHeading(first: "3D", second: "Sims", sizes: (44, 80), dim: (true, false),
                           note: store.hrtfLoaded ? "HRTF binaural room · \(String(format: "%.1f×%.1f m", settings.box.width, settings.box.depth))" : "HRTF table unavailable")) {
            LabCard(padding: 12) {
                Button {
                    Haptic.tick()
                    store.setEnabled(!settings.enabled)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Enable 3D Sims").type(16, .semibold).foregroundStyle(.white)
                            Text("Places vocals, instruments, ambience, and sub in a virtual room around your head.")
                                .type(12, .medium).foregroundStyle(Lab.soft)
                        }
                        Spacer()
                        MochySwitch(on: settings.enabled)
                    }
                    .padding(6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 14)

            Chips(names: StagePresets.all.map(\.name),
                  selected: StagePresets.all.first { $0.id == settings.presetID }?.name ?? "",
                  inset: 20) { picked in
                if let preset = StagePresets.all.first(where: { $0.name == picked }) {
                    Haptic.tick()
                    store.applyPreset(preset)
                }
            }
            .padding(.horizontal, -20).padding(.bottom, 14)

            roomCanvas
                .padding(.bottom, 14)

            if let idx = store.settings.objects.firstIndex(where: { $0.id == selectedID }) {
                selectedObjectCard(index: idx)
                    .padding(.bottom, 14)
            }

            roomControls
        }
        .task {
            while !Task.isCancelled {
                if let latest = player.stream.tap.stageLevels() { levels = latest }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private var roomCanvas: some View {
        let settings = store.settings
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let inset: CGFloat = 24
            let innerW = w - inset * 2, innerH = h - inset * 2
            func point(_ x: Float, _ z: Float) -> CGPoint {
                CGPoint(x: inset + CGFloat((x + 1) * 0.5) * innerW,
                        y: inset + CGFloat((1 - z) * 0.5) * innerH)
            }
            return ZStack {
                RoundedRectangle(cornerRadius: 24).fill(Color(hex: 0x111114))
                    .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.12), lineWidth: 1) }

                // Subtle room grid + walls indicator
                Canvas { ctx, size in
                    let grid = Path { p in
                        for i in 1..<4 {
                            let gx = inset + innerW * CGFloat(i) / 4
                            let gy = inset + innerH * CGFloat(i) / 4
                            p.move(to: CGPoint(x: gx, y: inset)); p.addLine(to: CGPoint(x: gx, y: h - inset))
                            p.move(to: CGPoint(x: inset, y: gy)); p.addLine(to: CGPoint(x: w - inset, y: gy))
                        }
                    }
                    ctx.stroke(grid, with: .color(.white.opacity(0.06)), lineWidth: 1)
                    let wallRect = CGRect(x: inset, y: inset, width: innerW, height: innerH)
                    ctx.stroke(Path(roundedRect: wallRect, cornerRadius: 12), with: .color(.white.opacity(0.16)), lineWidth: 1.5)
                }

                // Sound source dots
                ForEach(settings.objects) { obj in
                    let p = point(obj.x, obj.z)
                    let lvl = levels.indices.contains(obj.source.slotIndex) ? CGFloat(levels[obj.source.slotIndex]) : 0
                    let selected = selectedID == obj.id
                    let color = Color(hex: obj.source.colorHex)
                    ZStack {
                        Circle().fill(color.opacity(obj.muted ? 0.05 : 0.22 + lvl * 0.4))
                            .frame(width: 28 + lvl * 28, height: 28 + lvl * 28)
                        Circle().fill(obj.muted ? Color.gray.opacity(0.4) : color)
                            .frame(width: selected ? 20 : 15, height: selected ? 20 : 15)
                            .overlay { Circle().strokeBorder(.white, lineWidth: selected ? 2.5 : 0) }
                        Text(obj.source.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .offset(y: 19)
                    }
                    .position(p)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                selectedID = obj.id
                                let nx = Float(((val.location.x - inset) / max(innerW, 1)) * 2 - 1)
                                let nz = Float(1 - ((val.location.y - inset) / max(innerH, 1)) * 2)
                                if let i = store.settings.objects.firstIndex(where: { $0.id == obj.id }) {
                                    store.settings.presetID = nil
                                    store.settings.objects[i].x = min(max(nx, -1), 1)
                                    store.settings.objects[i].z = min(max(nz, -1), 1)
                                }
                            }
                    )
                }

                // Listener head
                let lp = point(settings.listener.x, settings.listener.z)
                ZStack {
                    Circle().fill(.white.opacity(0.18)).frame(width: 34, height: 34)
                    Image(systemName: "arrowtriangle.up.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(Double(settings.listener.yaw)))
                }
                .position(lp)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let nx = Float(((val.location.x - inset) / max(innerW, 1)) * 2 - 1)
                            let nz = Float(1 - ((val.location.y - inset) / max(innerH, 1)) * 2)
                            store.settings.presetID = nil
                            store.settings.listener.x = min(max(nx, -0.95), 0.95)
                            store.settings.listener.z = min(max(nz, -0.95), 0.95)
                        }
                )
            }
        }
        .frame(height: 290)
    }

    private func selectedObjectCard(index: Int) -> some View {
        let obj = store.settings.objects[index]
        return LabCard {
            HStack {
                Circle().fill(Color(hex: obj.source.colorHex)).frame(width: 10, height: 10)
                Text(obj.source.rawValue).type(16, .bold).foregroundStyle(.white)
                Spacer()
                pillToggle("Mute", on: obj.muted) { store.settings.objects[index].muted.toggle() }
                pillToggle("Solo", on: obj.solo) { store.settings.objects[index].solo.toggle() }
            }
            .padding(.bottom, 8)
            LabPanel {
                LabSlider("Gain", Binding(
                    get: { Double(store.settings.objects[index].levelDb) },
                    set: { store.settings.objects[index].levelDb = Float($0) }
                ), -18...12, step: 0.5) { Lab.signed($0) + " dB" }
                LabSlider("Elevation", Binding(
                    get: { Double(store.settings.objects[index].y) },
                    set: { store.settings.objects[index].y = Float($0) }
                ), 0...1, step: 0.02, label: Lab.percent)
                if obj.source == .ambience {
                    LabSlider("Spread width", Binding(
                        get: { Double(store.settings.objects[index].width) },
                        set: { store.settings.objects[index].width = Float($0) }
                    ), 0...1, step: 0.02, label: Lab.percent)
                }
            }
        }
    }

    private func pillToggle(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: {
            Text(title).type(11.5, .bold).foregroundStyle(on ? .black : .white)
                .padding(.horizontal, 12).frame(height: 28)
                .background(on ? .white : .white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var roomControls: some View {
        LabCard {
            LabCaption("Room acoustics")
            LabSegments(names: StageWalls.allCases.map(\.rawValue), selected: store.settings.walls.rawValue, height: 38) { picked in
                if let w = StageWalls(rawValue: picked) { store.settings.walls = w; store.settings.presetID = nil }
            }
            .padding(.bottom, 10)
            LabPanel {
                LabSlider("Room size", Binding(
                    get: { Double(store.settings.roomSize) },
                    set: { store.settings.roomSize = Float($0); store.settings.presetID = nil }
                ), 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Room reflections", Binding(
                    get: { Double(store.settings.roomAmount) },
                    set: { store.settings.roomAmount = Float($0); store.settings.presetID = nil }
                ), 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Head rotation (Yaw)", Binding(
                    get: { Double(store.settings.listener.yaw) },
                    set: { store.settings.listener.yaw = Float($0) }
                ), -180...180, step: 1) { "\(Int($0))°" }
                LabSlider("Output level", Binding(
                    get: { Double(store.settings.levelDb) },
                    set: { store.settings.levelDb = Float($0) }
                ), -12...12, step: 0.5) { Lab.signed($0) + " dB" }
            }
            .padding(.bottom, 10)
            LabCaption("On speakers")
            LabSegments(names: StageSpeakers.allCases.map(\.rawValue), selected: store.settings.onSpeakers.rawValue, height: 38) { picked in
                if let mode = StageSpeakers(rawValue: picked) { store.settings.onSpeakers = mode }
            }
        }
    }
}
