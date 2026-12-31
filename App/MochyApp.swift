import SwiftUI

@main
struct MochyApp: App {
    @State private var app: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        Pref.registerDefaults()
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

    /// `-demo` starts with invented songs, `-empty` with none, both without online music. `-fresh` is a new user's first start.
    /// All three keep everything in memory.
    init(arguments: [String]) {
        let demo = arguments.contains("-demo")
        let offline = demo || arguments.contains("-empty")
        library = Library(inMemory: offline || arguments.contains("-fresh"))
        if demo { DemoData.fill(library) }
        // A test's settings must not depend on the test before it.
        if library.inMemory { Pref.forget() }
        player = PlayerModel(library: library)
        search = SearchModel(online: !offline)
        discover = Discover(enabled: !offline)
        // Someone who already has music here knows the app. Tests ask for the pages by name.
        router.welcome = arguments.contains("-welcome") || (!library.inMemory && !Pref.welcomed.on && library.tracks.isEmpty)
        Log.start()
        Prefs.shared.changed = { [player, discover] pref in
            player.follow(pref)
            if pref == .offline || pref == .nodeAudius { discover.sourceChanged() }
        }
    }
}
