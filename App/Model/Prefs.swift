import Foundation
import Observation

/// Every setting, by the name it is stored under.
enum Pref: String, CaseIterable {
    // App behaviour
    case larp, larpLevel, preloadArt, haptics, strongHaptics, hideUpdates, offline, dataSaver, dataSaverMobileOnly, albumsFromLikes, autoMetadata, pauseSearchHistory
    case hideAI, aiArtists, blockedArtists, lrclib = "lyricsLookup", shareLinks, linkResolvers
    // Playback
    case queueMoods, mixWithOthers, resumeOnBluetooth, saveQueue, keepShuffle, skipSilence, pauseWhenMuted, preloadNext, preloadWhole, preloadSeconds, dontSkipOnFailure, skipTimeout
    // Now playing
    case formatBadge, sampleRate, softLight, bloom, romanizeMain, notificationLyrics, noAutoplay, keepAwake
    // Security
    case hideFromScreenshots, passcodeLock
    // Sound
    case equalizer, eqBands, eqOutput, reverb, reverbRoom, reverbMix, eightD, eightDSpeed, spatial, spatialMode, spatialWidth, spatialAngle, mono
    case loudness, loudnessMode, normalize, preamp, speed, keepPitch, pitch, volumeCurve, volumeLimit
    case fade, fadeSkips, fadeSeconds, fadeCurve
    // Looks
    case settingsList, playerStyle, corners, animationSpeed, blur, progressiveBlur, elementBlur, swipeToClose, lyricsStyle, romanize, readHangul, blurStrength, blurQuality, animation
    case fontHeading, fontSub, fontGlobal, fontHeadingBold, fontSubBold, fontGlobalBold, fontHeadingLight, fontSubLight, fontGlobalLight, fontHeadingItalic, fontSubItalic, fontGlobalItalic, curves, swipeRight, swipeRightFar, swipeLeft, swipeDown, followFinger, hideTopBar, hideBottomBar, stillHome, homeStyle, playlistStyle, turntableStyle
    // Storage
    case cacheLimit
    // Audio Quality
    case sourceOrder, providerWait
    // Logs
    case logPlayback, logApp
    // The nodes on App Manager
    case nodeAudius, nodeYouTube
    // First start
    case welcomed, profileName, cardNumber, joined, scratched
    // Library: which app each imported playlist came from, and whether the banner was closed
    case importedFrom, hideImportBanner

    /// What a new user starts with. Switches not named here start off.
    static let defaults: [Pref: Any] = [
        .preloadArt: true, .haptics: true, .hideUpdates: false, .dataSaverMobileOnly: true, .autoMetadata: true, .lrclib: true, .larpLevel: 3,
        .queueMoods: true, .saveQueue: true, .keepShuffle: true, .preloadNext: true, .skipTimeout: 15.0, .preloadWhole: "Wi-Fi", .preloadSeconds: 20.0,
        .formatBadge: true, .sampleRate: true, .softLight: true, .bloom: true,
        .eqOutput: 0.0, .reverbRoom: "Hall", .reverbMix: 0.24, .eightDSpeed: 8.0, .spatialMode: "Crossfeed", .spatialWidth: 0.5, .spatialAngle: 30.0,
        .loudnessMode: "Gentle", .preamp: 0.0, .speed: 1.0, .keepPitch: true, .pitch: 0.0, .volumeLimit: 1.0,
        .fadeSkips: true, .fadeSeconds: 5.0, .fadeCurve: "Smooth",
        .corners: 25.0, .animationSpeed: 1.0, .animation: true, .blur: true, .progressiveBlur: true, .blurStrength: 25.0, .blurQuality: "Medium", .elementBlur: true, .swipeToClose: true, .lyricsStyle: "Style 1",
        .romanize: true, .fontHeading: "Global", .fontSub: "Global", .fontGlobal: "Inter", .followFinger: true, .hideTopBar: true, .hideBottomBar: true,
        .swipeRight: "Add to queue", .swipeRightFar: "Play next", .swipeLeft: "Add to playlist", .homeStyle: "Mochyy", .playlistStyle: "Flow",
        .cacheLimit: 512.0, .sourceOrder: ["Your files", "Audius", "YouTube"], .providerWait: 8.0, .logPlayback: true, .logApp: true, .nodeAudius: true, .nodeYouTube: true,
    ]

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { ($0.rawValue, $1) }))
    }

    /// Goes back to what a new user starts with. Launch arguments stay in force, they come first.
    static func forget() { allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.rawValue) } }

    /// How long an online source may take to answer.
    static var wait: TimeInterval { max(providerWait.number, 3) }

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
