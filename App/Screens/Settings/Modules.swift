import SwiftUI

/// Where songs, lyrics and song facts come from. Mochy calls them modules.
enum ModuleInfo: String, Hashable, CaseIterable, Identifiable {
    /// The raw values are also the names in the streaming order.
    case files = "Your files", youTube = "YouTube", jioSaavn = "JioSaavn", monochrome = "Monochrome", audius = "Audius", navidrome = "Navidrome", lyricsPack = "Lyrics Pack (9 sources)"
    var id: String { rawValue }

    /// Nil for your own files, which need no switch.
    var pref: Pref? {
        switch self {
        case .files: nil
        case .monochrome: .nodeMonochrome
        case .jioSaavn: .nodeJioSaavn
        case .navidrome: .nodeNavidrome
        case .audius: .nodeAudius
        case .youTube: .nodeYouTube
        case .lyricsPack: .lyricsPack
        }
    }
    @MainActor var on: Bool { pref.map { Prefs.shared.on($0) } ?? true }
    var streams: Bool { self != .lyricsPack }
    var color: Color {
        switch self {
        case .files: Color(hex: 0x1C1C1E)
        case .youTube: Color(hex: 0xE5241B)
        case .jioSaavn: Color(hex: 0x1DB985)
        case .monochrome: Color(hex: 0x2F3136)
        case .audius: Color(hex: 0x7E1BCC)
        case .navidrome: Color(hex: 0x2F6BE4)
        case .lyricsPack: Color(hex: 0xE0B84C)
        }
    }
    private var tube: Bool { Pref.innerTube.on }
    var needs: String {
        switch self {
        case .youTube where !tube: "Needs your own key"
        case .youTube: YouTubeAccount.hasSession ? "Signed in · 1 MB chunked" : "No account · Sign in optional"
        case .jioSaavn: "AAC 320 · No account"
        case .monochrome: "Lossless FLAC · No account"
        case .navidrome: Navidrome.isConfigured ? "Server connected" : "Self-hosted server"
        default: "No account needed"
        }
    }
    var badges: [String] {
        switch self {
        case .files: ["AUDIO", "AS IMPORTED"]
        case .youTube: tube ? ["AUTO", "AAC 256KBPS"] : ["VIDEO", "YOUTUBE'S PLAYER"]
        case .jioSaavn: ["PLAIN AAC", Pref.jioSaavnQuality.text.isEmpty ? "AAC 320" : Pref.jioSaavnQuality.text.uppercased()]
        case .monochrome: Pref.monochromeQuality.text == "AAC" ? ["AAC", "MONOCHROME"] : ["LOSSLESS", "FLAC 16/24-BIT"]
        case .audius: ["AUTO", "MP3 320KBPS"]
        case .navidrome: ["SUBSONIC", Pref.navidromeQuality.text.isEmpty ? "RAW LOSSLESS" : Pref.navidromeQuality.text.uppercased()]
        case .lyricsPack: ["WORD BY WORD", "LRC"]
        }
    }
    var about: String {
        switch self {
        case .files: "The songs you imported from the Files app. They play without internet"
        case .youTube: tube ? "YouTube Music search, home feed, radio, and chunked audio playback with optional account sign-in" : "Search through YouTube's official API, played in YouTube's own player"
        case .jioSaavn: "Plain AAC up to 320 kbps with zero account or API key. Strongest on Indian, Bollywood, Hindi, and Punjabi music, and acts as an instant fallback"
        case .monochrome: "Lossless FLAC (TIDAL catalog) from Monochrome Conductor, Streamer, or Relay servers, with custom server support"
        case .audius: "An open catalogue where artists upload their own songs"
        case .navidrome: "Stream lossless music, playlists, and starred tracks from your own Navidrome or OpenSubsonic server"
        case .lyricsPack: LyricsSource.allCases.map(\.rawValue).joined(separator: ", ") + ". Many songs are timed word by word"
        }
    }
    var note: String {
        switch self {
        case .files: "Your files are always there."
        case .youTube where tube: "Streams in 1 MB chunks to avoid mid-song cutoffs. Sign in below if YouTube asks to verify you aren't a bot; otherwise Mochy falls back automatically to JioSaavn, Monochrome, Navidrome, or Audius."
        case .youTube: "YouTube songs stop when you close the player, lock the iPhone or switch apps, because YouTube only allows its own visible player."
        case .jioSaavn: "Works out of the box with no login or API key. Also steps in automatically if YouTube Music is blocked on your network."
        case .monochrome: "Streams lossless FLAC from conductor.monochrome.st (after its browser check) or any custom Monochrome server you add below."
        case .audius: "Songs play from Audius when it has them, in the order set under Audio Quality. They also play in the background."
        case .navidrome: "Connect your Navidrome, Gonic, or Airsonic server using Subsonic API v1.16.1. Enable HTTP or Local network in Security & privacy for LAN/Tailscale URLs."
        case .lyricsPack: "Sends a song's title, artist, album and length to these services, one after another, until one has its lyrics. Pick which ones under Now playing › Lyrics sources."
        }
    }
    var site: String {
        switch self {
        case .files: "This iPhone"
        case .youTube: "music.youtube.com"
        case .jioSaavn: "jiosaavn.com"
        case .monochrome: "monochrome.st"
        case .audius: "audius.co"
        case .navidrome: "navidrome.org"
        case .lyricsPack: "\(LyricsSource.allCases.count) lyrics services"
        }
    }
    var author: String {
        switch self {
        case .files: "You"
        case .youTube: "Google"
        case .jioSaavn: "JioSaavn"
        case .monochrome: "Monochrome"
        case .audius: "Audius and its artists"
        case .navidrome: "Navidrome / OpenSubsonic"
        case .lyricsPack: "Their communities"
        }
    }

