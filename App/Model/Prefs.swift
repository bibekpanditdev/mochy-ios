import Foundation
import Observation

/// Every setting, by the name it is stored under.
enum Pref: String, CaseIterable {
    // App behaviour
    case larp, larpLevel, preloadArt, haptics, strongHaptics, offline, dataSaver, dataSaverMobileOnly, albumsFromLikes, autoMetadata, pauseSearchHistory
    case hideAI, aiArtists, blockedArtists, lyricsPack = "lyricsLookup", lyricsOff, shareLinks
    // Playback
    case queueMoods, mixWithOthers, resumeOnBluetooth, saveQueue, keepShuffle, skipSilence, pauseWhenMuted, preloadNext, preloadWhole, preloadSeconds, dontSkipOnFailure, skipTimeout, autoplayRadio
    // Now playing
    case formatBadge, sampleRate, softLight, bloom, romanizeMain, notificationLyrics, islandLyrics, noAutoplay, keepAwake
    case animatedCanvas, canvasWifiOnly, canvasSharpest, canvasKeep
    case floatingLyrics, lockScreenStyle, lockScreenAlwaysOn
    // Security
    case hideFromScreenshots, passcodeLock
    case allowHttp, allowLocalNetwork, allowScripts
    // Sound
    case equalizer, eqBands, eqOutput, eqAuto, eqPresets, autoEq, autoEqOn
    case reverb, reverbRoom, reverbMix, reverbSize, reverbDamp, reverbWet, reverbDry, reverbWidth, reverbDelay, reverbLowCut
    case eightD, eightDSpeed = "eightDHertz", eightDDepth, eightDRoom
    case spatial, spatialMode, spatialCutoff, spatialFeed, spatialWidth, spatialAngle, surround, mono
    case loudness, loudBoost, loudSquash, normalize, normalizeMode, preamp, speed, keepPitch, pitch, volumeCurve, volumeExponent, volumeLimit
    case stageEnabled, stageSettings, mixerEnabled, mixerState
    case fxPresets, fxPreset
    case transition, crossSeconds, gaplessAlbums, fade, fadeSkips, fadeAhead, fadeSeconds, fadeEffect, signalPath
    case crossmixStyle, crossmixLength, crossmixTempo, crossmixAlwaysMix, crossmixStunts
    // Looks
    case settingsList, playerStyle, corners, animationSpeed, blur, progressiveBlur, elementBlur, swipeToClose, lyricsStyle, romanize, blurStrength, animation
    case fontHeading, fontSub, fontGlobal, fontHeadingBold, fontSubBold, fontGlobalBold, fontHeadingLight, fontSubLight, fontGlobalLight, fontHeadingItalic, fontSubItalic, fontGlobalItalic, curves, swipeRight, swipeRightFar, swipeLeft, swipeDown, followFinger, hideTopBar, hideBottomBar, stillHome, homeStyle, playlistStyle, turntableStyle
    // Storage
    case cacheLimit
    // Audio Quality
    case sourceOrder, downloadOrder, providerWait, monochromeQuality, monochromeAutoSwap, ytStreamQuality, ytDownloadQuality, jioSaavnQuality
    // Logs
    case logPlayback, logApp
    // The nodes on App Manager & Modules
    case nodeAudius, nodeYouTube, nodeMonochrome, nodeJioSaavn, nodeNavidrome, monochromeServers, customModules
    case navidromeUrl, navidromeUser, navidromeAuthMode, navidromeQuality
    // Integrations: Discord & Scrobbling
    case discordEnabled, discordClearOnPause, discordTimestamps, discordButtons, discordKind, discordDetails, discordState, discordRefresh
    case lastFmEnabled, libreFmEnabled, lastFmLoveSync
    /// YouTube songs through InnerTubeX's way instead of the official search and player.
    case innerTube
    // First start
    case welcomed, profileName, cardNumber, joined, scratched
    // Library: which app each imported playlist came from, and whether the banner was closed
    case importedFrom, hideImportBanner

