import AVFoundation
import SwiftUI

/// Every effect as a card with a moving picture of what it does. Source: AudioFxScreen.kt and AudioFxPictures.kt.
struct AudioFXView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    var body: some View {
        LabPage(first: "Audio", second: "FX") {
            presets
            blocked("3D Sims", "Open the room", "3D Sims needs Mochy's measured ears and its room engine, which aren't built for iPhone. Spatial audio below does work.") { StageArt() }
            blocked("Sound Mixer", "Open", "The mixer's channels and scripts aren't built for iPhone. The equalizer, loudness and reverb do work.") { MixerArt() }
            card("Reverb", .reverb, art: { time in ReverbArt(time: time, on: prefs.on(.reverb)) }) {
                Chips(names: Sound.rooms.map(\.name), selected: prefs.text(.reverbRoom)) { name in
                    prefs.set(.reverbRoom, name)
                    prefs.set(.reverbMix, Double(Sound.rooms.first { $0.name == name }?.wet ?? 0.24))
                }
                .padding(.horizontal, -14)
                LabSlider(title: "Mix", value: number(.reverbMix), range: 0...0.6) { "\(Int($0 * 100 / 0.6)) %" }
            }
            card("8D Audio", .eightD, art: { time in OrbitArt(time: time, seconds: prefs.number(.eightDSpeed), on: prefs.on(.eightD)) }) {
                LabSlider(title: "One turn", value: number(.eightDSpeed), range: 3...20, step: 1) { "\(Int($0)) s" }
            }
            loudness
            card("Spatial audio", .spatial, art: { time in HeadArt(time: time, angle: prefs.number(.spatialAngle), on: prefs.on(.spatial)) }) {
                Segments(names: ["Crossfeed", "Speakers"], selected: prefs.text(.spatialMode)) { prefs.set(.spatialMode, $0) }
                LabSlider(title: "Amount", value: number(.spatialWidth), range: 0.1...1) { "\(Int($0 * 100)) %" }
                if prefs.text(.spatialMode) == "Speakers" {
                    LabSlider(title: "Speaker angle", value: number(.spatialAngle), range: 10...90, step: 5) { "\(Int($0))°" }
                    note("Two virtual speakers in front of a modelled head: the far ear hears each one a little later and darker, as in a room. 30° is a studio pair.")
                }
            }
            card("Mono audio", .mono, art: { _ in MonoArt(on: prefs.on(.mono)) }) { EmptyView() }
            atmos
            speed
            card("Exponential volume", .volumeCurve, art: { _ in VolumeArt(limit: prefs.number(.volumeLimit), on: prefs.on(.volumeCurve)) }) {
                LabSlider(title: "Volume limit", value: number(.volumeLimit), range: 0.2...1, step: 0.05) { "\(Int($0 * 100)) %" }
                note("The limit caps how loud the app ever plays.")
            }
        }
    }

    private func number(_ pref: Pref) -> Binding<Double> { Binding(get: { prefs.number(pref) }, set: { prefs.set(pref, $0) }) }
    private func note(_ text: String) -> some View {
        Text(text).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45)).fixedSize(horizontal: false, vertical: true)
    }

    private func frame<Content: View>(_ id: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(Color(hex: 0x1A1A1C), in: RoundedRectangle(cornerRadius: 26)).id(id)
    }

    private func picture<Art: View>(@ViewBuilder _ art: @escaping (Double) -> Art) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { time in
            art(time.date.timeIntervalSinceReferenceDate).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 126).background(Color(hex: 0x0C0C0D)).clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
    }

    private func card<Art: View, More: View>(_ title: String, _ pref: Pref, @ViewBuilder art: @escaping (Double) -> Art, @ViewBuilder more: () -> More) -> some View {
        frame(title) {
            picture(art)
            line(title, pref)
            if prefs.on(pref) { more().transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: prefs.on(pref))
    }

    private func line(_ title: String, _ pref: Pref) -> some View {
        Button { Haptic.tick(); prefs.set(pref, !pref.on) } label: {
            HStack { Text(title).type(16, .semibold, em: -0.03).foregroundStyle(.white); Spacer(); MochySwitch(on: prefs.on(pref)) }.padding(.horizontal, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle).accessibilityValue(prefs.on(pref) ? "On" : "Off").accessibilityIdentifier("switch-" + pref.rawValue)
    }

    private func blocked<Art: View>(_ title: String, _ button: String, _ why: String, @ViewBuilder art: @escaping () -> Art) -> some View {
        Button { Haptic.tap(); router.say(why) } label: {
            frame(title) {
                picture { _ in art() }
                HStack { Text(title).type(16, .semibold, em: -0.03); Spacer(); MochySwitch(on: false) }.padding(.horizontal, 6)
                HStack { Spacer(); Ic("arrow_forward", 16); Text(button).type(14, .semibold, em: -0.03) }.padding(.horizontal, 6)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain).opacity(0.38).accessibilityHint(why)
    }

    // MARK: Presets

    private var presets: some View {
        frame("Presets") {
            HStack { Text("Presets").type(16, .semibold, em: -0.03); Spacer(); Text("Audio FX").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45)) }.foregroundStyle(.white).padding(.horizontal, 6)
            Chips(names: FXPreset.all.map(\.name), selected: FXPreset.current ?? "") { name in FXPreset.all.first { $0.name == name }?.apply() }.padding(.horizontal, -14)
        }
    }

    private var loudness: some View {
        frame("Loudness") {
            picture { time in LoudArt(time: time, on: prefs.on(.loudness)) }
            line("Loudness", .loudness)
            if prefs.on(.loudness) {
                Chips(names: Sound.presses.map(\.name), selected: prefs.text(.loudnessMode)) { prefs.set(.loudnessMode, $0) }.padding(.horizontal, -14)
                note("Compression lifts the quiet parts up toward the loud ones. Night mode keeps whispers and explosions close.")
            }
            line("Audio normalization", .normalize)
            if prefs.on(.normalize) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("EVEN OUT SONGS").font(.system(size: 11, design: .monospaced)).tracking(1).foregroundStyle(.white.opacity(0.4))
                    LabSlider(title: "Preamp", value: number(.preamp), range: -6...6, step: 0.5) { "\($0.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))) dB" }
                    note("Mochy listens to each song and brings it to one level over its first seconds.")
                }
                .padding(14).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: prefs.on(.loudness)).animation(.easeInOut(duration: 0.3), value: prefs.on(.normalize))
    }

    private var atmos: some View {
        frame("Dolby Atmos & surround") {
            HStack(spacing: 10) { Ic("dolby", 20); Text("Dolby Atmos & surround").type(16, .semibold, em: -0.03) }.foregroundStyle(.white).padding(.horizontal, 6)
            ForEach([("Atmos decoder", "Yes"), ("iPhone spatializer", AudioRoute.now().spatial ? "On" : "Off")], id: \.0) { name, value in
                HStack { Text(name).foregroundStyle(.white.opacity(0.6)); Spacer(); Text(value).foregroundStyle(.white) }.type(14, .medium, em: -0.03).padding(.horizontal, 6)
            }
            note("The iPhone itself plays Atmos and turns stereo into Spatial Audio on AirPods. Switch that in Control Center: hold the volume bar.")
        }
    }

    private var speed: some View {
        frame("Playback speed") {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Playback speed").type(16, .semibold, em: -0.03)
                    Text(prefs.on(.keepPitch) ? "Pitch stays where it is" : "Pitch follows the speed, like a record").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                step("remove", "Slower", -0.05)
                Text(Self.times(prefs.number(.speed))).type(17, .bold, em: -0.03).monospacedDigit().frame(minWidth: 52)
                step("add", "Faster", 0.05)
            }
            .foregroundStyle(.white).padding(.horizontal, 4)
            Chips(names: ["Normal", "Slowed", "Slowed + reverb", "Nightcore"], selected: speedName) { pick($0) }.padding(.horizontal, -14)
            VStack(spacing: 14) {
                LabSlider(title: "Speed", value: number(.speed), range: 0.5...2, step: 0.05, label: Self.times)
                Button { Haptic.tick(); prefs.set(.keepPitch, !Pref.keepPitch.on) } label: {
                    HStack { Text("Preserve pitch").type(14, .semibold, em: -0.03).foregroundStyle(.white); Spacer(); MochySwitch(on: prefs.on(.keepPitch)) }
                }
                .buttonStyle(.plain).id("Preserve pitch").accessibilityValue(prefs.on(.keepPitch) ? "On" : "Off")
                LabSlider(title: "Pitch", value: number(.pitch), range: -6...6, step: 1) { "\(Int($0)) semitones" }.id("Pitch")
            }
            .padding(14).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18))
            HStack {
                Spacer()
                Button { Haptic.tap(); pick("Normal") } label: { HStack(spacing: 6) { Ic("refresh", 16); Text("Reset").type(14, .semibold, em: -0.03) }.foregroundStyle(.white.opacity(speedName == "Normal" ? 0.35 : 1)) }
            }
            .padding(.horizontal, 6)
        }
    }

    static func times(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) + "×" }

    private var speedName: String {
        let s = prefs.number(.speed), keep = prefs.on(.keepPitch), pitch = prefs.number(.pitch)
        if s == 1, pitch == 0 { return "Normal" }
        if abs(s - 0.85) < 0.01, !keep { return prefs.on(.reverb) ? "Slowed + reverb" : "Slowed" }
        return abs(s - 1.25) < 0.01 && !keep ? "Nightcore" : ""
    }

    private func pick(_ name: String) {
        let speed = name.hasPrefix("Slowed") ? 0.85 : name == "Nightcore" ? 1.25 : 1
        prefs.set(.keepPitch, name == "Normal")
        prefs.set(.pitch, 0.0)
        prefs.set(.speed, speed)
        if name == "Slowed + reverb" { prefs.set(.reverbRoom, "Hall"); prefs.set(.reverbMix, 0.24); prefs.set(.reverb, true) } else if name == "Slowed" { prefs.set(.reverb, false) }
    }

    private func step(_ icon: String, _ label: String, _ change: Double) -> some View {
        Button { Haptic.tick(); prefs.set(.speed, min(max(((Pref.speed.number + change) * 20).rounded() / 20, 0.5), 2)) } label: { Ic(icon, 18).frame(width: 36, height: 36).background(.white.opacity(0.06), in: Circle()) }.accessibilityLabel(label)
    }
}

