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

    /// `-demo` starts with invented songs, `-empty` with none. Both keep everything in memory.
    init(arguments: [String]) {
        let demo = arguments.contains("-demo")
        library = Library(inMemory: demo || arguments.contains("-empty"))
        if demo { DemoData.fill(library) }
        player = PlayerModel(library: library)
        search = SearchModel()
    }
}
