import SwiftUI

/// The four pages that are plain lists of settings. Wording and order: AppBehaviourSettingsScreen.kt, PlaybackSettingsScreen.kt,
/// NowPlayingSettingsScreen.kt and SecuritySettingsScreen.kt.
@MainActor
enum SettingsRows {
    static func sections(_ place: Place, _ router: Router) -> [RowSection] {
        let prefs = Prefs.shared
        func seconds(_ value: Double) -> String { "\(Int(value)) s" }
        func names(_ pref: Pref) -> String {
            let names = prefs.list(pref)
            return names.isEmpty ? "None yet" : names.joined(separator: ", ")
        }
        switch place {
        case .appBehaviour:
            return [
                RowSection(title: "General app settings", rows: [
                    .blocked("App language", "translate", "Mochy on iPhone speaks only English for now.", detail: "System default"),
                    .toggle("Preload mochys", "speed", .preloadArt, "Prepare page transitions, blur and player effects while Mochy starts."),
                    .toggle("Haptics", "touch_hold", .haptics, "Tactile feedback when tapping buttons, tabs and controls"),
                    .link("Haptic sensitivity", "sliders", prefs.on(.strongHaptics) ? "Strong" : "Gentle", under: .haptics) { router.sheet = .haptics },
                    .blocked("Disable app update notices", "update", "The iPhone app has no update notices. A new version is a new app file."),
                ]),
                RowSection(title: "Network & data", rows: [
                    .toggle("Offline mode", "download", .offline),
                    .toggle("Data saver", "sync", .dataSaver),
                    .toggle("Only on mobile data", "sync", .dataSaverMobileOnly, under: .dataSaver),
                    .blocked("Proxy", "wifi_proxy", "iPhone sets a proxy for every app at once: Settings › Wi-Fi › your network › Configure Proxy.", detail: "Off"),
                ]),
                RowSection(title: "Library & privacy", rows: [
                    .toggle("Albums from liked songs", "album", .albumsFromLikes),
                    .toggle("Local song automatic metadata", "cached", .autoMetadata),
                    .toggle("Pause search history", "history", .pauseSearchHistory),
                    .blocked("Count plays on YouTube", "trending_up", "Songs played through InnerTubeX leave no plays on YouTube. YouTube's own player always counts them."),
                ]),
                RowSection(title: "Recommendations", rows: [
                    .toggle("Hide AI music", "sparks", .hideAI, "Keeps AI covers and AI-made songs out of Home, radio and autoplay"),
                    .link("Artists you marked as AI", "artist", names(.aiArtists), under: .hideAI) { router.sheet = .artists(.aiArtists) },
                    .link("Blocked artists", "block", names(.blockedArtists)) { router.sheet = .artists(.blockedArtists) },
                ]),
                RowSection(title: "Lyrics", rows: [
                    .link("Lyrics sources", "lyrics", prefs.on(.lyricsPack) ? "\(LyricsSource.allCases.count - prefs.list(.lyricsOff).count) of \(LyricsSource.allCases.count) on" : "Off") { router.sheet = .lyricsSources },
                ]),
                RowSection(title: "Streaming Link Resolver", rows: [
                    .toggle("Share to streaming apps", "link", .shareLinks, "Adds a row to the share sheet. Sends the track's link to the resolvers you pick below."),
                    .blocked("Link resolvers", "link", "This app uses one resolver, song.link.", detail: "1 of 1 on, tried top to bottom"),
                ]),
                RowSection(title: "Logs", rows: [.link("Chy’Logs", "shortcut_chylog") { router.open(.setting(.logs)) }]),
                RowSection(title: "Related", rows: [
                    .link("Playback", "play") { router.open(.setting(.playback)) },
                    .link("Now playing", "lyrics") { router.open(.setting(.nowPlaying)) },
                ]),
            ]
        case .playback:
            return [
                RowSection(title: "While you listen", rows: [
                    .link("Up next from", "queue_music", YouTubeMusic.allowed ? "YouTube Music + Library" : prefs.on(.nodeAudius) ? "Audius" : "Your library") { router.open(.setting(.appManager)) },
                    .toggle("Autoplay Up Next radio", "radio", .autoplayRadio, "Automatically queue similar YouTube Music songs when your queue ends"),
                    .blocked("Keep playing even when closed", "clear_all", "iPhone stops every app you swipe away. Music does keep playing when you leave Mochy or lock the phone."),
                    .toggle("Play alongside other apps", "volume_up", .mixWithOthers),
                    .toggle("Resume on Bluetooth connection", "bluetooth", .resumeOnBluetooth),
                    .toggle("Pause music when media is muted", "volume_off", .pauseWhenMuted),
                    .toggle("Save Player's last state", "cached", .saveQueue),
                    .toggle("Keep shuffle on", "shuffle", .keepShuffle),
                    .toggle("Skip Silence", "skip_next", .skipSilence),
                    .toggle("Queue moods", "discover_tune", .queueMoods, "Show mood and discovery filter chips in Up Next"),
                ]),
                RowSection(title: "Preloading", rows: [
                    .toggle("Preload from modules", "download", .preloadNext),
                    .options("Whole next song", "music_note", .preloadWhole, ["Off", "Wi-Fi", "Always"]),
                    .slider("Seconds ahead", "speed", .preloadSeconds, 5...60, step: 5, label: seconds),
                ]),
                RowSection(title: "When a song won't play", rows: [
                    .toggle("Don't skip on failure", "skip_next", .dontSkipOnFailure),
                    .slider("Skip timeout", "speed", .skipTimeout, 3...30, label: seconds),
                ]),
                RowSection(title: "Related", rows: [
                    .link("Transition", "linear_scale") { router.open(.setting(.transition)) },
                    .link("Audio Pass", "headset_applemusic") { router.open(.setting(.audioPass)) },
                ]),
            ]
        case .nowPlaying:
            let video = "YouTube's videos play only in its own player here, which decides this itself."
            return [
                RowSection(title: "On the player", rows: [
                    .toggle("Audio format badge", "graphic_eq", .formatBadge),
                    .toggle("Show sample rate", "speed", .sampleRate, under: .formatBadge),
                ]),
                RowSection(title: "Lyrics", rows: [
                    .toggle("Romanisation as the main line", "lyrics", .romanizeMain),
                    .toggle("High quality bloom", "sparks", .bloom),
                    .toggle("Tinted lyrics", "palette", .softLight),
                    .toggle("Lyrics in the notification", "lyrics", .notificationLyrics, "Shows the line being sung on the lock screen"),
                    .toggle("Floating lyrics (Picture-in-Picture)", "lyrics", .floatingLyrics, "Floats live synced lyrics over other apps inside an iOS Picture-in-Picture window"),
                    .toggle("Lyrics on the island", "lyrics", .islandLyrics),
                    .blocked("Translations from YouTube", "translate", video),
                    .blocked("Sync lyrics to music videos", "lyrics", video),
                ]),
                RowSection(title: "Videos", rows: [
                    .toggle("Disable YouTube video autoplay", "slow_motion_video", .noAutoplay),
                    .blocked("Always enable Youtube background", "slow_motion_video", video),
                    .blocked("Studio version for music videos", "music_note", video),
                    .blocked("Video quality", "slow_motion_video", video, detail: "Auto"),
                ]),
                RowSection(title: "Canvas", rows: [
                    .toggle("Enable animated canvas", "sparks", .animatedCanvas, "Looping moving album artwork from Apple Music catalog"),
                    .toggle("Canvas on Wi-Fi only", "wifi_proxy", .canvasWifiOnly, under: .animatedCanvas),
                    .toggle("Sharpest animated covers", "sparks", .canvasSharpest, under: .animatedCanvas),
                    .toggle("Keep animated covers", "cached", .canvasKeep, under: .animatedCanvas),
                ]),
                RowSection(title: "Lock screen", rows: [
                    .options("Mochy lock screen style", "lock", .lockScreenStyle, ["Flagship", "Turntable"]),
                    .toggle("Keep screen awake in lock screen mode", "lock_open", .lockScreenAlwaysOn),
                ]),
                RowSection(title: "Related", rows: [
                    .link("Lyrics animation", "lyrics") { router.show(.customise, row: "Lyrics animation") },
                    .link("Hide Top Bar", "tune") { router.show(.customise, row: "Hide Top Bar") },
                    .link("Hide Bottom Bar", "tune") { router.show(.customise, row: "Hide Bottom Bar") },
                ]),
            ]
        case .security:
            return [
                RowSection(title: "Lock", rows: [
                    .toggle("Passcode lock", "lock", .passcodeLock, "Asks for Face ID or your iPhone passcode every time Mochy starts"),
                ]),
                RowSection(title: "Privacy", rows: [
                    .toggle("Hide from screenshots", "screenshot", .hideFromScreenshots, "Hides Mochy in the app switcher and in screen recordings"),
                    .blocked("Block audio recording", "mic", "iPhone decides what a screen recording hears. An app can't take its sound out."),
                ]),
                RowSection(title: "Network", rows: [
                    .toggle("Allow HTTP", "web_link", .allowHttp, "Permits unencrypted http:// servers for custom modules and Monochrome"),
                    .toggle("Local network & Tailscale", "network_node", .allowLocalNetwork, "Allows custom modules hosted on localhost, LAN IPs, or Tailscale"),
                ]),
                RowSection(title: "Modules", rows: [
                    .toggle("Allow untrusted script modules", "puzzle", .allowScripts, "Enables sandboxed JavaScriptCore (.js) modules after passing Mochy's security scanner"),
                ]),
            ]
        default: return []
        }
    }
}