/// Settings of several effects at once.
struct FXPreset: Identifiable {
    var id: String { name }
    let name: String
    let values: [Pref: Any]
    private static let off: [Pref: Any] = [.reverb: false, .eightD: false, .spatial: false, .mono: false, .loudness: false, .speed: 1.0, .pitch: 0.0, .keepPitch: true]
    static let all: [FXPreset] = [
        .init(name: "None", values: [:]),
        .init(name: "Late night drive", values: [.reverb: true, .reverbRoom: "Plate", .reverbMix: 0.18, .loudness: true, .loudnessMode: "Night mode"]),
        .init(name: "Concert", values: [.reverb: true, .reverbRoom: "Stadium", .reverbMix: 0.3, .spatial: true, .spatialMode: "Speakers", .spatialAngle: 45.0]),
        .init(name: "Around you", values: [.eightD: true, .eightDSpeed: 9.0, .reverb: true, .reverbRoom: "Room", .reverbMix: 0.14]),
        .init(name: "Slowed + reverb", values: [.speed: 0.85, .keepPitch: false, .reverb: true, .reverbRoom: "Hall", .reverbMix: 0.24]),
    ]
    @MainActor func apply() { for (pref, value) in Self.off.merging(values, uniquingKeysWith: { $1 }) { Prefs.shared.set(pref, value) } }
    @MainActor static var current: String? {
        all.first { preset in
            off.merging(preset.values) { $1 }.allSatisfy { pref, value in
                switch value {
                case let b as Bool: Prefs.shared.on(pref) == b
                case let d as Double: abs(Prefs.shared.number(pref) - d) < 0.001
                case let s as String: Prefs.shared.text(pref) == s
                default: false
                }
            }
        }?.name
    }
}

