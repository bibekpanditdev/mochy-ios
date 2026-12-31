import SwiftUI

/// Every effect as a card with a moving picture of what it does. Source: ui/screens/audiolab/AudioFxScreen.kt.
struct AudioFXView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var job: PresetJob?
    private let prefs = Prefs.shared

    var body: some View {
        LabPage(LabHeading(first: "Audio", second: "FX", sizes: (40, 84), dim: (true, false))) { CardStack(names: Self.active) } content: {
            presets.padding(.bottom, 24)
            VStack(spacing: 14) {
                stageCard
                mixerCard
                reverb
                eightD
                loudness
                spatial
                LabCard(padding: 10) { LabToggle("Mono audio", .mono, dot: true) }
                atmos
                speed
                volume
            }
        }
        .sheet(item: $job) { PresetSheet(job: $0) }
    }

    /// The effects that are on, by the names the cards and the hub use.
    static var active: [String] {
        let prefs = Prefs.shared
        let switches: [(Pref, String)] = [(.stageEnabled, "3D Sims"), (.mixerEnabled, "Sound Mixer"), (.reverb, "Reverb"), (.loudness, "Loudness"), (.normalize, "Normalization"), (.eightD, "8D Audio"), (.spatial, "Spatial"), (.surround, "Surround"), (.mono, "Mono")]
        var names = switches.filter { prefs.on($0.0) }.map(\.1)
        if prefs.number(.speed) != 1 || prefs.number(.pitch) != 0 { names.append("Playback") }
        if prefs.on(.volumeCurve) { names.append("Volume") }
        return names
    }

    // MARK: Parts of a card

    private func card<Art: View, Options: View, Footer: View>(_ pref: Pref, _ title: String, @ViewBuilder art: () -> Art, @ViewBuilder options: () -> Options, @ViewBuilder footer: () -> Footer = { EmptyView() }) -> some View {
        let on = prefs.on(pref)
        return LabCard {
            art().padding(.bottom, 10)
            LabToggle(title, pref)
            if on { VStack(alignment: .leading, spacing: 10) { options() }.padding(.top, 10).transition(.opacity) }
            footer()
        }
        .animation(.easeInOut(duration: 0.3), value: on)
    }

    private var stageCard: some View {
        let store = StageStore.shared
        let on = store.settings.enabled
        return LabCard {
            StageArt().padding(.bottom, 10)
            Button { Haptic.tick(); store.setEnabled(!on) } label: {
                HStack {
                    Text("3D Sims").type(17, .semibold, em: -0.02).foregroundStyle(.white)
                    Spacer()
                    MochySwitch(on: on)
                }
                .padding(.horizontal, 6).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("switch-stageEnabled")
            HStack {
                let preset = StagePresets.all.first { $0.id == store.settings.presetID }?.name ?? "Custom room"
                Text(preset).type(13, .regular).foregroundStyle(Lab.soft).padding(.leading, 6)
                Spacer()
                LabAction("Open the room", "arrow_forward") { router.open(.setting(.stageRoom)) }
            }
        }
        .id("3D Sims")
    }

    private var mixerCard: some View {
        let store = MixerStore.shared
        let on = store.state.enabled
        let fxCount = store.state.effectCount
        return LabCard {
            MixerArt().padding(.bottom, 10)
            Button { Haptic.tick(); store.setEnabled(!on) } label: {
                HStack {
                    Text("Sound Mixer").type(17, .semibold, em: -0.02).foregroundStyle(.white)
                    Spacer()
                    MochySwitch(on: on)
                }
                .padding(.horizontal, 6).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("switch-mixerEnabled")
            HStack {
                Text(fxCount == 1 ? "1 effect" : "\(fxCount) effects").type(13, .regular).foregroundStyle(Lab.soft).padding(.leading, 6)
                Spacer()
                LabAction("Open", "arrow_forward") { router.open(.setting(.soundMixer)) }
            }
        }
        .id("Sound Mixer")
    }

    private func chips(_ names: [String], _ selected: String, _ pick: @escaping (String) -> Void) -> some View {
        Chips(names: names, selected: selected, inset: 14, pick: pick).padding(.horizontal, -14)
    }

    // MARK: Presets

    private var presets: some View {
        let names = FXPresets.names, picked = FXPresets.picked
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Presets").type(20, .bold, em: -0.02).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Spacer()
                if names.contains(picked) { LabAction("Edit", "edit") { edit(picked) } }
            }
            .frame(height: 34).padding(.horizontal, 4)
            Chips(names: names, selected: picked, inset: 24, add: (label: "New preset", first: true, action: { edit("") }), hold: { edit($0) }) { FXPresets.pick($0) }.padding(.horizontal, -24)
        }
        .id("Presets")
    }

    private func edit(_ name: String) {
        job = PresetJob(place: "Audio FX", icon: "tune", example: "Late night drive", name: name, taken: FXPresets.names,
                        save: { name.isEmpty ? FXPresets.save($0) : FXPresets.rename(name, to: $0) }, delete: name.isEmpty ? nil : { FXPresets.delete(name) })
    }

    // MARK: Reverb

    private var room: Sound.Room {
        var room = Sound.Room(name: "")
        for (pref, part) in Sound.roomParts { room[keyPath: part] = Float(prefs.number(pref)) }
        return room
    }

    private var reverb: some View {
        let now = room
        let name = Sound.rooms.first { preset in Sound.roomParts.allSatisfy { abs(preset[keyPath: $0.1] - now[keyPath: $0.1]) < 0.001 } }?.name ?? "Custom"
        return card(.reverb, "Reverb") { ReverbArt(on: prefs.on(.reverb), room: now) } options: {
            chips((name == "Custom" ? ["Custom"] : []) + Sound.rooms.map(\.name), name) { Self.enter($0) }
            LabPanel {
                LabSlider("Mix", .reverbMix, 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Room size", .reverbSize, 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Damping", .reverbDamp, 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Wet", .reverbWet, 0...1, step: 0.01, label: Lab.percent)
                LabCaption("Fine tune")
                LabSlider("Dry", .reverbDry, 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Width", .reverbWidth, 0...1, step: 0.01, label: Lab.percent)
                LabSlider("Pre-delay", .reverbDelay, 0...120, step: 1) { "\(Int($0)) ms" }
                LabSlider("Low cut", Binding(get: { log10(max(prefs.number(.reverbLowCut), 20)) }, set: { prefs.set(.reverbLowCut, pow(10, $0).rounded()) }), log10(20)...3) { "\(Int(pow(10, $0).rounded())) Hz" }
            }
        }
    }

    /// Takes over one of the ready-made rooms.
    static func enter(_ name: String) {
        guard let room = Sound.rooms.first(where: { $0.name == name }) else { return }
        for (pref, part) in Sound.roomParts { Prefs.shared.set(pref, (Double(room[keyPath: part]) * 100).rounded() / 100) }
        Prefs.shared.set(.reverbRoom, name)
    }

    // MARK: 8D

    private static let orbits: [(name: String, hertz: Double, depth: Double, room: Double)] = [("Chill", 0.08, 0.45, 0.2), ("Balanced", 0.15, 0.85, 0.4), ("Extreme", 0.5, 1, 0.85)]

    private var eightD: some View {
        let on = prefs.on(.eightD), hertz = prefs.number(.eightDSpeed), depth = prefs.number(.eightDDepth), room = prefs.number(.eightDRoom)
        let name = Self.orbits.first { on && abs($0.hertz - hertz) < 0.001 && abs($0.depth - depth) < 0.001 && abs($0.room - room) < 0.001 }?.name ?? ""
        return LabCard {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("8D Audio").type(17, .semibold, em: -0.02).foregroundStyle(.white)
                    Text("Rotating spatial sound that moves around you").type(12, .regular).foregroundStyle(Lab.soft).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { Haptic.tap(); prefs.reset(.eightDSpeed, .eightDDepth, .eightDRoom) } label: { Ic("refresh", 20).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("Reset 8D Audio")
                Button { Haptic.tick(); prefs.set(.eightD, !on) } label: { MochySwitch(on: on) }.buttonStyle(.plain)
                    .accessibilityAddTraits(.isToggle).accessibilityLabel("8D Audio").accessibilityValue(on ? "On" : "Off").accessibilityIdentifier("switch-eightD")
            }
            .padding(.leading, 6)
            OrbitArt(on: on, hertz: hertz, depth: depth).padding(.vertical, 10)
            chips(Self.orbits.map(\.name), name) { name in
                guard let orbit = Self.orbits.first(where: { $0.name == name }) else { return }
                prefs.set(.eightDSpeed, orbit.hertz); prefs.set(.eightDDepth, orbit.depth); prefs.set(.eightDRoom, orbit.room); prefs.set(.eightD, true)
            }
            .padding(.bottom, 10)
            LabPanel {
                LabSlider("Rotation speed", .eightDSpeed, 0.05...0.5, step: 0.01, on: on) { String(format: "%.2f Hz (~%.1fs/round)", $0, 1 / max($0, 0.01)) }
                LabSlider("Spatial depth", .eightDDepth, 0...1, step: 0.01, on: on, label: Lab.percent)
                LabSlider("Room reverb", .eightDRoom, 0...1, step: 0.01, on: on) { "\(Lab.percent($0)) · \($0 < 0.4 ? "Small" : $0 < 0.75 ? "Medium" : "Large")" }
            }
        }
        .id("8D Audio")
    }

    // MARK: Loudness

    private static let presses: [(name: String, boost: Double, squash: Double)] = [("Gentle", 2, 0.15), ("Punchy", 4, 0.3), ("Night mode", 3, 0.85), ("Max", 9, 0.5)]

    private var loudness: some View {
        let boost = prefs.number(.loudBoost), squash = prefs.number(.loudSquash)
        let name = Self.presses.first { abs($0.boost - boost) < 0.01 && abs($0.squash - squash) < 0.001 }?.name ?? ""
        return card(.loudness, "Loudness") { LoudArt(on: prefs.on(.loudness), press: .init(boost: Float(boost), squash: Float(squash))) } options: {
            chips(Self.presses.map(\.name), name) { name in
                guard let press = Self.presses.first(where: { $0.name == name }) else { return }
                prefs.set(.loudBoost, press.boost); prefs.set(.loudSquash, press.squash)
            }
            LabPanel {
                LabSlider("Boost", .loudBoost, 0...12, step: 0.5) { Lab.signed($0) + " dB" }
                LabSlider("Compression", .loudSquash, 0...1, step: 0.01, label: Lab.percent)
                LabNote("Compression lifts the quiet parts up toward the loud ones. Night mode keeps whispers and explosions close.")
            }
        } footer: {
            LabToggle("Audio normalization", .normalize)
            if prefs.on(.normalize) {
                LabPanel {
                    LabCaption("ReplayGain")
                    chips(["Track", "Album"], prefs.text(.normalizeMode)) { prefs.set(.normalizeMode, $0) }
                    LabSlider("Preamp", .preamp, -6...6, step: 0.5) { Lab.signed($0) + " dB" }
                    LabNote("A song needs no ReplayGain tag for this: Mochy listens to it and evens it out as it plays. Track keeps every song level, Album keeps an album's quiet and loud songs as mastered.")
                }
                .padding(.top, 10).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: prefs.on(.normalize))
    }

    // MARK: Spatial audio

    private static let feeds: [(name: String, cut: Double, feed: Double)] = [("Light", 700, 4.5), ("Natural", 700, 6), ("Strong", 650, 9.5)]

    private var spatial: some View {
        let speakers = prefs.text(.spatialMode) == "Speakers", cut = prefs.number(.spatialCutoff), feed = prefs.number(.spatialFeed)
        return card(.spatial, "Spatial audio") {
            HeadArt(on: prefs.on(.spatial), speakers: speakers, angle: prefs.number(.spatialAngle), feed: feed, amount: prefs.number(.spatialWidth))
        } options: {
            LabSegments(names: ["Crossfeed", "Speakers"], selected: speakers ? "Speakers" : "Crossfeed", height: 42) { prefs.set(.spatialMode, $0) }
            if speakers {
                LabPanel {
                    LabSlider("Speaker angle", .spatialAngle, 10...90, step: 1) { "±\(Int($0))°" }
                    LabSlider("Amount", .spatialWidth, 0...1, step: 0.01, label: Lab.percent)
                    LabNote("Two virtual speakers in front of a modelled head: the far ear hears each one a little later and darker, as in a room. 30° is a studio pair.")
                }
            } else {
                chips(Self.feeds.map(\.name), Self.feeds.first { $0.cut == cut && $0.feed == feed }?.name ?? "") { name in
                    guard let level = Self.feeds.first(where: { $0.name == name }) else { return }
                    prefs.set(.spatialCutoff, level.cut); prefs.set(.spatialFeed, level.feed)
                }
                LabPanel {
                    LabSlider("Head shadow", .spatialCutoff, 300...1500, step: 10) { "\(Int($0)) Hz" }
                    // To the right is stronger, which is fewer decibels down.
                    LabSlider("Crossfeed", Binding(get: { 16 - feed }, set: { prefs.set(.spatialFeed, 16 - $0) }), 1...15, step: 0.5) { "−\(String(format: "%.1f", 16 - $0)) dB" }
                    LabSlider("Amount", .spatialWidth, 0...1, step: 0.01, label: Lab.percent)
                }
            }
        }
    }

    // MARK: Atmos

    private var atmos: some View {
        LabCard {
            AtmosArt(on: prefs.on(.surround)).padding(.bottom, 10)
            LabToggle("Dolby Atmos & surround", .surround)
            LabNote("The iPhone itself spreads songs around your head, on AirPods and other headphones that support it. Its own switch is in Control Center: hold the volume bar.").padding(.horizontal, 6).padding(.top, 2)
            HStack(spacing: 8) {
                pill("Atmos decoder", "Yes")
                pill("iPhone spatializer", AudioRoute.now().spatial ? "Yes" : "Not on this output")
            }
            .padding(.top, 10)
        }
    }

    private func pill(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).type(10, .semibold, em: 0.1).foregroundStyle(Lab.faint).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).type(13, .semibold, em: -0.01).foregroundStyle(Lab.soft)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).background(Lab.row, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    // MARK: Speed

    static func times(_ value: Double) -> String { String(format: "%.2f×", value) }

    private static let speeds: [(name: String, speed: Double, keep: Bool)] = [("Normal", 1, true), ("Slowed", 0.85, false), ("Slowed + reverb", 0.85, false), ("Nightcore", 1.25, false), ("0.75×", 0.75, true), ("1.25×", 1.25, true), ("1.5×", 1.5, true), ("2×", 2, true)]

    private var speedName: String {
        let speed = prefs.number(.speed), keep = prefs.on(.keepPitch)
        guard prefs.number(.pitch) == 0 || !keep else { return "" }
        let fits = Self.speeds.filter { abs($0.speed - speed) < 0.001 && $0.keep == keep }.map(\.name)
        return fits.count == 2 ? fits[prefs.on(.reverb) ? 1 : 0] : fits.first ?? ""
    }

    private func setSpeed(_ value: Double) { prefs.set(.speed, (min(max(value, 0.1), 8) * 100).rounded() / 100) }

    private func pick(_ name: String) {
        guard let new = Self.speeds.first(where: { $0.name == name }) else { return }
        prefs.set(.keepPitch, new.keep); prefs.set(.pitch, 0.0); setSpeed(new.speed)
        if name == "Slowed + reverb" { Self.enter("Hall"); prefs.set(.reverb, true) } else if name == "Slowed" { prefs.set(.reverb, false) }
    }

    private var speed: some View {
        let speed = prefs.number(.speed), keep = prefs.on(.keepPitch), pitch = prefs.number(.pitch)
        let normal = speed == 1 && pitch == 0 && keep
        return LabCard {
            SpeedArt(speed: speed, shift: keep ? pitch : 12 * log2(max(speed, 0.1))).padding(.bottom, 10)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Playback speed").type(15, .semibold, em: -0.02).foregroundStyle(.white)
                    Text(keep ? "Pitch stays where it is" : "Pitch follows the speed, like a record").type(12, .regular).foregroundStyle(Lab.soft)
                }
                Spacer(minLength: 0)
                step("−", "Slower") { setSpeed(Pref.speed.number - 0.05) }
                Text(Self.times(speed)).type(17, .bold, em: -0.02).monospacedDigit().foregroundStyle(.white).frame(minWidth: 54).accessibilityIdentifier("speed-now")
                step("+", "Faster") { setSpeed(Pref.speed.number + 0.05) }
            }
            .padding(.horizontal, 6).padding(.vertical, 8)
            chips(Self.speeds.map(\.name), speedName) { pick($0) }.padding(.vertical, 10)
            LabPanel {
                LabSlider("Speed", Binding(get: { log10(max(speed, 0.1)) }, set: { setSpeed(pow(10, $0)) }), -1...log10(8)) { Self.times(pow(10, $0)) }
                LabToggle("Preserve pitch", .keepPitch).padding(.horizontal, -6)
                if keep { LabSlider("Pitch", .pitch, -12...12, step: 1) { "\(Lab.signed($0, 0)) semitones" } }
            }
            HStack { Spacer(); LabAction("Reset", "refresh", on: !normal) { pick("Normal") } }.padding(.top, 8)
        }
        .animation(.easeInOut(duration: 0.3), value: keep)
        .id("Playback speed")
    }

    private func step(_ sign: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: { Text(sign).type(16, .bold).foregroundStyle(.white).frame(width: 32, height: 32).background(Lab.row, in: Circle()).contentShape(Circle()) }
            .buttonStyle(PressBounce()).accessibilityLabel(label)
    }

    // MARK: Volume

    private static let shapes: [(name: String, power: Double)] = [("Gentle", 1.6), ("Exponential", 2.2), ("Steep", 3.2)]

    private var volume: some View {
        let on = prefs.on(.volumeCurve), power = prefs.number(.volumeExponent)
        return card(.volumeCurve, "Exponential volume") { VolumeArt(exponent: on ? power : 1, limit: on ? prefs.number(.volumeLimit) : 1) } options: {
            chips(Self.shapes.map(\.name), Self.shapes.first { abs($0.power - power) < 0.01 }?.name ?? "") { name in
                if let shape = Self.shapes.first(where: { $0.name == name }) { prefs.set(.volumeExponent, shape.power) }
            }
            LabPanel {
                LabSlider("Curve", .volumeExponent, 1...4, step: 0.1) { String(format: "x^%.1f", $0) }
                LabSlider("Volume limit", .volumeLimit, 0.2...1, step: 0.01, label: Lab.percent)
                LabNote("Shapes Mochy's own volume (its fades). The iPhone's volume buttons keep their own curve. The limit caps how loud the app ever plays.")
            }
        }
    }
}