    @MainActor @ViewBuilder func icon(_ size: CGFloat) -> some View {
        Group {
            switch self {
            case .files: Image("mochyMark").resizable().scaledToFit().frame(width: size * 0.42)
            case .youTube: Image(systemName: "play.fill").font(.system(size: size * 0.4))
            case .jioSaavn: Image(systemName: "music.note.list").font(.system(size: size * 0.44))
            case .monochrome: Image(systemName: "waveform.circle.fill").font(.system(size: size * 0.48))
            case .audius: Ic("graphic_eq", size * 0.52)
            case .navidrome: Image(systemName: "server.rack").font(.system(size: size * 0.44))
            case .lyricsPack: Ic("lyrics", size * 0.52)
            }
        }
        .foregroundStyle(.white).frame(width: size, height: size).background(color).clipShape(RoundedRectangle(cornerRadius: size * 0.24)).accessibilityHidden(true)
    }
}

enum ModuleKind: String, Hashable, CaseIterable, Identifiable {
    case looks = "Looks", sources = "Sources", packs = "Module packs", integrations = "Integrations", audioFX = "Audio FX", minigames = "Minigames", special = "Special"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .looks: "sparkles"
        case .sources: "powerplug.fill"
        case .packs: "archivebox.fill"
        case .integrations: "arrow.triangle.2.circlepath"
        case .audioFX: "waveform"
        case .minigames: "gamecontroller.fill"
        case .special: "snowflake"
        }
    }
    var color: Color { self == .looks ? Color(hex: 0xE9E04A) : self == .special ? Color(hex: 0x8FB8F2) : .white }
    @MainActor var count: Int {
        switch self {
        case .sources: ModuleInfo.allCases.count + CustomModules.shared.modules.count
        case .packs: 1
        case .integrations: 9
        default: 0
        }
    }
}

private let whyNoNativeModules = "Android .mochypck/.apk native binaries cannot run on iPhone, but you can add Mochy HTTP Web Modules and sandboxed JavaScriptCore (.js) modules right here."

// MARK: Module Manager