struct RowsPlace: View {
    let place: Place
    @Environment(Router.self) private var router

    var body: some View {
        SettingsPage(title: place.title, searchable: true) { query in
            let shown = SettingsRows.sections(place, router).filter { $0.rows.contains { $0.matches(query) } }
            let larp = place == .appBehaviour && (query.isEmpty || "Larp mode".localizedStandardContains(query))
            if larp { LarpCard().id("Larp mode") }
            if shown.isEmpty, !larp { NothingMatches(query: query) }
            ForEach(shown) { RowGroup(section: $0, query: query) }
        }
    }
}

// MARK: Larp mode

/// Four levels of pretending. They change what the player says about the sound, never the sound.
struct LarpLevel: Identifiable {
    let id: Int
    let title: String
    let bits: Int
    let rate: Int
    let dac: String
    let lead: String
    let facts: [(String, String)]

    static let all: [LarpLevel] = [
        .init(id: 0, title: "Skibidi larper", bits: 24, rate: 96, dac: "FiiO KA17", lead: "USB DAC, bit-perfect", facts: [
            ("Channel type", "Stereo"), ("Source", "Hi-res studio master"), ("Decoder name", "libFLAC"), ("Runs on", "Your phone's own CPU"), ("Effects", "None"),
            ("Hi-res path", "24-bit, untouched"), ("Route", "Phone to the USB DAC, bit-perfect"), ("Power", "650 mW"), ("Jitter", "Under 100 ps"), ("Buffer", "40 ms")]),
        .init(id: 1, title: "67 larper", bits: 24, rate: 192, dac: "Chord Mojo 2", lead: "Portable DAC, straight from Mochy", facts: [
            ("Channel type", "Stereo, phase-matched"), ("Source", "The label's own hi-res master"), ("Decoder name", "libFLAC, tuned by hand"), ("Runs on", "A spare audio core"), ("Effects", "None, not even a fade"),
            ("Hi-res path", "32-bit float, straight through"), ("Route", "Mochy to the DAC over asynchronous USB"), ("Power", "600 mW"), ("Jitter", "12 ps"), ("Buffer", "10 ms")]),
        .init(id: 2, title: "Brainrot larper", bits: 32, rate: 384, dac: "Chord Hugo TT2", lead: "Desktop DAC, fed by hand", facts: [
            ("Channel type", "Stereo, tuned by ear"), ("Source", "The mixing desk, live"), ("Decoder name", "None, Mochy reads FLAC fluently"), ("Runs on", "Brainrot"), ("Effects", "None, the artist signed off every bit"),
            ("Hi-res path", "64-bit float, gold-plated"), ("Route", "Mochy to the DAC over a silver cable"), ("Power", "18 W"), ("Jitter", "1 ps"), ("Buffer", "1 ms")]),
        .init(id: 3, title: "Maxxing larper", bits: 32, rate: 768, dac: "Wadax Atlantis Reference", lead: "Straight from Mochy, no decoder", facts: [
            ("Channel type", "Stereo, tuned by hand"), ("Source", "The studio's own master tape"), ("Decoder name", "None, Mochy streams it raw"), ("Runs on", "Pure dopamine"), ("Effects", "None, every bit lands the way the artist dreamt it"),
            ("Hi-res path", "64-bit float, straight through"), ("Route", "Mochy to the DAC, no decoder in between"), ("Power", "1,000,000 W"), ("Jitter", "0 ps"), ("Buffer", "0 ms, it plays before you press play")]),
    ]
    static var current: LarpLevel { all[min(max(Int(Pref.larpLevel.number), 0), 3)] }
    var summary: String { "Level \(id + 1) · \(dac) · FLAC · \(bits)-bit · \(rate) kHz" }
}