// MARK: Pictures

private let ink = Color.white.opacity(0.9)
private let dim = Color.white.opacity(0.3)

private struct StageArt: View {
    var body: some View {
        Canvas { c, s in
            for i in 0..<5 {
                let y = s.height * (0.45 + CGFloat(i) * 0.12), inset = s.width * (0.32 - CGFloat(i) * 0.06)
                c.stroke(Path { $0.move(to: CGPoint(x: inset, y: y)); $0.addLine(to: CGPoint(x: s.width - inset, y: y)) }, with: .color(dim), lineWidth: 1)
            }
            for (x, y) in [(0.35, 0.4), (0.5, 0.3), (0.66, 0.44)] { c.fill(Path(ellipseIn: CGRect(x: s.width * x - 6, y: s.height * y - 6, width: 12, height: 12)), with: .color(ink)) }
        }
    }
}

private struct MixerArt: View {
    var body: some View {
        HStack { ForEach(0..<2, id: \.self) { _ in Spacer(); RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.14)).frame(width: 24, height: 94).overlay(alignment: .bottom) { Rectangle().fill(ink).frame(height: 3) }; Spacer() } }
    }
}

private struct ReverbArt: View {
    let time: Double, on: Bool
    var body: some View {
        Canvas { c, s in
            let y = s.height / 2, x0 = s.width * 0.14, wall = s.width * 0.75
            c.stroke(Path { $0.addLines([CGPoint(x: x0 - 6, y: y - 4), CGPoint(x: x0, y: y - 4), CGPoint(x: x0 + 8, y: y - 10), CGPoint(x: x0 + 8, y: y + 10), CGPoint(x: x0, y: y + 4), CGPoint(x: x0 - 6, y: y + 4)]); $0.closeSubpath() }, with: .color(ink), lineWidth: 1.5)
            c.stroke(Path { $0.move(to: CGPoint(x: wall, y: y - 38)); $0.addLine(to: CGPoint(x: wall, y: y + 38)) }, with: .color(dim), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            for i in 0..<(on ? 3 : 1) {
                let t = (time * 0.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1), back = t > 0.6
                let r = (wall - x0 - 14) * (back ? CGFloat(1 - (t - 0.6) / 0.8) : CGFloat(t / 0.6)) + 12
                c.stroke(Path { $0.addArc(center: CGPoint(x: x0 + 6, y: y), radius: r, startAngle: .degrees(-16), endAngle: .degrees(16), clockwise: false) },
                         with: .color(.white.opacity(back ? 0.35 : 0.9 - t * 0.5)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
    }
}

private struct OrbitArt: View {
    let time: Double, seconds: Double, on: Bool
    var body: some View {
        Canvas { c, s in
            let middle = CGPoint(x: s.width / 2, y: s.height / 2)
            c.stroke(Path(ellipseIn: CGRect(x: middle.x - 74, y: middle.y - 34, width: 148, height: 68)), with: .color(dim), style: StrokeStyle(lineWidth: 1.2, dash: [3, 5]))
            c.stroke(Path(ellipseIn: CGRect(x: middle.x - 13, y: middle.y - 13, width: 26, height: 26)), with: .color(ink), lineWidth: 1.6)
            let a = on ? time * 2 * .pi / max(seconds, 1) : -0.6
            let size = 7 + 3 * cos(a + .pi)
            c.fill(Path(ellipseIn: CGRect(x: middle.x + 74 * sin(a) - size, y: middle.y - 34 * cos(a) - size, width: size * 2, height: size * 2)), with: .color(ink))
        }
    }
}

private struct LoudArt: View {
    let time: Double, on: Bool
    var body: some View {
        Canvas { c, s in
            for i in 0..<34 {
                let wave = abs(sin(Double(i) * 0.7 + time * 3) * sin(Double(i) * 0.21 + time))
                let h = s.height * CGFloat(on ? 0.45 + wave * 0.3 : 0.12 + wave * 0.6)
                c.fill(Path(roundedRect: CGRect(x: s.width / 2 - 34 * 4 + CGFloat(i) * 8, y: (s.height - h) / 2, width: 3.5, height: h), cornerRadius: 1.7), with: .color(.white.opacity(0.75)))
            }
        }
    }
}

private struct HeadArt: View {
    let time: Double, angle: Double, on: Bool
    var body: some View {
        Canvas { c, s in
            let m = CGPoint(x: s.width / 2, y: s.height * 0.66)
            c.stroke(Path(ellipseIn: CGRect(x: m.x - 17, y: m.y - 17, width: 34, height: 34)), with: .color(ink), lineWidth: 1.6)
            c.stroke(Path { $0.addLines([CGPoint(x: m.x - 4, y: m.y - 17), CGPoint(x: m.x, y: m.y - 24), CGPoint(x: m.x + 4, y: m.y - 17)]) }, with: .color(ink), lineWidth: 1.6)
            c.fill(Path(ellipseIn: CGRect(x: m.x - 11, y: m.y - 4, width: 8, height: 8)), with: .color(Color(hex: 0x6BA5FF)))
            c.fill(Path(ellipseIn: CGRect(x: m.x + 3, y: m.y - 4, width: 8, height: 8)), with: .color(Color(hex: 0xFF7B7B)))
            guard on else { return }
            for side in [-1.0, 1] {
                let a = side * angle * .pi / 180, x = m.x + 70 * sin(a), y = m.y - 70 * cos(a)
                c.fill(Path(roundedRect: CGRect(x: x - 7, y: y - 6, width: 14, height: 12), cornerRadius: 3), with: .color(ink))
                c.stroke(Path { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: m.x - side * 17, y: m.y)) }, with: .color(dim), style: StrokeStyle(lineWidth: 1, dash: [3, 4], dashPhase: -time * 12))
            }
        }
    }
}

private struct MonoArt: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x6BA5FF, opacity: 0.7)).frame(width: 46).offset(x: on ? 0 : -44)
            Circle().fill(Color(hex: 0xFF7B7B, opacity: 0.7)).frame(width: 46).offset(x: on ? 0 : 44)
        }
        .blendMode(.screen).animation(Motion.spring(0.7, 160), value: on)
    }
}