/// Source: ModulesScreen.kt.
struct ModulesView: View {
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    private let fill = Color(hex: 0x1C1C1E)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back").padding(.bottom, 12)
                // Inter's lines are 53 high here; Mochy sets them 46 apart.
                VStack(alignment: .leading, spacing: -7) { Text("Module"); Text("Manager") }.type(44, .bold, em: -0.03).foregroundStyle(.white)
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
                wide("Module Store") { Image("mochy/mochy_box").resizable().scaledToFit().frame(height: 62).frame(maxHeight: .infinity, alignment: .bottom) } action: { router.open(.setting(.store)) }
                    .accessibilityIdentifier("open-store")
                HStack(spacing: 12) { tile(.looks); tile(.sources) }
                HStack(spacing: 12) { tile(.packs); tile(.integrations) }
                HStack(spacing: 12) { tile(.audioFX); tile(.minigames) }
                tile(.special)
                wide("App Nodes") { Ic("network_node", 32) } action: { router.open(.setting(.appManager)) }
                VStack(spacing: 22) {
                    Button { Haptic.tap(); router.open(.setting(.sources)) } label: {
                        HStack(spacing: 8) { Ic("add", 16); Text("Add modules").type(15, .semibold, em: -0.03) }
                            .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 46).background(Color(hex: 0x2C2C2E), in: Capsule())
                    }
                    .buttonStyle(PressBounce())
                    Button("Make your own module") { router.say(whyNoNativeModules) }.type(13, .medium, em: -0.03).foregroundStyle(.white.opacity(0.5))
                }
                .frame(maxWidth: .infinity).padding(.top, 8)
            }
            .padding(.horizontal, 20).padding(.top, screen.top + 12)
        }
        .clearsBars().ignoresSafeArea(edges: .top).overlay(alignment: .top) { TopFade() }.background(.black)
    }

    private func wide<Art: View>(_ title: String, @ViewBuilder _ art: () -> Art, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 0) {
                art().frame(width: 100)
                Text(title).type(23, .bold, em: -0.02)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).frame(height: 80).background(fill, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(PressBounce(scale: 0.98))
    }

    private func tile(_ kind: ModuleKind) -> some View {
        Button {
            Haptic.tap()
            if kind == .sources { router.open(.setting(.sources)) }
            else if kind == .integrations { router.open(.setting(.integrations)) }
            else { router.open(.looks(kind)) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.system(size: 21, weight: .semibold)).foregroundStyle(kind.color).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.rawValue).type(15, .semibold, em: 0).foregroundStyle(.white).multilineTextAlignment(.leading)
                    Text(kind.count == 1 ? "1 module" : "\(kind.count) modules").type(11, .regular, em: 0).foregroundStyle(Color(hex: 0x8A8A8E))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: kind == .packs || kind == .integrations ? 96 : 78)
            .background(fill, in: RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressBounce(scale: 0.97)).accessibilityIdentifier("modules-" + kind.rawValue)
    }
}

/// One kind of module, empty until somebody finds some.
struct ModuleListPage: View {
    let kind: ModuleKind
    @Environment(Router.self) private var router
    var body: some View {
        SettingsPage(title: kind.rawValue) { _ in
            if kind == .packs {
                Button { Haptic.tap(); router.open(.setting(.sources)) } label: {
                    HStack(spacing: 14) {
                        Image("mochyMark").resizable().scaledToFit().frame(width: 24).frame(width: 56, height: 56).background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mochy Essentials").type(18, .bold, em: -0.03)
                            Text(ModuleInfo.allCases.map(\.rawValue).joined(separator: ", ")).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white).padding(16).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 26))
                }
                .buttonStyle(PressBounce(scale: 0.98))
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Nothing here yet. Find some").type(18, .medium, em: -0.03).foregroundStyle(.white)
                    Button { Haptic.tap(); router.open(.setting(.store)) } label: { Ic("add", 20).foregroundStyle(.white).frame(width: 46, height: 46).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)) }
                        .buttonStyle(PressBounce()).accessibilityLabel("Find modules")
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 24))
            }
        }
    }
}

// MARK: Sources

/// Source: ModuleList.kt.
struct SourcesView: View {
    @Environment(Router.self) private var router
    @State private var kind = "All"
    @State private var sort = "Your order"
    @State private var adding = false
    @State private var selectedCustom: CustomModules.InstalledModule?
    private let prefs = Prefs.shared
    private let custom = CustomModules.shared