    /// What a new user starts with. Switches not named here start off.
    static let defaults: [Pref: Any] = [
        .preloadArt: true, .haptics: true, .dataSaverMobileOnly: true, .autoMetadata: true, .lyricsPack: true, .larpLevel: 3,
        .queueMoods: true, .saveQueue: true, .keepShuffle: true, .preloadNext: true, .skipTimeout: 15.0, .preloadWhole: "Wi-Fi", .preloadSeconds: 20.0, .autoplayRadio: true,
        .formatBadge: true, .sampleRate: true, .softLight: true, .bloom: true,
        .animatedCanvas: true, .canvasWifiOnly: false, .canvasSharpest: false, .canvasKeep: false,
        .floatingLyrics: false, .lockScreenStyle: "Flagship", .lockScreenAlwaysOn: false,
        .allowHttp: false, .allowLocalNetwork: false, .allowScripts: false,
        .eqOutput: 0.0, .eqAuto: true, .autoEqOn: true,
        .reverbRoom: "Room", .reverbMix: 0.5, .reverbSize: 0.55, .reverbDamp: 0.45, .reverbWet: 0.6, .reverbDry: 1.0, .reverbWidth: 1.0, .reverbDelay: 12.0, .reverbLowCut: 180.0,
        .eightDSpeed: 0.15, .eightDDepth: 0.85, .eightDRoom: 0.4, .spatialMode: "Crossfeed", .spatialCutoff: 700.0, .spatialFeed: 4.5, .spatialWidth: 1.0, .spatialAngle: 30.0,
        .loudBoost: 4.0, .loudSquash: 0.3, .normalize: true, .normalizeMode: "Track", .preamp: 3.0, .speed: 1.0, .keepPitch: true, .pitch: 0.0, .volumeExponent: 2.0, .volumeLimit: 1.0,
        .stageEnabled: false, .mixerEnabled: false,
        .transition: "Auto", .crossSeconds: 5.0, .gaplessAlbums: true, .fade: true, .fadeAhead: 1.0, .fadeSeconds: 2.0, .fadeEffect: "None", .signalPath: true,
        .crossmixStyle: "Auto", .crossmixLength: "Medium", .crossmixTempo: "Full", .crossmixAlwaysMix: true, .crossmixStunts: true,
        .corners: 25.0, .animationSpeed: 1.0, .animation: true, .blur: true, .progressiveBlur: true, .blurStrength: 25.0, .elementBlur: true, .swipeToClose: true, .lyricsStyle: "Style 1",
        .romanize: true, .fontHeading: "Global", .fontSub: "Global", .fontGlobal: "Inter", .followFinger: true, .hideTopBar: true, .hideBottomBar: true,
        .swipeRight: "Add to queue", .swipeRightFar: "Play next", .swipeLeft: "Add to playlist", .homeStyle: "Mochyy", .playlistStyle: "Flow",
        .cacheLimit: 512.0,
        .sourceOrder: ["Your files", "YouTube", "JioSaavn", "Audius", "Monochrome", "Navidrome"],
        .downloadOrder: ["YouTube", "JioSaavn", "Audius", "Monochrome", "Navidrome"],
        .monochromeQuality: "Lossless", .monochromeAutoSwap: false, .ytStreamQuality: "Auto", .ytDownloadQuality: "High",
        .jioSaavnQuality: "AAC 320", .navidromeAuthMode: "Token", .navidromeQuality: "Raw",
        .innerTube: true, .providerWait: 8.0, .logPlayback: true, .logApp: true,
        .nodeAudius: true, .nodeYouTube: true, .nodeMonochrome: true, .nodeJioSaavn: true, .nodeNavidrome: true,
        .discordEnabled: false, .discordClearOnPause: true, .discordTimestamps: true, .discordButtons: true,
        .discordKind: "Listening", .discordDetails: "{title}", .discordState: "by {artist}", .discordRefresh: 15.0,
        .lastFmEnabled: false, .libreFmEnabled: false, .lastFmLoveSync: false,
    ]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { ($0.rawValue, $1) }))
    }

    /// One-time migration for upgrades from earlier builds so no API key or Monochrome check blocks playback.
    static func migrateIfNeeded() {
        let key = "mochyPrefsMigrationVersion"
        let defaults = UserDefaults.standard
        let current = defaults.integer(forKey: key)
        if current < 2 {
            // Never trap users in official YouTube API key mode if they have no key saved.
            if !Pref.innerTube.on && APIKey.youTube.read() == nil {
                defaults.set(true, forKey: Pref.innerTube.rawValue)
            }
            // Ensure YouTube & Audius come before Monochrome unless user explicitly has a custom server/session.
            if let saved = defaults.stringArray(forKey: Pref.sourceOrder.rawValue) {
                if saved == ["Your files", "Monochrome", "YouTube", "Audius"] || !saved.contains("Monochrome") {
                    defaults.set(["Your files", "YouTube", "Audius", "Monochrome"], forKey: Pref.sourceOrder.rawValue)
                }
            }
            if let savedDl = defaults.stringArray(forKey: Pref.downloadOrder.rawValue) {
                if savedDl == ["Monochrome", "YouTube", "Audius"] || !savedDl.contains("Monochrome") {
                    defaults.set(["YouTube", "Audius", "Monochrome"], forKey: Pref.downloadOrder.rawValue)
                }
            }
            // Enable moving covers on upgrades where the earlier default was off.
            if defaults.object(forKey: Pref.animatedCanvas.rawValue) == nil {
                defaults.set(true, forKey: Pref.animatedCanvas.rawValue)
            }
            defaults.set(2, forKey: key)
        }
        if current < 3 {
            if var saved = defaults.stringArray(forKey: Pref.sourceOrder.rawValue) {
                if !saved.contains("JioSaavn") {
                    if let yt = saved.firstIndex(of: "YouTube") { saved.insert("JioSaavn", at: yt + 1) }
                    else { saved.append("JioSaavn") }
                }
                if !saved.contains("Navidrome") { saved.append("Navidrome") }
                defaults.set(saved, forKey: Pref.sourceOrder.rawValue)
            }
            if var savedDl = defaults.stringArray(forKey: Pref.downloadOrder.rawValue) {
                if !savedDl.contains("JioSaavn") {
                    if let yt = savedDl.firstIndex(of: "YouTube") { savedDl.insert("JioSaavn", at: yt + 1) }
                    else { savedDl.append("JioSaavn") }
                }
                if !savedDl.contains("Navidrome") { savedDl.append("Navidrome") }
                defaults.set(savedDl, forKey: Pref.downloadOrder.rawValue)
            }
            defaults.set(3, forKey: key)
        }
    }

    /// Goes back to what a new user starts with. Launch arguments stay in force, they come first.
    static func forget() { allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.rawValue) } }

    /// How long an online source may take to answer.
    static var wait: TimeInterval { max(providerWait.number, 3) }

    /// How many seconds a song plays over the end of the one before it. 0 is off.
    static var crossfade: TimeInterval {
        switch transition.text {
        case "Off", "CrossMix": 0
        case "Manual": min(max(crossSeconds.number, 1), 20)
        default: 5
        }
    }

    /// The effects on the Audio FX page. A preset there keeps all of them.
    static let effects: [Pref] = [
        .reverb, .reverbRoom, .reverbMix, .reverbSize, .reverbDamp, .reverbWet, .reverbDry, .reverbWidth, .reverbDelay, .reverbLowCut, .eightD, .eightDSpeed, .eightDDepth, .eightDRoom,
        .spatial, .spatialMode, .spatialCutoff, .spatialFeed, .spatialWidth, .spatialAngle, .surround, .mono, .loudness, .loudBoost, .loudSquash,
        .speed, .keepPitch, .pitch, .volumeCurve, .volumeExponent, .volumeLimit,
    ]
    /// Everything that changes how a song sounds, besides its speed.
    static let sound = Set(effects + [.normalize, .normalizeMode, .preamp, .equalizer, .eqBands, .eqOutput, .eqAuto, .autoEq, .autoEqOn, .stageEnabled, .stageSettings, .mixerEnabled, .mixerState]).subtracting([.speed])

    var on: Bool { UserDefaults.standard.bool(forKey: rawValue) }
    var number: Double { UserDefaults.standard.double(forKey: rawValue) }
    var text: String { UserDefaults.standard.string(forKey: rawValue) ?? "" }
    var list: [String] { UserDefaults.standard.stringArray(forKey: rawValue) ?? [] }
}

