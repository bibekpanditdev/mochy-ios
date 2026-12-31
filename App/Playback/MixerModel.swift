import Foundation
import Observation

/// Sound Mixer state, built-in 13-effect catalog, and JamesDSP EEL2 LiveProg bridge.
/// Ported from `eq/mixer/MixerState.kt` and `fx/fx_jni.cpp` in `realidkroo/Mochy-Music`.
enum BusFocus: String, Codable, CaseIterable, Identifiable {
    case all = "All"
    case mid = "Mid"
    case side = "Side"
    case left = "Left"
    case right = "Right"

    var id: String { rawValue }
    var nativeValue: Int32 {
        switch self {
        case .all: 0
        case .mid: 1
        case .side: 2
        case .left: 3
        case .right: 4
        }
    }
}

struct MixSlot: Codable, Hashable, Identifiable {
    var id: UInt64 { uid }
    let uid: UInt64
    var kind: String // built-in plugin id or "mochy.liveprog"
    var values: [Float]
    var bypass: Bool = false
    var script: String?
    var scriptName: String?
    var scriptVars: [String] = []
    var revision: UInt32 = 0

    var isScript: Bool { kind == MixerStore.liveprogKind }
}

struct MixBus: Codable, Hashable, Identifiable {
    let id: Int
    var name: String
    var songIn: Bool
    var focus: BusFocus = .all
    var gainDb: Float = 0
    var pan: Float = 0
    var mute: Bool = false
    var solo: Bool = false
    var sends: [Int: Float] = [Int(MOCHY_FX_MASTER): 1]
    var slots: [MixSlot] = []

    var isMaster: Bool { id == Int(MOCHY_FX_MASTER) }
    var sendMask: UInt32 {
        sends.reduce(0) { mask, entry in
            entry.value > 0 ? (mask | (1 << UInt32(entry.key))) : mask
        }
    }
}

struct MixerState: Codable, Equatable {
    var enabled: Bool = false
    var buses: [MixBus] = [MixBus(id: 0, name: "Bus 1", songIn: true)]
    var master: MixBus = MixBus(id: Int(MOCHY_FX_MASTER), name: "Master", songIn: false, sends: [:])
    var nextUid: UInt64 = 1

    var effectCount: Int {
        buses.reduce(0) { $0 + $1.slots.count } + master.slots.count
    }

    func canSend(from: Int, to: Int) -> Bool {
        if from == to { return false }
        if to == Int(MOCHY_FX_MASTER) { return true }
        var seen: Set<Int> = []
        var stack = [to]
        while let cur = stack.popLast() {
            if cur == from { return false }
            if !seen.insert(cur).inserted { continue }
            if let bus = buses.first(where: { $0.id == cur }) {
                for (dest, lvl) in bus.sends where lvl > 0 && dest != Int(MOCHY_FX_MASTER) {
                    stack.append(dest)
                }
            }
        }
        return true
    }
}

struct FXParamDescriptor: Decodable, Identifiable {
    let id: String
    let name: String
    let unit: String
    let min: Float
    let max: Float
    let def: Float
    let scale: Int // 0=Linear, 1=Log, 2=Int, 3=Choice, 4=Toggle
    let choices: String

    var choiceList: [String] { choices.isEmpty ? [] : choices.split(separator: "|").map(String.init) }
}

struct FXPresetDescriptor: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let values: [Float]
}

struct FXPluginDescriptor: Decodable, Identifiable {
    let key: String
    let id: String
    let name: String
    let category: String
    let description: String
    let showsTail: Bool
    let stereoOnly: Bool
    let params: [FXParamDescriptor]
    let presets: [FXPresetDescriptor]

    var defaults: [Float] { params.map(\.def) }
}

@MainActor @Observable
final class MixerStore {
    static let shared = MixerStore()
    nonisolated static let liveprogKind = "mochy.liveprog"

    var state: MixerState
    let catalog: [FXPluginDescriptor]

    private init() {
        catalog = Self.loadBuiltins()
        var loaded = MixerState()
        let raw = Pref.mixerState.text
        if !raw.isEmpty, let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(MixerState.self, from: data) {
            loaded = decoded
        }
        loaded.enabled = Pref.mixerEnabled.on
        state = loaded
        pushFullGraph()
    }

    func descriptor(for kind: String) -> FXPluginDescriptor? {
        catalog.first { $0.id == kind || $0.key == kind }
    }

    func setEnabled(_ on: Bool) {
        state.enabled = on
        saveAndCommit()
    }

