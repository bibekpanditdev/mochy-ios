import SwiftUI

/// Settings itself: tiles or a list, a search over every setting, and two suggestions.
/// Sources: MochySettingsScreen.kt, SettingsGridView.kt, SettingsRecommendations.kt.
struct SettingsHome: View {
    @State private var query = ""
    @State private var fold = Fold()
    @State private var tips = Suggestion.pick()
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if searching { results } else if prefs.on(.settingsList) { list } else { grid }
                if !searching { switcher }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, screen.top + 176)
            .onGeometryChange(for: CGFloat.self) { (-$0.frame(in: .scrollView).minY / 96).clamped } action: { fold.amount = $0 }
            .animation(.easeInOut(duration: 0.18), value: searching)
        }
        .clearsBars()
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .top) { SettingsHomeHeader(fold: fold, query: $query) }
        .ignoresSafeArea(edges: .top)
        .background(.black)
    }

    private func heading(_ text: String, top: CGFloat = 22) -> some View {
        Text(text).type(14, .medium, em: -0.03).foregroundStyle(Color(hex: 0xAEAEB2)).padding(.top, top).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
    }

    private func pair(_ a: Place, _ b: Place) -> some View {
        HStack(spacing: 10) { SettingsTile(place: a); SettingsTile(place: b) }
    }

    @ViewBuilder private var grid: some View {
        heading("Recommendations", top: 2)
        suggestions
        heading("Audio Stuff")
        VStack(spacing: 10) { pair(.audioLab, .playback); SettingsTile(place: .audioQuality) }
        heading("App Behaviour and looks")
        VStack(spacing: 10) { SettingsTile(place: .customise); pair(.nowPlaying, .appManager); pair(.appBehaviour, .security) }
        heading("Integrations & module")
        VStack(spacing: 10) { pair(.integrations, .modules); SettingsTile(place: .devices); SettingsTile(place: .store) }
        heading("App usage")
        SettingsTile(place: .storage)
    }

    private var suggestions: some View {
        VStack(spacing: 0) {
            ForEach(tips) { tip in
                if tip.id != tips.first?.id { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.8).padding(.horizontal, 18) }
                Button { Haptic.tap(); router.show(tip.place, row: tip.row) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Ic(tip.icon, 18).padding(.bottom, 7)
                        Text(tip.title).type(15, .semibold, em: -0.035).padding(.bottom, 2)
                        Text("settings/" + tip.place.title.lowercased()).type(11.5, .regular, em: -0.02).foregroundStyle(.white.opacity(0.55))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 15)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPress(corner: 0, spill: 0))
            }
        }
        .background(Theme.settingsCard)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    // MARK: List

    private var list: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Recommended for you").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)).padding(.bottom, 12)
                ForEach(tips) { tip in
                    if tip.id != tips.first?.id { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.8).padding(.vertical, 14) }
                    Button { Haptic.tap(); router.show(tip.place, row: tip.row) } label: {
                        HStack(spacing: 14) {
                            Ic(tip.icon, 20).frame(width: 40, height: 40).background(Color(hex: 0x333338), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tip.title).type(16, .bold, em: -0.035).multilineTextAlignment(.leading)
                                Text("Settings › " + tip.place.title).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressBounce(scale: 0.98))
                }
            }
            .foregroundStyle(.white).padding(16)
            .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
            Button { Haptic.tap(); router.open(.setting(.store)) } label: {
                HStack(spacing: 18) {
                    Image("mochy/mochy_box").resizable().scaledToFit().frame(height: 96)
                    Text("Module Store").type(24, .bold, em: -0.04).foregroundStyle(.white)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).frame(height: 108).background(Color(hex: 0x1C1C1E)).clipShape(RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(PressBounce(scale: 0.98)).accessibilityIdentifier("tile-store")
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.vertical, 4)
            ForEach([Place.audioLab, .audioQuality, .playback, .nowPlaying, .appBehaviour, .customise, .storage, .security, .integrations, .devices, .modules, .appManager]) { place in
                Button { Haptic.tap(); router.open(.setting(place)) } label: {
                    HStack(spacing: 14) {
                        Ic(place.icon, 20).frame(width: 40, height: 40).background(Color(hex: 0x333338), in: Circle())
                        Text(place == .storage ? "Storage" : place.title).type(17, .semibold, em: -0.035)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 64)
                    .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 22))
                }
                .buttonStyle(PressBounce(scale: 0.98))
                .grows(into: place)
                .accessibilityIdentifier("tile-" + place.rawValue)
            }
        }
    }

    // MARK: Search

    @ViewBuilder private var results: some View {
        let found = SettingsIndex.search(query.trimmingCharacters(in: .whitespaces))
        if found.isEmpty { NothingMatches(query: query) }
        VStack(spacing: 10) {
            ForEach(found) { hit in
                Button { Haptic.tap(); router.show(hit.place, row: hit.row) } label: {
                    HStack(spacing: 14) {
                        Ic(hit.icon, 18).frame(width: 38, height: 38).background(Color(hex: 0x333338), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.title).type(16, .semibold, em: -0.035).multilineTextAlignment(.leading)
                            Text(hit.place.title).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 14)
                    .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(PressBounce(scale: 0.98))
                .accessibilityIdentifier("found-" + hit.title)
            }
        }
    }

    private var switcher: some View {
        let list = prefs.on(.settingsList)
        return VStack(alignment: .leading, spacing: 0) {
            heading("view", top: 24)
            HStack(spacing: 0) {
                ForEach([false, true], id: \.self) { isList in
                    Button { Haptic.tap(); withAnimation(.easeInOut(duration: 0.18)) { prefs.set(.settingsList, isList) } } label: {
                        Image(systemName: isList ? "list.bullet" : "square.grid.2x2.fill").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(isList == list ? 0.95 : 0.55))
                            .frame(width: 54, height: 42).contentShape(Rectangle())
                    }
                    .accessibilityLabel(isList ? "List view" : "Grid view")
                    .accessibilityAddTraits(isList == list ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
            .background(alignment: .leading) {
                RoundedRectangle(cornerRadius: 17).fill(Color(hex: 0x3E3E42)).frame(width: 54, height: 34).offset(x: list ? 54 : 0)
                    .animation(Motion.spring(1, 400), value: list)
            }
            .overlay { Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 16) }
            .padding(.horizontal, 4)
            .background(Color(hex: 0x232325), in: Capsule())
        }
    }
}

/// The mark over the title, both leaving as the search bar moves up beside the avatar.
private struct SettingsHomeHeader: View {
    let fold: Fold
    @Binding var query: String
    @FocusState private var typing: Bool
    @Environment(\.screen) private var screen

    var body: some View {
        let t = query.isEmpty && !typing ? fold.amount : 1
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(0.96), location: 0), .init(color: .black.opacity(0.85), location: 0.6), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: screen.top + 88).opacity(Double(t)).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 6) {
                Image("mochyMark").resizable().scaledToFit().frame(width: 32, height: 32)
                Text("Settings").type(34, .bold).accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(.white)
            .padding(.leading, 20)
            .opacity(Double(1 - t * 1.8)).softBlur(t * 6).offset(y: screen.top + 14 - t * 40)
            ProfileButton().frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 20).padding(.top, screen.top + 8)
            SearchField(prompt: "Search settings", text: $query, focused: $typing)
                .padding(.leading, 20).padding(.trailing, mix(20, 72, t))
                .offset(y: screen.top + mix(106, 6, t))
        }
        .animation(typing || !query.isEmpty ? Motion.bars : nil, value: t == 1)
    }
}

