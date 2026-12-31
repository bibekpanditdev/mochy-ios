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
    case settings
    case liked, recentlyAdded, recentlyPlayed, songs, albums, artists, playlists
    case onlineArtist(id: String, name: String), onlinePlaylist(Audius.Playlist), ytmCollection(YouTubeMusic.YTMCollection), onlineGenre(String), onlineMood(String)
    /// What came from one app: its playlists or its songs.
    case imported(String, lists: Bool)
    case setting(Place), module(ModuleInfo), looks(ModuleKind)
    /// A licence shipped with the app, by file name.
    case licence(String)
}

/// What a song's menu was opened from.
struct MenuTarget: Identifiable {
    let id = UUID()
    let track: Track
    var playlist: Playlist?
    var fromPlayer = false
    /// Opens on the list of playlists.
    var choosingPlaylist = false
}

/// The list a menu was opened from.
struct ListTarget: Identifiable {
    let id = UUID()
    let title: String
    let cover: Cover
    let tracks: [Track]
    /// The user's own playlist.
    var playlist: UUID?
    /// A playlist on Audius.
    var online: String?
}

@MainActor @Observable
final class Router {
    var tab = AppTab.home { didSet { if tab != oldValue { lastTab = oldValue } } }
    @ObservationIgnored private(set) var lastTab = AppTab.home
    var paths: [AppTab: [Route]] = [:]
    var menu: MenuTarget?
    var listMenu: ListTarget?
    /// What a menu does once it is gone. Two sheets can't change places at the same moment.
    @ObservationIgnored var afterMenu: (() -> Void)?
    var importing = false
    /// The popup behind the picture in the corner.
    var account = false
    var editingHome = false
    /// The setting a page scrolls to and lights up when it opens.
    var highlight: String?
    var sheet: SettingsSheet?
    var styles = false
    /// Mochy's own full-screen lock screen mode.
    var lockScreen = false
    /// The first start's pages lie over everything.
    var welcome = false
    private(set) var message: String?
    /// Goes up when the current tab is tapped at its root.
    private(set) var scrollToTop = 0
    /// Goes up when Search is tapped twice.
    private(set) var focusSearch = 0
    @ObservationIgnored private var messageTask: Task<Void, Never>?

    /// The card under the finger, while its action runs, and the card each open page grew from.
    @ObservationIgnored private var tapped: UUID?
    @ObservationIgnored private(set) var cards: [Route: UUID] = [:]

    /// Runs a card's action. A page it opens grows out of the card.
    func tap(_ card: UUID, _ action: () -> Void) {
        Haptic.tap()
        tapped = card
        action()
        tapped = nil
    }

    func open(_ route: Route) {
        cards[route] = tapped
        if case .setting(let place) = route, place.isSheet { sheet = .place(place) } else { paths[tab, default: []].append(route) }
    }
    func close() { _ = paths[tab]?.popLast() }
    /// A page that needs the whole screen, without the bars at the bottom.
    var bare: Bool { paths[tab]?.last == .setting(.appManager) }

    /// Opens a settings page at one of its settings.
    func show(_ place: Place, row: String?) {
        highlight = row
        open(.setting(place))
    }

    /// Goes to a settings page from anywhere.
    func jump(to place: Place) {
        tab = .settings
        paths[.settings] = place.isSheet ? [.settings] : [.settings, .setting(place)]
        if place.isSheet { sheet = .place(place) }
    }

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
            // Long enough to read it.
            try? await Task.sleep(for: .seconds(max(2.2, Double(text.count) / 18)))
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
    /// How far the lowest buttons of a page stay above the screen's edge.
    var foot: CGFloat { max(bottom - 8, 18) }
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
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { viewControllers.count > 1 && Pref.swipeToClose.on }
}