    private var shown: [ModuleInfo] {
        let all = ModuleInfo.allCases.filter { kind == "All" || (kind == "Lyrics") == ($0 == .lyricsPack) }
        if sort == "Name" { return all.sorted { $0.rawValue < $1.rawValue } }
        let order = prefs.list(.sourceOrder)
        return all.sorted { (order.firstIndex(of: $0.rawValue) ?? 9) < (order.firstIndex(of: $1.rawValue) ?? 9) }
    }

    private var shownCustom: [CustomModules.InstalledModule] {
        custom.modules.filter {
            kind == "All" || (kind == "Lyrics" ? $0.hasLyrics : $0.playsSongs)
        }
    }

    var body: some View {
        SettingsPage(title: "Sources") { _ in
            VStack(alignment: .leading, spacing: 8) {
                Chips(names: ["All", "Streaming", "Lyrics"], selected: kind) { kind = $0 }
                Chips(names: ["Your order", "Name"], selected: sort) { sort = $0 }
            }
            .padding(.horizontal, -20).padding(.bottom, 16)
            VStack(spacing: 12) {
                ForEach(shown, content: row)
                ForEach(shownCustom, content: customRow)
                Button { Haptic.tap(); adding = true } label: {
                    HStack(spacing: 16) { Ic("add", 16).frame(width: 40, height: 40).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12)); Text("Add a module (Web URL or JS)").type(15, .semibold, em: -0.03); Spacer() }
                        .foregroundStyle(.white).padding(.horizontal, 16).frame(height: 64).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 24))
                }
                .buttonStyle(PressBounce(scale: 0.98)).accessibilityIdentifier("add-custom-module")
            }
            .animation(Motion.fade, value: shown)
        }
        .sheet(isPresented: $adding) { AddCustomModuleSheet() }
        .sheet(item: $selectedCustom) { CustomModuleDetailSheet(moduleID: $0.id) }
    }

    private func customRow(_ mod: CustomModules.InstalledModule) -> some View {
        Button { Haptic.tap(); selectedCustom = mod } label: {
            HStack(spacing: 16) {
                Image(systemName: mod.kind == .web ? "globe" : "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Color(hex: mod.kind == .web ? 0x2F6BE4 : 0xD9822B), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 6) {
                    Text(mod.name).type(21, .bold, em: -0.03).foregroundStyle(.white).lineLimit(1)
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: mod.enabled ? 0x34C759 : 0x6E6E72)).frame(width: 7, height: 7)
                        Text("\(mod.enabled ? "On" : "Off") · v\(mod.version)").type(12, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.75))
                    }
                    Text(mod.kind.rawValue).type(9.5, .semibold, em: -0.01).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 7).padding(.vertical, 3).background(.white.opacity(0.1), in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 18).frame(height: 104).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 26))
        }
        .buttonStyle(PressBounce(scale: 0.98))
    }

    private func row(_ module: ModuleInfo) -> some View {
        Button { Haptic.tap(); router.open(.module(module)) } label: {
            HStack(spacing: 16) {
                module.icon(56)
                VStack(alignment: .leading, spacing: 6) {
                    Text(module.rawValue).type(21, .bold, em: -0.03).foregroundStyle(.white)
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: module.on ? 0x34C759 : 0x6E6E72)).frame(width: 7, height: 7)
                        Text("\(module.on ? "On" : "Off") · \(module.needs)").type(12, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.75))
                    }
                    Text("Built in").type(9.5, .semibold, em: -0.01).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 7).padding(.vertical, 3).background(.white.opacity(0.1), in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 18).frame(height: 104).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 26))
        }
        .buttonStyle(PressBounce(scale: 0.98)).id(module.rawValue).accessibilityIdentifier("module-" + module.rawValue)
    }
}

// MARK: One module