private struct VolumeArt: View {
    let limit: Double, on: Bool
    var body: some View {
        Canvas { c, s in
            func y(_ t: CGFloat) -> CGFloat { s.height - 12 - (s.height - 26) * (on ? pow(t, 2.4) * CGFloat(limit) : t) }
            func x(_ t: CGFloat) -> CGFloat { 16 + (s.width - 32) * t }
            for i in 1...10 { let t = CGFloat(i) / 10; c.stroke(Path { $0.move(to: CGPoint(x: x(t), y: s.height - 12)); $0.addLine(to: CGPoint(x: x(t), y: y(t))) }, with: .color(dim), lineWidth: 1) }
            c.stroke(Path { p in p.move(to: CGPoint(x: x(0), y: y(0))); for i in 1...40 { let t = CGFloat(i) / 40; p.addLine(to: CGPoint(x: x(t), y: y(t))) } }, with: .color(ink), lineWidth: 2)
            c.fill(Path(ellipseIn: CGRect(x: x(1) - 6, y: y(1) - 6, width: 12, height: 12)), with: .color(.white))
        }
    }
}

// MARK: Transition

struct TransitionView: View {
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    var body: some View {
        SettingsPage(title: "Transition") { _ in
            VStack(alignment: .leading, spacing: 18) {
                Canvas { c, s in
                    for i in 0..<44 {
                        let t = CGFloat(i) / 43, out = 1 - smoothstep(0.35, 0.65, t), into = smoothstep(0.35, 0.65, t)
                        let h = s.height * 0.62 * (0.45 + 0.55 * abs(sin(CGFloat(i) * 1.3))) * max(out, into, 0.25)
                        c.fill(Path(roundedRect: CGRect(x: 14 + (s.width - 28) * t, y: (s.height - h) / 2, width: 3, height: h), cornerRadius: 1.5), with: .color(.white.opacity(0.28)))
                    }
                    c.stroke(FadeSketch().path(in: CGRect(x: 10, y: 20, width: s.width - 20, height: s.height - 40)), with: .color(.white.opacity(prefs.on(.fade) ? 0.95 : 0.35)), lineWidth: 2)
                }
                .frame(height: 170).background(Color(hex: 0x0C0C0D), in: RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
                line("Enable fade", "The next song starts under the end of this one.", .fade)
                if prefs.on(.fade) {
                    line("Blend skips", "Fades when you skip a song too.", .fadeSkips)
                    LabSlider(title: "Length", value: Binding(get: { prefs.number(.fadeSeconds) }, set: { prefs.set(.fadeSeconds, $0) }), range: 0.5...10, step: 0.5) { "\($0.formatted()) s" }.id("Fade length")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Curve").type(14, .semibold, em: -0.03).foregroundStyle(.white)
                        Segments(names: ["Smooth", "Linear", "Quick"], selected: prefs.text(.fadeCurve)) { prefs.set(.fadeCurve, $0) }
                    }
                }
            }
            .padding(18).background(Theme.field, in: RoundedRectangle(cornerRadius: 28)).padding(.bottom, 18)
            .animation(.easeInOut(duration: 0.3), value: prefs.on(.fade))
            RowGroup(section: RowSection(title: "CrossMix", rows: [
                .blocked("Let Mochy choose", "sparks", "CrossMix lines songs up on their beat with Mochy's own engine, which isn't built for iPhone. Fades do work."),
                .blocked("Tempo match", "speed", "Part of CrossMix, which isn't built for iPhone."),
                .blocked("Stunts", "gradient", "Part of CrossMix, which isn't built for iPhone."),
            ]))
            Text("Works between your own files and songs from Audius. YouTube's player can't fade.").type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 6)
        }
    }

    private func line(_ title: String, _ detail: String, _ pref: Pref) -> some View {
        Button { Haptic.tick(); prefs.set(pref, !pref.on) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(16, .semibold, em: -0.03).foregroundStyle(.white)
                    Text(detail).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.leading)
                }
                Spacer()
                MochySwitch(on: prefs.on(pref))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).id(title).accessibilityValue(prefs.on(pref) ? "On" : "Off").accessibilityIdentifier("switch-" + pref.rawValue)
    }
}

