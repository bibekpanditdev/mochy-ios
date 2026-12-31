import SwiftUI

@main
struct MochyApp: App {
    @State private var app: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        Pref.registerDefaults()
        Pref.migrateIfNeeded()
        Pref.applyCacheLimit()
        _app = State(initialValue: AppModel(arguments: ProcessInfo.processInfo.arguments))
    }

    var body: some Scene {
        WindowGroup {
            Guarded { RootView() }
                .environment(app.library)
                .environment(app.player)
                .environment(app.router)
                .environment(app.search)
                .environment(app.discover)
                .preferredColorScheme(.dark)
                .tint(.white)
                .onChange(of: phase) { _, new in app.player.active = new != .background }
        }
    }
}

@MainActor
final class AppModel {
    let library: Library
    let player: PlayerModel
    let router = Router()
    let search: SearchModel
    let discover: Discover

    /// `-demo` starts with invented songs, `-empty` with none, both without online music. `-fresh` is a new user's start after the welcome pages, `-welcome` shows those too.
    /// All three keep everything in memory.
    init(arguments: [String]) {
        let demo = arguments.contains("-demo")
        let offline = demo || arguments.contains("-empty")
        library = Library(inMemory: offline || arguments.contains("-fresh") || arguments.contains("-welcome"))
        if demo { DemoData.fill(library) }
        // A test's settings must not depend on the test before it.
        if library.inMemory { Pref.forget() }
        player = PlayerModel(library: library)
        // Warm native 3D Sims (HRTF) and Sound Mixer graphs on MainActor so saved DSP applies from the first play.
        _ = StageStore.shared
        _ = MixerStore.shared
        search = SearchModel(online: !offline)
        discover = Discover(enabled: !offline)
        // Someone who already has music here knows the app. Tests ask for the pages by name.
        router.welcome = arguments.contains("-welcome") || (!library.inMemory && !Pref.welcomed.on && library.tracks.isEmpty)
        // `-place equalizer` opens a settings page at once, for the screen tests.
        if let name = UserDefaults.standard.string(forKey: "place"), let place = Place(rawValue: name) { router.jump(to: place) }
        Log.start()
        if Pref.preloadArt.on {
            let covers = (library.recent.prefix(12) + library.mostPlayed.prefix(12)).map(\.cover)
            Task { for cover in covers { _ = await Artwork.colors(cover) } }
        }
        Prefs.shared.changed = { [player, discover] pref in
            player.follow(pref)
            if pref == .offline || pref == .nodeAudius || pref == .nodeYouTube || pref == .nodeJioSaavn || pref == .nodeNavidrome || pref == .innerTube { discover.sourceChanged() }
        }
    }
}