/// Source: ModuleScreen.kt.
struct ModulePage: View {
    let module: ModuleInfo
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    private let prefs = Prefs.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                module.color.opacity(module == .files ? 0.2 : 0.55)
                    .overlay { module.icon(170).blur(radius: 48).opacity(0.55) }
                    .mask(LinearGradient(colors: [.black, .clear], startPoint: .center, endPoint: .bottom))
                    .frame(height: 260 + screen.top - 40).padding(.horizontal, -20).padding(.bottom, -78)
                module.icon(92).padding(.bottom, 18)
                HStack(alignment: .center) {
                    Text(module.rawValue).type(32, .bold, em: -0.03).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Circle().fill(Color(hex: module.on ? 0x34C759 : 0x6E6E72)).frame(width: 18, height: 18).accessibilityLabel(module.on ? "On" : "Off")
                }
                Text("Built in").type(11, .semibold, em: -0.01).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 8).padding(.vertical, 3).background(.white.opacity(0.1), in: Capsule()).padding(.vertical, 8)
                Text(module.about).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                chip(module == .lyricsPack ? "lyrics" : "music_note", module == .lyricsPack ? "Lyrics" : "Streaming").padding(.top, 14)
                Rectangle().fill(.white.opacity(0.3)).frame(height: 1).padding(.vertical, 20)
                enable
                info.padding(.top, 14)
                if module == .youTube { options }
                if module == .jioSaavn { JioSaavnOptionsView() }
                if module == .monochrome { MonochromeOptionsView() }
                if module == .navidrome { NavidromeOptionsView() }
                Text("More").type(20, .bold).foregroundStyle(.white).padding(.top, 34).padding(.bottom, 18)
                ModuleTest(module: module)
            }
            .padding(.horizontal, 20)
        }
        .clearsBars().scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .topLeading) { RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back").padding(.leading, 20).padding(.top, screen.top + 12) }
        .ignoresSafeArea(edges: .top)
        .background(.black)
    }

    private func chip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) { Ic(icon, 12); Text(text).type(12, .medium, em: -0.02) }
            .foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 11).frame(height: 30).background(.white.opacity(0.08), in: Capsule())
    }

    private var enable: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Ic("check", 14).foregroundStyle(.black).frame(width: 24, height: 24).background(.white.opacity(0.9), in: Circle())
                Text("Enable").type(15, .semibold, em: -0.03).foregroundStyle(.white)
                Spacer()
                if let pref = module.pref {
                    Button { Haptic.tick(); prefs.set(pref, !pref.on) } label: { MochySwitch(on: module.on) }.buttonStyle(.plain)
                        .accessibilityLabel("Enable").accessibilityValue(module.on ? "On" : "Off").accessibilityAddTraits(.isToggle).accessibilityIdentifier("module-enable")
                } else { MochySwitch(on: true).opacity(0.38) }
            }
            Text(module.note).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.62))
        }
        .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Module info").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6))
            fact("Source", module.site)
            fact("Version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            fact("Author", module.author)
            fact("Status", module.on ? "On" : "Off")
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))
    }

    private func fact(_ name: String, _ value: String) -> some View {
        (Text(name + " ").bold() + Text(value).foregroundStyle(.white.opacity(0.7))).type(14, .medium, em: -0.02).foregroundStyle(.white)
    }

    @ViewBuilder private var options: some View {
        Text("Options").type(20, .bold).foregroundStyle(.white).padding(.top, 30).padding(.bottom, 12)
        Button { Haptic.tick(); prefs.set(.innerTube, !prefs.on(.innerTube)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("InnerTubeX").type(15).foregroundStyle(.white)
                    Text("Plays the sound alone and needs no key. Switched off, songs come from YouTube's official search and play in its own player.").type(12, .medium).foregroundStyle(.white.opacity(0.62)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                MochySwitch(on: prefs.on(.innerTube))
            }
            .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore)
        .accessibilityLabel("InnerTubeX").accessibilityValue(prefs.on(.innerTube) ? "On" : "Off").accessibilityAddTraits([.isButton, .isToggle]).accessibilityIdentifier("module-innertube")
        if !prefs.on(.innerTube) {
            WideButton(title: "YouTube API key", dark: true) { router.sheet = .youTubeKey }.accessibilityIdentifier("open-youtube-key").padding(.top, 10)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Streaming quality").type(14, .semibold).foregroundStyle(.white)
                    Segments(names: ["Auto", "High", "Medium", "Low"], selected: prefs.text(.ytStreamQuality).isEmpty ? "Auto" : prefs.text(.ytStreamQuality)) {
                        prefs.set(.ytStreamQuality, $0)
                    }
                    .frame(height: 36)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Download quality").type(14, .semibold).foregroundStyle(.white)
                    Segments(names: ["High", "Medium", "Low"], selected: prefs.text(.ytDownloadQuality).isEmpty ? "High" : prefs.text(.ytDownloadQuality)) {
                        prefs.set(.ytDownloadQuality, $0)
                    }
                    .frame(height: 36)
                }
                WideButton(title: YouTubeAccount.shared.signedIn ? "YouTube Music Account (Signed in)" : "Sign in to YouTube Music (fixes bot checks)", dark: true) {
                    router.sheet = .youTubeAccount
                }
            }
            .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22)).padding(.top, 10)
        }
    }
}