    func addBus() {
        let used = Set(state.buses.map(\.id))
        guard let nextID = (0..<Int(MOCHY_FX_MAX_BUSES)).first(where: { !used.contains($0) }) else { return }
        state.buses.append(MixBus(id: nextID, name: "Bus \(nextID + 1)", songIn: false))
        saveAndCommit()
    }

    func removeBus(id: Int) {
        guard state.buses.count > 1 else { return }
        state.buses.removeAll { $0.id == id }
        for i in state.buses.indices { state.buses[i].sends.removeValue(forKey: id) }
        saveAndCommit()
    }

    func addPlugin(_ descriptor: FXPluginDescriptor, toBus busID: Int) {
        let uid = state.nextUid
        state.nextUid += 1
        let slot = MixSlot(uid: uid, kind: descriptor.id, values: descriptor.defaults)
        append(slot: slot, toBus: busID)
        saveAndCommit()
    }

    func addLiveprog(name: String, source: String, toBus busID: Int) -> String? {
        let error = Self.checkScript(source)
        if !error.isEmpty { return error }
        let uid = state.nextUid
        state.nextUid += 1
        let parsed = Self.parseLiveprogSliders(source)
        let slot = MixSlot(
            uid: uid, kind: Self.liveprogKind, values: parsed.defaults,
            script: source, scriptName: name, scriptVars: parsed.vars, revision: 1
        )
        append(slot: slot, toBus: busID)
        saveAndCommit()
        return nil
    }

    func updateLiveprog(uid: UInt64, name: String, source: String) -> String? {
        let error = Self.checkScript(source)
        if !error.isEmpty { return error }
        let parsed = Self.parseLiveprogSliders(source)
        mutateSlot(uid: uid) { slot in
            slot.scriptName = name
            slot.script = source
            slot.scriptVars = parsed.vars
            slot.values = parsed.defaults
            slot.revision &+= 1
        }
        saveAndCommit()
        return nil
    }

    func removeSlot(uid: UInt64) {
        for i in state.buses.indices { state.buses[i].slots.removeAll { $0.uid == uid } }
        state.master.slots.removeAll { $0.uid == uid }
        saveAndCommit()
    }

    func setSlotBypass(uid: UInt64, bypassed: Bool) {
        mutateSlot(uid: uid) { $0.bypass = bypassed }
        mochy_fx_bypass(uid, bypassed)
        persistOnly()
    }