/// The settings as screens see them: reading one here redraws the screen when that one changes.
@MainActor
final class Prefs {
    static let shared = Prefs()
    @Observable fileprivate final class Box { var version = 0 }
    private let boxes = Dictionary(uniqueKeysWithValues: Pref.allCases.map { ($0, Box()) })
    /// Told after every change, for the parts that act on a setting at once.
    var changed: ((Pref) -> Void)?

    private func watch(_ pref: Pref) { _ = boxes[pref]?.version }

    func on(_ pref: Pref) -> Bool { watch(pref); return pref.on }
    func number(_ pref: Pref) -> Double { watch(pref); return pref.number }
    func text(_ pref: Pref) -> String { watch(pref); return pref.text }
    func list(_ pref: Pref) -> [String] { watch(pref); return pref.list }

    func set(_ pref: Pref, _ value: Any?) {
        UserDefaults.standard.set(value, forKey: pref.rawValue)
        boxes[pref]?.version += 1
        changed?(pref)
    }

    func toggle(_ pref: Pref, _ item: String) {
        var items = pref.list
        if let i = items.firstIndex(of: item) { items.remove(at: i) } else { items.append(item) }
        set(pref, items)
    }

    /// Whether the user moved it away from what a new user starts with.
    func differs(_ pref: Pref) -> Bool {
        watch(pref)
        let start = Pref.defaults[pref] as? NSObject ?? false as NSNumber
        return (UserDefaults.standard.object(forKey: pref.rawValue) as? NSObject ?? start) != start
    }

    /// Back to what a new user starts with.
    func reset(_ prefs: Pref...) { prefs.forEach { set($0, nil) } }

    /// After many changed at once, such as an imported backup.
    func reload() { boxes.forEach { $1.version += 1; changed?($0) } }
}