/// A setting worth trying. Two are shown each time Settings opens, never one that is already on.
struct Suggestion: Identifiable {
    var id: String { title }
    let title: String
    let place: Place
    let icon: String
    var row: String?
    var worth: () -> Bool = { true }

    static let all: [Suggestion] = [
        .init(title: "Shape your sound with the equalizer", place: .equalizer, icon: "equalizer") { !Pref.equalizer.on },
        .init(title: "Try spatial audio on your headphones", place: .audioFX, icon: "spatial_tracking_apple") { !Pref.spatial.on },
        .init(title: "Blend each song into the next", place: .transition, icon: "linear_scale") { Pref.crossfade == 0 },
        .init(title: "Pick how good your streams sound", place: .audioQuality, icon: "graphic_eq"),
        .init(title: "Start playing when your headphones connect", place: .playback, icon: "bluetooth", row: "Resume on Bluetooth connection") { !Pref.resumeOnBluetooth.on },
        .init(title: "Pause when the volume goes all the way down", place: .playback, icon: "volume_off_pause", row: "Pause music when media is muted") { !Pref.pauseWhenMuted.on },
        .init(title: "Use less mobile data while you stream", place: .appBehaviour, icon: "sync", row: "Data saver") { !Pref.dataSaver.on },
        .init(title: "Flex some hi-res numbers with Larp mode", place: .appBehaviour, icon: "sparks", row: "Larp mode") { !Pref.larp.on },
        .init(title: "Make the glass clearer or frostier", place: .customise, icon: "contrast", row: "Blur"),
        .init(title: "Try another lyrics animation", place: .customise, icon: "lyrics", row: "Lyrics animation"),
        .init(title: "Give the player a new look", place: .customise, icon: "palette", row: "Player styles"),
        .init(title: "Choose what swiping a song does", place: .customise, icon: "swipe", row: "Gesture"),
        .init(title: "Bring your playlists over from another app", place: .imports, icon: "sync"),
    ]