/// Runs a module on one song and shows every step it takes. Source: ModuleTest.kt.
private struct ModuleTest: View {
    let module: ModuleInfo
    @Environment(Library.self) private var library
    @State private var query = ""
    @State private var found: [Track] = []
    @State private var steps: [Step] = []
    @State private var tested: Track?
    @State private var working = false
    @State private var job: Task<Void, Never>?

    struct Step: Identifiable { let id = UUID(); let text: String; let ok: Bool; let took: TimeInterval }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test the module").type(24, .bold, em: -0.03).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            Text("Pick a song and see every step this module takes with it, on this phone. Tap a song to start.").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6))
            TextField("Search any song", text: $query, prompt: Text("Search any song").foregroundStyle(.white.opacity(0.5)))
                .type(15, .medium, em: -0.02).foregroundStyle(.white).autocorrectionDisabled().submitLabel(.search).onSubmit(search)
                .padding(.horizontal, 18).frame(height: 50).background(Color(hex: 0x1C1C1E), in: Capsule()).accessibilityIdentifier("test-search")
            if working { ProgressView().tint(.white).frame(maxWidth: .infinity) }
            if let tested { result(tested) }
            ForEach(found.isEmpty ? Array(library.tracks.filter(fits).prefix(3)) : found) { track in
                Button { Haptic.tap(); run(track) } label: {
                    HStack(spacing: 12) {
                        CoverImage(track.cover).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                            Text(track.artist).type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPress())
            }
        }
        .onDisappear { job?.cancel() }
    }

    private func result(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(track.title).type(15, .bold, em: -0.03).foregroundStyle(.white)
            ForEach(steps) { step in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: step.ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(Color(hex: step.ok ? 0x34C759 : 0xFF6961))
                    Text(step.text).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.85))
                    Spacer(minLength: 0)
                    Text("\(Int(step.took * 1000)) ms").type(11, .medium, em: 0).foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .padding(16).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 20))
    }

    private func fits(_ track: Track) -> Bool {
        switch module {
        case .files: track.source == .file
        case .youTube: track.source == (Pref.innerTube.on ? .tube : .youtube)
        case .jioSaavn: track.source == .jioSaavn
        case .monochrome: track.source == .monochrome
        case .audius: track.source == .audius
        case .navidrome: track.source == .navidrome
        case .lyricsPack: track.source != .demo
        }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        tested = nil
        go {
            switch module {
            case .files: found = Array(library.search(text).filter(fits).prefix(5))
            case .youTube: found = Array(try await (Pref.innerTube.on ? YouTubeMusic.songs(text) : YouTubeSearch.songs(text)).prefix(5))
            case .jioSaavn: found = Array(try await JioSaavn.songs(text, limit: 5).prefix(5))
            case .monochrome: found = Array(try await Monochrome.songs(text).prefix(5))
            case .navidrome: found = Array(try await Navidrome.songs(text, limit: 5).prefix(5))
            case .audius, .lyricsPack: found = Array(try await Audius.songs(text).prefix(5))
            }
            if found.isEmpty { steps = [Step(text: "Nothing found for “\(text)”", ok: false, took: 0)]; tested = Track(id: "", title: text, artist: "", source: .demo) }
        }
    }

    private func run(_ track: Track) {
        steps = []
        tested = track
        go {
            switch module {
            case .files:
                let file = ImportedMusic.folder.appending(path: track.location)
                try await step("Found the file, \(track.format)") { if !FileManager.default.fileExists(atPath: file.path) { throw CocoaError(.fileNoSuchFile) } }
            case .jioSaavn:
                var opened: JioSaavn.StreamResult?
                try await step("JioSaavn decrypted \(Pref.jioSaavnQuality.text.isEmpty ? "AAC 320" : Pref.jioSaavnQuality.text) link") { opened = try await JioSaavn.stream(for: track) }
                guard let opened else { return }
                try await step("The \(opened.formatLabel) stream answers") { try await answers(opened.url, headers: opened.headers) }
            case .navidrome:
                var url: URL?
                try await step("Navidrome server responded") { _ = try await Navidrome.ping(); url = try Navidrome.streamURL(for: track.location) }
                guard let url else { return }
                try await step("The stream answers") { try await answers(url) }
            case .monochrome:
                var opened: Monochrome.StreamResult?
                try await step("Monochrome opened lossless stream") { opened = try await Monochrome.stream(for: track) }
                if let info = opened?.flac {
                    steps.append(Step(text: "Verified \(info.label) via \(opened?.server.name ?? "Monochrome")", ok: true, took: 0))
                }
            case .audius:
                guard let url = Audius.stream(track.location) else { return }
                try await step("Asked audius.co for the song") { _ = try await Audius.songs(track.title) }
                try await step("The stream answers") { try await answers(url) }
            case .youTube where track.source == .tube:
                var sound: YouTubeMusic.Sound?
                try await step("YouTube gave out the song") { sound = try await YouTubeMusic.sound(track.location) }
                guard let sound else { return }
                try await step("The stream answers") { try await answers(sound.url, headers: sound.headers) }
            case .youTube: try await step("Asked YouTube's API for the video") { _ = try await YouTubeSearch.songs(track.title) }
            case .lyricsPack:
                for source in LyricsSource.inUse {
                    let start = Date()
                    var text: String?, answer = "doesn't have this song"
                    do { text = try await source.ask(track) } catch { answer = error.localizedDescription }
                    try Task.checkCancellation()
                    if let text {
                        let lines = LRC.parse(text)
                        answer = lines.isEmpty ? "lyrics without times" : "\(lines.count) lines, timed by \(lines.contains { !$0.words.isEmpty } ? "word" : "line")"
                    }
                    steps.append(Step(text: "\(source.rawValue): \(answer)", ok: text != nil, took: -start.timeIntervalSinceNow))
                }
            }
        }
    }

    private func answers(_ url: URL, headers: [String: String] = [:]) async throws {
        var request = URLRequest(url: url, timeoutInterval: 15)
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200...299).contains(status) { throw Audius.Failure(code: status) }
    }

    private func step(_ text: String, _ work: () async throws -> Void) async throws {
        let start = Date()
        try await work()
        steps.append(Step(text: text, ok: true, took: -start.timeIntervalSinceNow))
    }

    private func go(_ work: @escaping @MainActor () async throws -> Void) {
        job?.cancel()
        working = true
        job = Task {
            do { try await work() } catch {
                if Task.isCancelled { return }
                if tested == nil { tested = Track(id: "", title: query, artist: "", source: .demo); steps = [] }
                steps.append(Step(text: error.localizedDescription, ok: false, took: 0))
            }
            working = false
        }
    }
}