// MARK: Audio Pass

/// What the sound comes out of right now.
struct AudioRoute {
    let name: String
    let port: AVAudioSession.Port
    let rate: Double
    let channels: Int
    let delay: TimeInterval
    let spatial: Bool

    @MainActor static func now() -> AudioRoute {
        let session = AVAudioSession.sharedInstance()
        let out = session.currentRoute.outputs.first
        return AudioRoute(name: out?.portName ?? "iPhone", port: out?.portType ?? .builtInSpeaker, rate: session.sampleRate, channels: session.outputNumberOfChannels,
                          delay: session.outputLatency, spatial: out?.isSpatialAudioEnabled ?? false)
    }
    var external: Bool { port != .builtInSpeaker && port != .builtInReceiver }
    var kind: String {
        switch port {
        case .usbAudio: "USB DAC"
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: "Bluetooth"
        case .headphones, .lineOut: "Headphones"
        case .airPlay: "AirPlay"
        case .HDMI: "TV or HDMI"
        case .carAudio: "CarPlay"
        default: "Phone speaker"
        }
    }
}

/// How untouched a song reaches the ears, worked out from what really happens to it.
struct SignalPath {
    struct Step: Identifiable { var id: String { name }; let name: String; let value: String; let clean: Bool; let cost: Int }
    let steps: [Step]
    var score: Int { max(100 - steps.reduce(0) { $0 + $1.cost }, 0) }