/// Sets of effects the user saved. The picked one takes in every change. Source: FxPreset in eq/AudioLabStore.kt.
@MainActor enum FXPresets {
    private static var all: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: Pref.fxPresets.rawValue) as? [[String: Any]] ?? [] }
        set { Prefs.shared.set(.fxPresets, newValue) }
    }
    static var names: [String] { _ = Prefs.shared.list(.fxPresets); return all.compactMap { $0["name"] as? String } }
    static var picked: String { Prefs.shared.text(.fxPreset) }

    private static func place(_ name: String) -> Int? { all.firstIndex { $0["name"] as? String == name } }
    private static var now: [String: Any] {
        Dictionary(uniqueKeysWithValues: Pref.effects.map { ($0.rawValue, UserDefaults.standard.object(forKey: $0.rawValue) ?? false) })
    }
    /// Changes go into the picked preset when it is left, which spares a write for every step of a slider.
    private static func keepChanges() { if let i = place(picked) { all[i]["values"] = now } }

    static func pick(_ name: String) {
        keepChanges()
        guard name != picked, let i = place(name), let values = all[i]["values"] as? [String: Any] else { return Prefs.shared.set(.fxPreset, nil) }
        for pref in Pref.effects { Prefs.shared.set(pref, values[pref.rawValue]) }
        Prefs.shared.set(.fxPreset, name)
    }
    static func save(_ name: String) {
        keepChanges()
        all.append(["name": name, "values": now])
        Prefs.shared.set(.fxPreset, name)
    }
    static func rename(_ name: String, to new: String) {
        guard let i = place(name) else { return }
        all[i]["name"] = new
        if picked == name { Prefs.shared.set(.fxPreset, new) }
    }
    static func delete(_ name: String) {
        all.removeAll { $0["name"] as? String == name }
        if picked == name { Prefs.shared.set(.fxPreset, nil) }
    }
}