    static func pick() -> [Suggestion] {
        var seen: Set<Place> = []
        return Array(all.filter { $0.worth() }.shuffled().filter { seen.insert($0.place).inserted }.prefix(2))
    }
}

/// Finds a setting by its words, on any page.
enum SettingsIndex {
    struct Hit: Identifiable {
        var id: String { place.rawValue + title }
        let title: String
        let place: Place
        let icon: String
        var row: String?
    }

    /// Pages that are not made of rows, with what is on them.
    private static let extra: [Place: [String]] = [
        .equalizer: ["Graph editor", "Bands", "Low shelf", "High shelf", "Peak", "Preamp", "Auto preamp", "AutoEQ", "Headphone correction", "Equalizer presets"],
        .audioFX: ["Presets", "3D Sims", "Sound Mixer", "Reverb", "8D Audio", "Loudness", "Audio normalization", "Spatial audio", "Crossfeed", "Mono audio", "Dolby Atmos & surround", "Playback speed", "Preserve pitch", "Pitch", "Exponential volume", "Volume limit"],
        .stageRoom: ["HRTF", "Virtual room", "Speakers", "Room size", "Walls", "Vocal", "Ambience"],
        .soundMixer: ["Buses", "LiveProg", "EEL2", "Loudness", "LUFS", "Compressor", "Limiter", "Saturation", "Delay", "Chorus"],
        .transition: ["Gapless playback without crossfade", "Auto Crossfade", "Manual Crossfade", "CrossMix", "Keep gapless albums intact", "Enable fade", "Blend skips", "Fade length", "Layered effect"],
        .audioPass: ["Use the DAC when connected", "Hi-res output (32-bit)", "Mochy own Hi-fi resampler", "Bit-perfect passthrough", "Signal path"],
        .audioQuality: ["Streaming order", "Download order", "Provider wait"],
        .customise: ["Icons", "Font", "Rounded corners", "Player styles", "Home styles", "Blur", "Blur strength", "Element blur", "Animation", "Swipe a page to close", "Lyrics animation", "Romanisation", "Gesture", "Hide Top Bar", "Hide Bottom Bar"],
        .storage: ["Set music cache limit", "Remove all music & cover cache", "Export user data", "Import user data"],
        .modules: ["Add modules", "Make your own module", "Looks", "Sources"],
        .sources: ["Audius", "YouTube", "InnerTubeX", "YouTube API key", "Lyrics Pack", "Your files"],
        .integrations: ["YouTube Music", "Discord", "Last.fm", "Libre.fm", "ListenBrainz", "Backup"],
        .stats: [], .appManager: ["Nodes"], .devices: [], .store: [], .logs: [], .socials: [], .imports: ["Import from .csv", "Import songs"], .contributors: ["Licences", "Credits", "Version"],
        .support: [], .playground: [],
    ]

    @MainActor static let all: [Hit] = {
        let router = Router()
        let rows = [Place.appBehaviour, .playback, .nowPlaying, .security].flatMap { place in
            SettingsRows.sections(place, router).flatMap(\.rows).filter { $0.blocked == nil }.map { Hit(title: $0.title, place: place, icon: $0.icon.isEmpty ? place.icon : $0.icon, row: $0.title) }
        }
        let named = extra.keys.sorted { $0.rawValue < $1.rawValue }.flatMap { place in
            [Hit(title: place.title, place: place, icon: place.icon)] + extra[place]!.map { Hit(title: $0, place: place, icon: place.icon, row: $0) }
        }
        return [Place.audioLab, .playback, .nowPlaying, .appBehaviour, .security].map { Hit(title: $0.title, place: $0, icon: $0.icon) } + named + rows
    }()

    @MainActor static func search(_ query: String) -> [Hit] {
        let words = query.split(separator: " ")
        var seen: Set<String> = []
        return all.filter { hit in words.allSatisfy { "\(hit.title) \(hit.place.title)".localizedStandardContains($0) } }
            .sorted { a, b in a.title.localizedStandardContains(query) && !b.title.localizedStandardContains(query) }
            .filter { seen.insert($0.id).inserted }
    }
}