    @MainActor static func now(_ player: PlayerModel) -> SignalPath {
        let route = AudioRoute.now(), sound = Sound.stored()
        let format = StreamInfo.format(player.current)
        let lossless = ["FLAC", "ALAC", "WAV", "AIFF"].contains(format)
        let song = player.stream.tap.sampleRate ?? 44100
        let same = abs(song - route.rate) < 1
        func k(_ r: Double) -> String { (r / 1000).formatted(.number.precision(.fractionLength(0...1))) + " kHz" }
        let wireless = route.kind == "Bluetooth"
        return SignalPath(steps: [
            Step(name: "Path", value: "iPhone's shared mixer", clean: false, cost: 10),
            Step(name: "Source", value: player.current == nil ? "Nothing playing" : (lossless ? "Lossless, " : "Lossy, ") + format, clean: lossless, cost: lossless ? 0 : 35),
            Step(name: "Resampling", value: same ? "None, \(k(song))" : "\(k(song)) → \(k(route.rate))", clean: same, cost: same ? 0 : 10),
            Step(name: "Effects", value: sound.isPlain && player.rate == 1 ? "None" : "Audio Lab changes it", clean: sound.isPlain && player.rate == 1, cost: sound.isPlain && player.rate == 1 ? 0 : 20),
            Step(name: "Output", value: wireless ? "\(route.name), sent wirelessly" : route.name, clean: !wireless, cost: wireless ? 20 : 0),
        ])
    }
}

