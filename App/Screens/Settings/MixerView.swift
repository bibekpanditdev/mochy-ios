import SwiftUI

/// Multi-bus Sound Mixer UI: 13 native C++ FX plugins, bus routing, LUFS loudness meter, and LiveProg EEL2 DSP scripts.
struct MixerView: View {
    @Environment(Router.self) private var router
    @State private var selectedBusID = 0
    @State private var addingToBus: Int?
    @State private var editingSlot: MixSlot?
    @State private var loudness: (m: Float, s: Float, i: Float, r: Float, tp: Float) = (-70, -70, -70, 0, -70)
    private let store = MixerStore.shared

    private var allBuses: [MixBus] { store.state.buses + [store.state.master] }
    private var activeBus: MixBus {
        allBuses.first { $0.id == selectedBusID } ?? store.state.buses[0]
    }

    var body: some View {
        LabPage(LabHeading(first: "Sound", second: "Mixer", sizes: (44, 74), dim: (true, false),
                           note: "\(store.state.buses.count) buses · \(store.state.effectCount) effects · EEL2 LiveProg")) {
            LabCard(padding: 12) {
                Button {
                    Haptic.tick()
                    store.setEnabled(!store.state.enabled)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Enable Sound Mixer").type(16, .semibold).foregroundStyle(.white)
                            Text("Parallel buses, 13 studio FX, EBU R128 loudness meter, and live EEL2 DSP scripts.")
                                .type(12, .medium).foregroundStyle(Lab.soft)
                        }
                        Spacer()
                        MochySwitch(on: store.state.enabled)
                    }
                    .padding(6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 14)

            loudnessBar
                .padding(.bottom, 14)

            busStripSelector
                .padding(.bottom, 14)

            busEditor(activeBus)
        }
        .sheet(item: Binding(
            get: { addingToBus.map(BusPickerID.init) },
            set: { addingToBus = $0?.id }
        )) { item in
            AddFXSheet(busID: item.id)
        }
        .sheet(item: $editingSlot) { slot in
            FXSlotEditorSheet(slotUID: slot.uid)
        }
        .onAppear { store.setMetering(true) }
        .onDisappear { store.setMetering(false) }
        .task {
            while !Task.isCancelled {
                let l = store.readLoudness()
                loudness = (l.momentary, l.shortTerm, l.integrated, l.range, l.truePeak)
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private struct BusPickerID: Identifiable { let id: Int }

    private var loudnessBar: some View {
        LabCard(padding: 14) {
            HStack {
                Text("LOUDNESS (LUFS)").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(Lab.faint)
                Spacer()
                Button("Reset") { Haptic.tick(); store.resetLoudness() }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            }
            .padding(.bottom, 8)
            HStack(spacing: 8) {
                meterPill("MOMENTARY", loudness.m, "LUFS")
                meterPill("INTEGRATED", loudness.i, "LUFS")
                meterPill("TRUE PEAK", loudness.tp, "dBTP")
            }
        }
    }

    private func meterPill(_ label: String, _ value: Float, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(Lab.faint)
            Text(value < -65 ? "–∞" : String(format: "%.1f", value))
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundStyle(value > -0.5 && unit == "dBTP" ? Color(hex: 0xFF6961) : .white)
            Text(unit).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(Lab.soft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(Lab.row, in: RoundedRectangle(cornerRadius: 12))
    }

    private var busStripSelector: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(allBuses) { bus in
                    let selected = bus.id == activeBus.id
                    Button { Haptic.tick(); selectedBusID = bus.id } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: bus.mute ? 0x6E6E72 : bus.solo ? 0xF2C94C : 0x34C759)).frame(width: 7, height: 7)
                            Text(bus.name).type(13.5, .bold)
                            if !bus.slots.isEmpty {
                                Text("\(bus.slots.count)").font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5).background(.black.opacity(0.25), in: Capsule())
                            }
                        }
                        .foregroundStyle(selected ? .black : .white)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(selected ? .white : Color(hex: 0x222226), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if store.state.buses.count < Int(MOCHY_FX_MAX_BUSES) {
                    Button { Haptic.tap(); store.addBus() } label: {
                        HStack(spacing: 4) { Ic("add", 14); Text("Bus").type(13, .semibold) }
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 12).frame(height: 36)
                            .background(.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(PressBounce())
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden).padding(.horizontal, -20)
    }

    private func busEditor(_ bus: MixBus) -> some View {
        VStack(spacing: 14) {
            LabCard {
                HStack {
                    Text(bus.name).type(18, .bold).foregroundStyle(.white)
                    Spacer()
                    pill("Mute", bus.mute) { store.setBusControl(id: bus.id, gainDb: bus.gainDb, pan: bus.pan, mute: !bus.mute, solo: bus.solo) }
                    if !bus.isMaster {
                        pill("Solo", bus.solo) { store.setBusControl(id: bus.id, gainDb: bus.gainDb, pan: bus.pan, mute: bus.mute, solo: !bus.solo) }
                        if store.state.buses.count > 1 {
                            Button {
                                Haptic.tap()
                                store.removeBus(id: bus.id)
                                selectedBusID = store.state.buses.first?.id ?? 0
                            } label: { Ic("delete", 16).foregroundStyle(Color(hex: 0xFF6961)).frame(width: 30, height: 30) }
                        }
                    }
                }
                .padding(.bottom, 10)

                LabPanel {
                    LabSlider("Gain", Binding(
                        get: { Double(bus.gainDb) },
                        set: { store.setBusControl(id: bus.id, gainDb: Float($0), pan: bus.pan, mute: bus.mute, solo: bus.solo) }
                    ), -24...12, step: 0.5) { Lab.signed($0) + " dB" }
                    LabSlider("Pan", Binding(
                        get: { Double(bus.pan) },
                        set: { store.setBusControl(id: bus.id, gainDb: bus.gainDb, pan: Float($0), mute: bus.mute, solo: bus.solo) }
                    ), -1...1, step: 0.02) { v in
                        abs(v) < 0.02 ? "Center" : v < 0 ? "L \(Int(abs(v) * 100))%" : "R \(Int(v * 100))%"
                    }
                }

                if !bus.isMaster {
                    Button { Haptic.tick(); store.setBusSongIn(id: bus.id, songIn: !bus.songIn) } label: {
                        HStack {
                            Text("Receive song input").type(14, .semibold).foregroundStyle(.white)
                            Spacer()
                            MochySwitch(on: bus.songIn)
                        }
                        .padding(.top, 10).padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)

                    LabCaption("Bus focus")
                    LabSegments(names: BusFocus.allCases.map(\.rawValue), selected: bus.focus.rawValue, height: 34) { picked in
                        if let f = BusFocus(rawValue: picked) { store.setBusFocus(id: bus.id, focus: f) }
                    }
                    .padding(.bottom, 6)

                    LabCaption("Sends")
                    LabPanel {
                        ForEach(allBuses.filter { store.state.canSend(from: bus.id, to: $0.id) }) { dest in
                            LabSlider("To \(dest.name)", Binding(
                                get: { Double(bus.sends[dest.id] ?? 0) },
                                set: { store.setSend(from: bus.id, to: dest.id, level: Float($0)) }
                            ), 0...1, step: 0.02, label: Lab.percent)
                        }
                    }
                }
            }

            LabCard {
                HStack {
                    Text("Effects chain").type(17, .bold).foregroundStyle(.white)
                    Spacer()
                    LabAction("Add effect", "add") { addingToBus = bus.id }
                }
                .padding(.bottom, 10)

                if bus.slots.isEmpty {
                    LabNote("No effects on \(bus.name). Tap Add effect for studio FX or a LiveProg EEL2 script.")
                } else {
                    VStack(spacing: 8) {
                        ForEach(bus.slots) { slot in
                            slotRow(slot)
                        }
                    }
                }
            }
        }
    }

    private func slotRow(_ slot: MixSlot) -> some View {
        let name = slot.isScript ? (slot.scriptName ?? "LiveProg Script") : (store.descriptor(for: slot.kind)?.name ?? slot.kind)
        let subtitle = slot.isScript ? "EEL2 LiveProg" : (store.descriptor(for: slot.kind)?.category ?? "FX")
        return HStack(spacing: 10) {
            Button { Haptic.tap(); editingSlot = slot } label: {
                HStack(spacing: 10) {
                    Circle().fill(Color(hex: slot.bypass ? 0x6E6E72 : 0x34C759)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).type(14.5, .semibold).foregroundStyle(.white).lineLimit(1)
                        Text(subtitle).type(11.5, .medium).foregroundStyle(Lab.soft)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button { Haptic.tick(); store.setSlotBypass(uid: slot.uid, bypassed: !slot.bypass) } label: {
                Text(slot.bypass ? "Bypassed" : "On").type(11, .bold)
                    .foregroundStyle(slot.bypass ? .white.opacity(0.6) : .black)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(slot.bypass ? .white.opacity(0.1) : .white, in: Capsule())
            }
            .buttonStyle(.plain)

            Button { Haptic.tap(); store.removeSlot(uid: slot.uid) } label: {
                Ic("delete", 16).foregroundStyle(Color(hex: 0xFF6961)).frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
        }
        .padding(12).background(Lab.row, in: RoundedRectangle(cornerRadius: 16))
    }

    private func pill(_ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: {
            Text(title).type(11.5, .bold).foregroundStyle(on ? .black : .white)
                .padding(.horizontal, 11).frame(height: 28)
                .background(on ? .white : .white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct AddFXSheet: View {
    let busID: Int
    @Environment(\.dismiss) private var dismiss
    @State private var showingLiveprog = false
    @State private var scriptName = "Warm Boost"
    @State private var scriptSource = Self.starterEEL2
    @State private var scriptError: String?
    private let store = MixerStore.shared

    var body: some View {
        SheetFrame(title: showingLiveprog ? "LiveProg EEL2 Script" : "Add effect") {
            if showingLiveprog {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Runs inside JamesDSP's sandboxed EEL2 bytecode VM on iOS. Define `@init` and `@sample` (spl0, spl1).")
                        .type(12.5, .medium).foregroundStyle(.white.opacity(0.65))
                    TextField("Script name", text: $scriptName)
                        .type(14, .medium).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.08), in: Capsule())
                    TextEditor(text: $scriptSource)
                        .font(.system(size: 12, design: .monospaced)).foregroundStyle(.white)
                        .scrollContentBackground(.hidden).autocorrectionDisabled()
                        .padding(10).frame(height: 220)
                        .background(Color(hex: 0x161618), in: RoundedRectangle(cornerRadius: 16))
                    if let scriptError {
                        Text(scriptError).type(12, .medium).foregroundStyle(Color(hex: 0xFF6961))
                    }
                    HStack(spacing: 10) {
                        WideButton(title: "Back", dark: true) { showingLiveprog = false }
                        WideButton(title: "Compile & Add") {
                            if let err = store.addLiveprog(name: scriptName, source: scriptSource, toBus: busID) {
                                scriptError = err
                            } else {
                                dismiss()
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ChoiceRow(title: "LiveProg EEL2 Script", detail: "Write custom real-time audio DSP in EEL2", chosen: false) {
                        showingLiveprog = true
                    }
                    ForEach(store.catalog) { plugin in
                        ChoiceRow(title: "\(plugin.name) · \(plugin.category)", detail: plugin.description, chosen: false) {
                            store.addPlugin(plugin, toBus: busID)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private static let starterEEL2 = """
    desc:Warm Soft Clip
    drive:1.5<0.5,4.0,0.1>Drive
    mix:0.5<0.0,1.0,0.05>Mix

    @init
    gain = 1;

    @sample
    dryL = spl0;
    dryR = spl1;
    wetL = atan(spl0 * drive) / atan(drive);
    wetR = atan(spl1 * drive) / atan(drive);
    spl0 = dryL * (1 - mix) + wetL * mix;
    spl1 = dryR * (1 - mix) + wetR * mix;
    """
}

private struct FXSlotEditorSheet: View {
    let slotUID: UInt64
    @Environment(\.dismiss) private var dismiss
    @State private var scriptText = ""
    @State private var scriptName = ""
    @State private var scriptError: String?
    @State private var consoleLog = ""
    private let store = MixerStore.shared

    private var slot: MixSlot? {
        (store.state.buses + [store.state.master]).flatMap(\.slots).first { $0.uid == slotUID }
    }

    var body: some View {
        if let slot {
            let desc = store.descriptor(for: slot.kind)
            SheetFrame(title: slot.isScript ? (slot.scriptName ?? "LiveProg") : (desc?.name ?? slot.kind)) {
                if slot.isScript {
                    scriptEditor(slot)
                } else if let desc {
                    pluginEditor(slot: slot, desc: desc)
                }
            }
            .onAppear {
                scriptText = slot.script ?? ""
                scriptName = slot.scriptName ?? "LiveProg"
                consoleLog = store.slotConsole(uid: slotUID)
            }
        }
    }

    private func pluginEditor(slot: MixSlot, desc: FXPluginDescriptor) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !desc.presets.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(desc.presets) { preset in
                            Button {
                                Haptic.tick()
                                store.setSlotValues(uid: slot.uid, values: preset.values)
                            } label: {
                                Text(preset.name).type(12.5, .semibold).foregroundStyle(.white)
                                    .padding(.horizontal, 12).frame(height: 32)
                                    .background(.white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            ForEach(Array(desc.params.enumerated()), id: \.element.id) { idx, param in
                let cur = idx < slot.values.count ? slot.values[idx] : param.def
                if param.scale == 4 {
                    Button {
                        var next = slot.values
                        if idx < next.count { next[idx] = cur > 0.5 ? 0 : 1 }
                        store.setSlotValues(uid: slot.uid, values: next)
                    } label: {
                        HStack {
                            Text(param.name).type(14, .semibold).foregroundStyle(.white)
                            Spacer()
                            MochySwitch(on: cur > 0.5)
                        }
                        .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                } else if param.scale == 3 && !param.choiceList.isEmpty {
                    let chosenIdx = min(max(Int(cur.rounded()), 0), param.choiceList.count - 1)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(param.name).type(13, .semibold).foregroundStyle(.white.opacity(0.7))
                        LabSegments(names: param.choiceList, selected: param.choiceList[chosenIdx], height: 34) { picked in
                            if let ci = param.choiceList.firstIndex(of: picked) {
                                var next = slot.values
                                if idx < next.count { next[idx] = Float(ci) }
                                store.setSlotValues(uid: slot.uid, values: next)
                            }
                        }
                    }
                } else {
                    LabSlider(param.name, Binding(
                        get: { Double(cur) },
                        set: { val in
                            var next = slot.values
                            while next.count <= idx { next.append(param.def) }
                            next[idx] = Float(val)
                            store.setSlotValues(uid: slot.uid, values: next)
                        }
                    ), Double(param.min)...Double(param.max), step: param.scale == 2 ? 1 : 0) { v in
                        let formatted = param.scale == 2 ? "\(Int(v.rounded()))" : String(format: "%.2f", v)
                        return param.unit.isEmpty ? formatted : "\(formatted) \(param.unit)"
                    }
                }
            }
        }
    }

    private func scriptEditor(_ slot: MixSlot) -> some View {
        let parsed = MixerStore.parseLiveprogSliders(slot.script ?? "")
        return VStack(alignment: .leading, spacing: 12) {
            if !parsed.vars.isEmpty {
                ForEach(parsed.vars.indices, id: \.self) { i in
                    let cur = i < slot.values.count ? slot.values[i] : parsed.defaults[i]
                    LabSlider(parsed.labels[i], Binding(
                        get: { Double(cur) },
                        set: { val in
                            var next = slot.values
                            while next.count <= i { next.append(parsed.defaults[i]) }
                            next[i] = Float(val)
                            store.setSlotValues(uid: slot.uid, values: next)
                        }
                    ), Double(parsed.mins[i])...Double(parsed.maxs[i])) { String(format: "%.2f", $0) }
                }
            }
            TextEditor(text: $scriptText)
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(.white)
                .scrollContentBackground(.hidden).autocorrectionDisabled()
                .padding(10).frame(height: 200)
                .background(Color(hex: 0x161618), in: RoundedRectangle(cornerRadius: 16))
            if let err = scriptError ?? store.slotProblem(uid: slot.uid) {
                Text(err).type(12, .medium).foregroundStyle(Color(hex: 0xFF6961))
            }
            if !consoleLog.isEmpty {
                Text(consoleLog).font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.65))
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            }
            WideButton(title: "Recompile script") {
                scriptError = store.updateLiveprog(uid: slot.uid, name: scriptName, source: scriptText)
                consoleLog = store.slotConsole(uid: slot.uid)
            }
        }
    }
}
