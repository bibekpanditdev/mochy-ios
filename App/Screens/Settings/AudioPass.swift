import AVFoundation
import SwiftUI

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
        let plain = sound.isPlain && player.rate == 1 && !Pref.stageEnabled.on && !Pref.mixerEnabled.on
        return SignalPath(steps: [
            Step(name: "Path", value: "iPhone's shared mixer", clean: false, cost: 10),
            Step(name: "Source", value: player.current == nil ? "Nothing playing" : (lossless ? "Lossless, " : "Lossy, ") + format, clean: lossless, cost: lossless ? 0 : 35),
            Step(name: "Resampling", value: same ? "None, \(k(song))" : "\(k(song)) → \(k(route.rate))", clean: same, cost: same ? 0 : 10),
            Step(name: "Effects", value: plain ? "None" : "Audio Lab changes it", clean: plain, cost: plain ? 0 : 20),
            Step(name: "Output", value: wireless ? "\(route.name), sent wirelessly" : route.name, clean: !wireless, cost: wireless ? 20 : 0),
        ])
    }
}

/// Source: ui/screens/audiolab/AudioPassScreen.kt.
struct AudioPassView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var route = AudioRoute.now()
    private let prefs = Prefs.shared
    /// The iPhone's sound always takes this road, so these can't be changed from an app.
    private static let mixer = "Every sound on iPhone goes through the system's own mixer. Apps can't go around it."

    var body: some View {
        LabPage(LabHeading(first: "Dac's", second: "stuff", sizes: (64, 30), dim: (false, true), badge: "BETA", note: route.kind == "USB DAC" ? "\(route.name) · USB DAC" : route.kind)) {
            status.padding(.bottom, 24)
            LabTitle("Optstions")
            HStack(spacing: 12) {
                tile("Use the DAC when connected", on: true, "iPhone switches to a USB DAC by itself when you plug it in.")
                tile("Hi-res output (32-bit)", on: false, "iPhone picks the output format itself, up to what the DAC offers.")
            }
            .fixedSize(horizontal: false, vertical: true).padding(.bottom, 24)
            LabTitle("Exclusibve stugf")
            VStack(spacing: 12) {
                LabCard(padding: 10) { LabToggle("Mochy own Hi-fi resampler", on: false, why: Self.mixer) }
                LabCard(padding: 10) { LabToggle("Bit-perfect passthrough", on: false, why: Self.mixer) }
                signal
            }
        }
        .onAppear { route = .now() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in route = .now() }
    }

    private var status: some View {
        let title = !route.external ? "Not connected" : route.kind == "Headphones" || route.kind == "Bluetooth" ? route.kind : "Connected"
        let note = !route.external ? "Plug in some USB DAC / connect your headphones."
            : route.kind == "Bluetooth" ? "Bluetooth always re-encodes the music, so it's never bit-perfect. A better codec just loses less." : "The sound goes to \(route.name)."
        let rate = (route.rate / 1000).formatted(.number.precision(.fractionLength(0...1))) + " kHz"
        return LabCard(padding: 20) {
            Text("status").type(20, .bold, em: -0.02).foregroundStyle(Color(hex: 0x8E8E93))
            Text(title).type(34, .bold, em: -0.03).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).padding(.bottom, 14)
            Lab.line.frame(height: 1).padding(.bottom, 14)
            LabNote(note).padding(.bottom, 12)
            VStack(alignment: .leading, spacing: 7) {
                ForEach([("Output", route.name), ("iPhone mixer", rate), ("Channels", "\(route.channels)"), ("Delay", "\(Int(route.delay * 1000)) ms")], id: \.0) { key, value in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(key.uppercased()).font(.system(size: 10, design: .monospaced)).foregroundStyle(Lab.faint).frame(width: 104, alignment: .leading)
                        Text(value).font(.system(size: 11, design: .monospaced)).foregroundStyle(Lab.pale)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func tile(_ title: String, on: Bool, _ why: String) -> some View {
        Button { Haptic.tap(); router.say(why) } label: {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).type(15, .semibold, em: -0.02).foregroundStyle(.white).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                MochySwitch(on: on)
            }
            .padding(.horizontal, 18).padding(.vertical, 16).opacity(0.4).background(Lab.card, in: RoundedRectangle(cornerRadius: 26)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).id(title).accessibilityHint(why)
    }

    private var signal: some View {
        LabCard(padding: 10) {
            LabToggle("Signal path", .signalPath, detail: "Stream info shows each song's whole road to your ears, and what changes it on the way.")
            if prefs.on(.signalPath) {
                Group {
                    if player.current == nil { LabPanel { LabNote("Play a song to see its signal path.") } } else { LabPanel { SignalScore(path: .now(player)).padding(.vertical, 6) } }
                }
                .padding(.top, 10).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: prefs.on(.signalPath))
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
    @MainActor static func format(_ track: Track?) -> String {
        guard let track else { return "" }
        if let file = Downloads.shared.files[track.id] { return file.pathExtension.uppercased() }
        switch track.source {
        case .audius: return "MP3"
        case .youtube: return "YOUTUBE"
        case .tube: return "AAC"
        case .monochrome: return track.format.isEmpty ? "FLAC" : track.format.uppercased()
        case .jioSaavn: return track.format.isEmpty ? "AAC 320" : track.format.uppercased()
        case .navidrome: return track.format.isEmpty ? "FLAC" : track.format.uppercased()
        case .webModule: return track.format.isEmpty ? "STREAM" : track.format.uppercased()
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
                if Prefs.shared.on(.signalPath) { SignalScore(path: .now(player)).padding(16).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20)) }
            }
        }
    }

    private var from: String {
        let downloaded = Downloads.shared.files[player.current?.id ?? ""] != nil
        switch player.current?.source {
        case .audius: return downloaded ? "Audius, downloaded" : "Audius"
        case .youtube: return downloaded ? "YouTube, downloaded" : "YouTube's own player"
        case .tube: return downloaded ? "YouTube Music, downloaded" : "YouTube Music"
        case .monochrome: return downloaded ? "Monochrome FLAC, downloaded" : "Monochrome FLAC"
        case .jioSaavn: return downloaded ? "JioSaavn, downloaded" : "JioSaavn"
        case .navidrome: return downloaded ? "Navidrome, downloaded" : "Navidrome"
        case .webModule:
            let name = player.current.flatMap { CustomModules.shared.moduleName(for: $0) } ?? "Custom module"
            return downloaded ? "\(name), downloaded" : name
        case .file: return "Your files"
        default: return "Demo"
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