// MARK: Module Store

/// The store's welcome. The store itself is for members of Mochy's Discord. Source: ModuleStoreGate.kt.
struct StoreSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var read = false
    @State private var next = false
    private let prefs = Prefs.shared

    private static let ground = Color(hex: 0x1E1E1E)
    private static let terms: [(String, String)] = [
        ("What the store would take", "Mochy's store asks Discord for your user ID, your name and your picture, whether you're in Mochy's Bar, and which roles you have there."),
        ("On your iPhone", "This app never signs you in to Discord and sends nothing to it. The store answers only the official Android app, so its modules can't be opened or added here."),
        ("Why modules can't be added", "Modules are small programs. iPhone apps may not load code from outside, so everything this app can use is already built in."),
        ("What works instead", "YouTube Music, JioSaavn, Monochrome FLAC, Navidrome, Audius, nine lyrics services, custom Web/JS modules, and your own files. You'll find them under Module Manager › Sources."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The picture is wider than the sheet. Laid over an empty box it can't push the text out.
                Color.clear.frame(height: 242).overlay { Image("mochy/module_store_welcome").resizable().scaledToFill() }.clipped()
                    .overlay(LinearGradient(colors: [Self.ground.opacity(0), Self.ground], startPoint: .center, endPoint: .bottom))
                    .padding(.horizontal, -26).padding(.bottom, -64).accessibilityHidden(true)
                Text("Welcome to Module Store!").type(34, .bold, em: -0.035).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Hello \(prefs.text(.profileName).isEmpty ? "there" : prefs.text(.profileName)), welcome! We want to make Mochy better and easier to use, so we made a place to find modules from the community. There's one catch: you'll need to be in our Discord to use it. Before you go on, have a read of the terms below, including what we take from your Discord account.")
                    .type(15, .medium, em: 0).foregroundStyle(.white.opacity(0.55)).lineSpacing(2.8).fixedSize(horizontal: false, vertical: true).padding(.top, 14).padding(.bottom, 20)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Before you use the Module Store on an iPhone, know the following.").type(14, .semibold, em: 0).foregroundStyle(.white.opacity(0.8))
                    ForEach(Self.terms, id: \.0) { term in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(term.0).type(14, .bold, em: 0).foregroundStyle(.white)
                            Text(term.1).type(13, .regular, em: 0).foregroundStyle(.white.opacity(0.55)).lineSpacing(2.3)
                        }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0x292929), in: RoundedRectangle(cornerRadius: 28))
                Color.clear.frame(height: 1)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < ($0.bounds(of: .scrollView)?.height ?? 0) + 24 } action: { if $0 { read = true } }
            }
            .padding(.horizontal, 26).padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            Button { Haptic.tap(); if let url = URL(string: "https://discord.gg/NTmqVphbRY") { next = true; openURL(url) } } label: {
                Text(read ? "Next" : "Read to the end to continue").type(15, .semibold, em: -0.03).foregroundStyle(read ? .black : .white.opacity(0.4)).frame(maxWidth: .infinity, minHeight: 50)
                    .background(read ? .white : Color(hex: 0x2C2C2E), in: Capsule())
            }
            .buttonStyle(PressBounce(scale: 0.97)).disabled(!read).padding(.horizontal, 20).padding(.vertical, 8).background(Self.ground).animation(Motion.fade, value: read)
            .accessibilityHint("Opens Mochy's Discord in the browser").accessibilityIdentifier("store-next")
        }
        .onChange(of: next) { dismiss() }
        .mochySheet(ground: Self.ground, fades: false)
    }
}