struct AudioPassView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var route = AudioRoute.now()

    var body: some View {
        LabPage(first: "Dac's", second: "stuff") {
            VStack(alignment: .leading, spacing: 12) {
                Text("STATUS").font(.system(size: 11, design: .monospaced)).tracking(1).foregroundStyle(.white.opacity(0.4))
                HStack(spacing: 10) {
                    Circle().fill(Color(hex: route.external ? 0x8BE07A : 0x5C5C63)).frame(width: 9, height: 9)
                    Text(route.external ? "Connected" : "Not connected").type(22, .bold)
                }
                if !route.external { Text("Plug in some USB DAC / connect your headphones.").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
                ForEach([("Output", route.name), ("Kind", route.kind), ("Quality", "\((route.rate / 1000).formatted(.number.precision(.fractionLength(0...1)))) kHz · \(route.channels) channels"), ("Delay", "\(Int(route.delay * 1000)) ms")], id: \.0) { name, value in
                    HStack { Text(name).foregroundStyle(.white.opacity(0.5)); Spacer(); Text(value).multilineTextAlignment(.trailing) }.type(14, .medium, em: -0.03)
                }
            }
            .foregroundStyle(.white).padding(20).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0x1A1A1C), in: RoundedRectangle(cornerRadius: 26))
            heading("Optstions")
            off("Use the DAC when connected", "iPhone always switches to a USB DAC by itself when you plug it in.", on: true)
            off("Hi-res output (32-bit)", "iPhone picks the output format itself. A USB DAC above 48 kHz is used when it offers it.")
            heading("Exclusibve stugf")
            off("Mochy own Hi-fi resampler", "Every sound on iPhone goes through the system's own mixer. Apps can't replace it.")
            off("Bit-perfect passthrough", "Every sound on iPhone goes through the system's own mixer. Apps can't go around it.")
            signal
        }
        .onAppear { route = .now() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in route = .now() }
    }

    private func heading(_ text: String) -> some View { Text(text).type(20, .bold).foregroundStyle(Color(hex: 0x9A9AA0)).padding(.top, 14).padding(.leading, 4) }

    private func off(_ title: String, _ why: String, on: Bool = false) -> some View {
        Button { Haptic.tap(); router.say(why) } label: {
            HStack { Text(title).type(15, .semibold, em: -0.03); Spacer(); MochySwitch(on: on) }.foregroundStyle(.white)
                .padding(.horizontal, 20).frame(height: 66).background(Color(hex: 0x1A1A1C), in: RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain).opacity(0.38).id(title).accessibilityHint(why)
    }

    private var signal: some View {
        let path = SignalPath.now(player)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Signal path").type(16, .semibold, em: -0.03)
            Text("Everything that happens to the song between its source and your ears.").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
            SignalScore(path: path).padding(16).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20))
        }
        .foregroundStyle(.white).padding(18).background(Color(hex: 0x1A1A1C), in: RoundedRectangle(cornerRadius: 26)).id("Signal path")
    }
}