    func setSlotValues(uid: UInt64, values: [Float]) {
        mutateSlot(uid: uid) { $0.values = values }
        values.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress { mochy_fx_params(uid, base, Int32(buf.count)) }
        }
        persistOnly()
    }

    func setBusControl(id: Int, gainDb: Float, pan: Float, mute: Bool, solo: Bool) {
        mutateBus(id: id) { bus in
            bus.gainDb = gainDb; bus.pan = pan; bus.mute = mute; bus.solo = solo
        }
        mochy_fx_bus_control(Int32(id), gainDb, pan, mute, solo)
        persistOnly()
    }

    func setBusFocus(id: Int, focus: BusFocus) {
        mutateBus(id: id) { $0.focus = focus }
        saveAndCommit()
    }

    func setBusSongIn(id: Int, songIn: Bool) {
        mutateBus(id: id) { $0.songIn = songIn }
        saveAndCommit()
    }

    func setSend(from: Int, to: Int, level: Float) {
        guard state.canSend(from: from, to: to) else { return }
        let had = (state.buses.first(where: { $0.id == from })?.sends[to] ?? 0) > 0
        mutateBus(id: from) { $0.sends[to] = level }
        mochy_fx_send_level(Int32(from), Int32(to), level)
        if had != (level > 0) {
            saveAndCommit()
        } else {
            persistOnly()
        }
    }

    func readLoudness() -> (momentary: Float, shortTerm: Float, integrated: Float, range: Float, truePeak: Float) {
        var out = [Float](repeating: -70, count: 5)
        mochy_fx_loudness(&out)
        return (out[0], out[1], out[2], out[3], out[4])
    }

    func resetLoudness() { mochy_fx_reset_loudness() }

    func setMetering(_ on: Bool) { mochy_fx_metering(on) }

    func slotConsole(uid: UInt64) -> String {
        guard let ptr = mochy_fx_slot_console(uid) else { return "" }
        defer { mochy_fx_free_string(ptr) }
        return String(cString: ptr)
    }

    func slotProblem(uid: UInt64) -> String? {
        guard let ptr = mochy_fx_slot_problem(uid) else { return nil }
        defer { mochy_fx_free_string(ptr) }
        let s = String(cString: ptr)
        return s.isEmpty ? nil : s
    }

    static func checkScript(_ source: String) -> String {
        guard let ptr = mochy_fx_check_script(source) else { return "" }
        defer { mochy_fx_free_string(ptr) }
        return String(cString: ptr)
    }

    /// Parses JamesDSP LiveProg parameter lines (`var:default<min,max,step>Label`).
    static func parseLiveprogSliders(_ source: String) -> (vars: [String], labels: [String], mins: [Float], maxs: [Float], defaults: [Float]) {
        var vars: [String] = [], labels: [String] = [], mins: [Float] = [], maxs: [Float] = [], defs: [Float] = []
        let rx = /^([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([-+]?\d*\.?\d+)\s*<\s*([-+]?\d*\.?\d+)\s*,\s*([-+]?\d*\.?\d+)(?:\s*,\s*[-+]?\d*\.?\d+)?\s*>(.*)$/
        for rawLine in source.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let m = line.wholeMatch(of: rx),
               let def = Float(m.2), let mn = Float(m.3), let mx = Float(m.4) {
                vars.append(String(m.1))
                defs.append(def)
                mins.append(mn)
                maxs.append(mx)
                let lbl = String(m.5).trimmingCharacters(in: .whitespaces)
                labels.append(lbl.isEmpty ? String(m.1) : lbl)
            }
        }
        return (vars, labels, mins, maxs, defs)
    }

    // MARK: Native Graph Commit

    private func saveAndCommit() {
        persistOnly()
        pushFullGraph()
        Prefs.shared.set(.mixerEnabled, state.enabled)
    }

    private func persistOnly() {
        if let data = try? JSONEncoder().encode(state),
           let text = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(text, forKey: Pref.mixerState.rawValue)
        }
        UserDefaults.standard.set(state.enabled, forKey: Pref.mixerEnabled.rawValue)
    }

    func pushFullGraph() {
        mochy_fx_begin()
        for bus in state.buses {
            mochy_fx_bus(Int32(bus.id), bus.songIn, bus.focus.nativeValue, bus.sendMask, false)
            mochy_fx_bus_control(Int32(bus.id), bus.gainDb, bus.pan, bus.mute, bus.solo)
            for (to, lvl) in bus.sends {
                mochy_fx_send_level(Int32(bus.id), Int32(to), lvl)
            }
            for slot in bus.slots { pushSlot(slot, busID: bus.id) }
        }
        let m = state.master
        mochy_fx_bus(Int32(m.id), false, BusFocus.all.nativeValue, 0, true)
        mochy_fx_bus_control(Int32(m.id), m.gainDb, m.pan, m.mute, m.solo)
        for slot in m.slots { pushSlot(slot, busID: m.id) }
        mochy_fx_commit(state.enabled)
    }

    private func pushSlot(_ slot: MixSlot, busID: Int) {
        let cStrings = slot.scriptVars.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        let constPtrs = cStrings.map { UnsafePointer<CChar>($0) }
        constPtrs.withUnsafeBufferPointer { vBuf in
            slot.values.withUnsafeBufferPointer { pBuf in
                mochy_fx_slot(
                    Int32(busID), slot.uid, slot.kind, slot.script ?? "",
                    vBuf.baseAddress, Int32(vBuf.count), slot.revision,
                    pBuf.baseAddress, Int32(pBuf.count)
                )
            }
        }
        mochy_fx_bypass(slot.uid, slot.bypass)
    }

    private func append(slot: MixSlot, toBus busID: Int) {
        mutateBus(id: busID) { $0.slots.append(slot) }
    }

    private func mutateBus(id: Int, _ body: (inout MixBus) -> Void) {
        if id == Int(MOCHY_FX_MASTER) {
            body(&state.master)
        } else if let idx = state.buses.firstIndex(where: { $0.id == id }) {
            body(&state.buses[idx])
        }
    }

    private func mutateSlot(uid: UInt64, _ body: (inout MixSlot) -> Void) {
        for i in state.buses.indices {
            if let j = state.buses[i].slots.firstIndex(where: { $0.uid == uid }) {
                body(&state.buses[i].slots[j])
                return
            }
        }
        if let j = state.master.slots.firstIndex(where: { $0.uid == uid }) {
            body(&state.master.slots[j])
        }
    }

    private static func loadBuiltins() -> [FXPluginDescriptor] {
        guard let ptr = mochy_fx_builtins_json() else { return [] }
        defer { mochy_fx_free_string(ptr) }
        let data = Data(String(cString: ptr).utf8)
        return (try? JSONDecoder().decode([FXPluginDescriptor].self, from: data)) ?? []
    }
}
