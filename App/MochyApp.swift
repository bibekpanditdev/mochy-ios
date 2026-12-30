import SwiftUI

@main
struct MochyApp: App {
    @State private var app = AppModel(arguments: ProcessInfo.processInfo.arguments)
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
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
        player = PlayerModel(library: library)
        search = SearchModel(online: !offline)
        discover = Discover(enabled: !offline)
    }
}