struct SignalScore: View {
    let path: SignalPath
    private var tint: Color { Color(hex: path.score > 75 ? 0x8BE07A : path.score > 45 ? 0xF2C94C : 0xF27A7A) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Signal integrity").type(20, .bold); Spacer(); Text("\(path.score)/100").type(22, .bold).foregroundStyle(tint) }
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.12)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: geo.size.width * CGFloat(path.score) / 100) }
            }
            .frame(height: 5)
            ForEach(path.steps) { step in
                HStack(alignment: .top) {
                    Text(step.name).foregroundStyle(.white.opacity(0.5))
                    Spacer(minLength: 20)
                    Text(step.value).foregroundStyle(step.clean ? Color(hex: 0x8BE07A) : Color(hex: 0xF2C94C)).multilineTextAlignment(.trailing)
                    Ic(step.clean ? "check" : "warning", 15).foregroundStyle(step.clean ? Color(hex: 0x8BE07A) : Color(hex: 0xF2C94C))
                }
                .type(13, .medium, em: -0.03)
            }
        }
        .foregroundStyle(.white)
    }
}

/// What the format badge on the player says.
enum StreamInfo {
    static func format(_ track: Track?) -> String {
        guard let track else { return "" }
        switch track.source {
        case .audius: return "MP3"
        case .youtube: return "YOUTUBE"
        default:
            let known = track.format.isEmpty ? (track.location as NSString).pathExtension : track.format
            return known.isEmpty ? "DEMO" : known.uppercased()
        }
    }

    @MainActor static func badge(_ player: PlayerModel) -> String {
        if Prefs.shared.on(.larp) { let l = LarpLevel.current; return "FLAC · \(l.bits)-BIT · \(l.rate) KHZ" }
        let format = format(player.current)
        guard Prefs.shared.on(.sampleRate), player.current?.source != .youtube, let rate = player.stream.tap.sampleRate else { return format }
        return "\(format) · \((rate / 1000).formatted(.number.precision(.fractionLength(1)))) KHZ"
    }
}

/// Tapping the badge tells the song's whole road, true or larped.
struct StreamInfoSheet: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        SheetFrame(title: "Stream info") {
            if Prefs.shared.on(.larp) {
                let level = LarpLevel.current
                Text(level.dac).type(17, .bold).foregroundStyle(.white)
                Text(level.lead).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.bottom, 14)
                facts([("Bit depth", "\(level.bits)-bit"), ("Sample rate", "\(level.rate) kHz"), ("Bitrate", "\((level.bits * level.rate * 2).formatted()) kbps")] + level.facts)
            } else {
                facts([("Song", player.current?.title ?? ""), ("Format", StreamInfo.badge(player)), ("From", from)]).padding(.bottom, 16)
                SignalScore(path: .now(player)).padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    private var from: String {
        switch player.current?.source {
        case .audius: "Audius"
        case .youtube: "YouTube's own player"
        case .file: "Your files"
        default: "Demo"
        }
    }

    private func facts(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 11) {
            ForEach(rows, id: \.0) { name, value in
                HStack(alignment: .top) { Text(name).foregroundStyle(.white.opacity(0.5)); Spacer(minLength: 24); Text(value).foregroundStyle(.white).multilineTextAlignment(.trailing) }.type(14, .medium, em: -0.03)
            }
        }
        .padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20))
    }
}
