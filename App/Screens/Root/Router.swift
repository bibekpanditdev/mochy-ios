import Observation
import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case home, search, library, settings
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .home: "Home"
        case .search: "Search"
        case .library: "Library"
        case .settings: "Settings"
        }
    }
    var icon: String {
        switch self {
        case .home: "tabHome"
        case .search: "tabSearch"
        case .library: "tabLibrary"
        case .settings: "tabSettings"
        }
    }
    var litIcon: String { self == .search ? icon : icon + "Fill" }
    var iconSize: CGFloat { self == .home || self == .search ? 22 : 24 }
}

enum Route: Hashable {
    case album(String), artist(String), playlist(UUID), genre(String)
    case liked, recentlyAdded, recentlyPlayed, songs, albums, artists, playlists
    case onlineArtist(id: String, name: String), onlinePlaylist(Audius.Playlist), onlineGenre(String)
    case preferences, about
    /// A licence shipped with the app, by file name.
    case licence(String)
}

/// What a song's menu was opened from.
struct MenuTarget: Identifiable {
    let id = UUID()
    let track: Track
    var playlist: Playlist?
    var fromPlayer = false
}

@MainActor @Observable
final class Router {
    var tab = AppTab.home
    var paths: [AppTab: [Route]] = [:]
    var menu: MenuTarget?
    var importing = false
    /// The popup behind the picture in the corner.
    var account = false
    var editingHome = false
    private(set) var message: String?
    /// Goes up when the current tab is tapped at its root.
    private(set) var scrollToTop = 0
    /// Goes up when Search is tapped twice.
    private(set) var focusSearch = 0
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    func open(_ route: Route) { paths[tab, default: []].append(route) }
    func close() { _ = paths[tab]?.popLast() }

    func path(_ tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    func select(_ new: AppTab, double: Bool) {
        guard new == tab else { tab = new; return }
        if paths[tab]?.isEmpty == false {
            paths[tab] = []
        } else {
            scrollToTop += 1
        }
        if double, tab == .search { focusSearch += 1 }
    }

    /// Shows a short note above the bars.
    func say(_ text: String) {
        messageTask?.cancel()
        withAnimation(Motion.bars) { message = text }
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.bars) { self?.message = nil }
        }
    }
}

/// The whole screen, safe areas included.
struct Screen: Equatable {
    var size = CGSize(width: 393, height: 852)
    var top: CGFloat = 59
    var bottom: CGFloat = 34
}

private struct ScreenKey: EnvironmentKey { static let defaultValue = Screen() }

extension EnvironmentValues {
    var screen: Screen {
        get { self[ScreenKey.self] }
        set { self[ScreenKey.self] = newValue }
    }
}

/// Hiding the navigation bar also turns off the swipe back from the screen's edge. This turns it on again.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}