// MARK: The YouTube key

struct YouTubeKeySheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var saved = APIKey.youTube.read() != nil
    @State private var problem = false

    var body: some View {
        SheetFrame(title: "YouTube API key") {
            Text(saved ? "A key is saved in this iPhone's Keychain." : "YouTube search needs a free key of your own. It stays in this iPhone's Keychain.").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.7)).padding(.bottom, 14)
            if saved {
                WideButton(title: "Remove the key", dark: true, red: true) { APIKey.youTube.save(""); saved = false }
            } else {
                SecureField("Paste the key", text: $key).type(15, .medium, em: -0.02).foregroundStyle(.white).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 18).frame(height: 50).background(.white.opacity(0.08), in: Capsule()).accessibilityIdentifier("youtube-key").padding(.bottom, 10)
                if problem { Text("The Keychain did not accept the key.").type(12, .medium, em: 0).foregroundStyle(Color(hex: 0xFF6961)).padding(.bottom, 8) }
                WideButton(title: "Save") {
                    guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    if APIKey.youTube.save(key) { dismiss(); router.say("Key saved") } else { problem = true }
                }
                .padding(.bottom, 10)
                if let link = URL(string: "https://developers.google.com/youtube/v3/getting-started") {
                    Link(destination: link) { Text("How to get a key").type(15, .semibold, em: -0.03).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(.white.opacity(0.06), in: Capsule()) }
                }
            }
            Text("YouTube songs play in YouTube's own player, which has to stay on screen. They stop when you close the player, lock the iPhone or switch apps. This app does not download YouTube songs, play them in the background or block their ads. Your imported files and the online songs from Audius do play in the background.")
                .type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).padding(.top, 16)
        }
    }
}