private struct LarpCard: View {
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared
    var body: some View {
        let on = prefs.on(.larp)
        Button { Haptic.tap(); router.sheet = .larp } label: {
            HStack(spacing: 16) {
                Circle().fill(LinearGradient(colors: [.white, Color(hex: 0xB9B9BD)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Larp mode").type(14.5, .semibold, em: -0.035)
                    if on { Text(LarpLevel.current.title).type(12, .medium, em: -0.03).foregroundStyle(.white.opacity(0.85)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { Haptic.tick(); if on { prefs.set(.larp, false) } else { router.sheet = .larp } } label: { MochySwitch(on: on) }
                    .accessibilityLabel("Larp mode").accessibilityValue(on ? "On" : "Off").accessibilityIdentifier("switch-larp")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20).frame(height: 64)
            .background(LinearGradient(colors: [Color(hex: 0x3A3A3C), Color(hex: 0x6E6E72)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressBounce(scale: 0.98))
        .padding(.bottom, 26)
    }
}

// MARK: Sheets

enum SettingsSheet: Identifiable {
    case larp, haptics, lyricsSources, place(Place), artists(Pref), youTubeKey, youTubeAccount, spotify, appleMusic, navidrome, listenBrainz, discord, scrobble(ScrobbleService), font, sleep, signal, swipe(Pref)
    var id: String {
        switch self {
        case .artists(let pref): "artists" + pref.rawValue
        case .swipe(let pref): "swipe" + pref.rawValue
        case .place(let place): "place" + place.rawValue
        case .scrobble(let service): "scrobble" + service.rawValue
        default: String(describing: self)
        }
    }
}

struct SettingsSheetView: View {
    let sheet: SettingsSheet
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    private let prefs = Prefs.shared

    var body: some View {
        switch sheet {
        case .larp: larp
        case .haptics:
            SheetFrame(title: "Haptic sensitivity") {
                ChoiceRow(title: "Gentle", detail: "Subtle, crisp taps for everyday interactions", chosen: !prefs.on(.strongHaptics)) { prefs.set(.strongHaptics, false); Haptic.tap() }
                ChoiceRow(title: "Strong", detail: "Punchier, deeper clicks you can clearly feel", chosen: prefs.on(.strongHaptics)) { prefs.set(.strongHaptics, true); Haptic.tap() }
            }
        case .lyricsSources:
            SheetFrame(title: "Lyrics sources") {
                ForEach(LyricsSource.allCases) { source in
                    ChoiceRow(title: source.rawValue, detail: source.detail, chosen: prefs.on(.lyricsPack) && !prefs.list(.lyricsOff).contains(source.rawValue)) {
                        // The first tap on a pack that is off brings back only that service.
                        if prefs.on(.lyricsPack) { prefs.toggle(.lyricsOff, source.rawValue) } else {
                            prefs.set(.lyricsOff, LyricsSource.allCases.filter { $0 != source }.map(\.rawValue))
                            prefs.set(.lyricsPack, true)
                        }
                    }
                }
                Text("They are asked from top to bottom, until one has lyrics with times. Each gets the song's title, artist, album and length. With all of them off no song title leaves your iPhone. Lyrics you already have stay.")
                    .type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).padding(.top, 4)
            }
        case .artists(let pref): ArtistsSheet(pref: pref)
        case .place(let place): PlaceSheet(place: place)
        case .youTubeKey: YouTubeKeySheet()
        case .youTubeAccount: YouTubeAccountSheet()
        case .spotify: SpotifyIntegrationSheet()
        case .appleMusic: AppleMusicIntegrationSheet()
        case .navidrome: NavidromeSheet()
        case .listenBrainz: ListenBrainzSheet()
        case .discord: DiscordSettingsSheet()
        case .scrobble(let service): ScrobbleSheet(service: service)
        case .font: FontSheet()
        case .sleep: SleepSheet()
        case .signal: StreamInfoSheet()
        case .swipe(let pref):
            SheetFrame(title: pref == .swipeLeft ? "Swipe left" : pref == .swipeRight ? "Swipe right" : "Swipe right further") {
                ForEach(SwipeAction.allCases) { action in
                    ChoiceRow(title: action.rawValue, chosen: prefs.text(pref) == action.rawValue) { prefs.set(pref, action.rawValue); dismiss() }
                }
            }
        }
    }

    private var larp: some View {
        SheetFrame {
            Color.clear.frame(height: 170).overlay { Image("mochy/module_store_welcome").resizable().scaledToFill() }.clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay(alignment: .bottomLeading) {
                    Text("There's no limit to the larp").type(13, .bold).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.black.opacity(0.6), in: Capsule()).padding(12)
                }
                .padding(.bottom, 16)
            Text("This will change some info on the player. Ready to LARP?").type(20, .bold).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Text("Don't forget to turn it off :)").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 6).padding(.bottom, 18)
            Text("Pick your level").type(15, .bold).foregroundStyle(.white).padding(.bottom, 10)
            ForEach(LarpLevel.all) { level in
                ChoiceRow(title: level.title, detail: level.summary, chosen: Int(prefs.number(.larpLevel)) == level.id) { prefs.set(.larpLevel, level.id) }
            }
            WideButton(title: "67") { prefs.set(.larp, true); dismiss() }.padding(.top, 6)
        }
    }
}

struct WideButton: View {
    let title: String
    var dark = false
    var red = false
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title).type(15, .semibold, em: -0.03).foregroundStyle(red ? Color(hex: 0xFF5D73) : dark ? .white : .black)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(dark ? Color(hex: 0x1C1C1E) : .white, in: Capsule())
        }
        .buttonStyle(PressBounce(scale: 0.97))
    }
}

/// Artists the user never wants to hear, picked from the ones the library knows.
private struct ArtistsSheet: View {
    let pref: Pref
    @Environment(Library.self) private var library
    @State private var name = ""
    private let prefs = Prefs.shared

    var body: some View {
        let chosen = prefs.list(pref)
        SheetFrame(title: pref == .aiArtists ? "Artists you marked as AI" : "Blocked artists") {
            if chosen.isEmpty {
                Text(pref == .aiArtists ? "None yet" : "No blocked artists").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.bottom, 12)
            }
            ForEach(chosen, id: \.self) { artist in ChoiceRow(title: artist, detail: "Tap to take off the list", chosen: true) { prefs.toggle(pref, artist) } }
            HStack {
                TextField("Artist", text: $name, prompt: Text("Add an artist by name").foregroundStyle(.white.opacity(0.4)))
                    .type(15, .medium, em: -0.02).foregroundStyle(.white).submitLabel(.done).onSubmit(add)
                Button("Add", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 16).frame(height: 50).background(.white.opacity(0.07), in: Capsule()).padding(.vertical, 8)
            ForEach(library.artists.filter { !chosen.contains($0.name) }.prefix(12)) { artist in
                ChoiceRow(title: artist.name, chosen: false) { prefs.toggle(pref, artist.name) }
            }
        }
    }

    private func add() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !Pref.toggleHolds(pref, clean) else { return }
        prefs.toggle(pref, clean)
        name = ""
    }
}

extension Pref {
    static func toggleHolds(_ pref: Pref, _ item: String) -> Bool { pref.list.contains { $0.localizedCaseInsensitiveCompare(item) == .orderedSame } }

    /// Whether songs by this artist stay out of what the app suggests.
    static func hides(_ artist: String) -> Bool {
        toggleHolds(.blockedArtists, artist) || (Pref.hideAI.on && toggleHolds(.aiArtists, artist))
    }
}
