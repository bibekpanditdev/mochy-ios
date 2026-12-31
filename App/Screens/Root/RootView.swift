import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var visited: Set<AppTab> = [.home]
    /// 0 is the mini player, 1 the full player.
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var zoom
    private let prefs = Prefs.shared

    var body: some View {
        @Bindable var router = router
        GeometryReader { geo in
            let screen = Screen(size: CGSize(width: geo.size.width, height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom),
                                top: geo.safeAreaInsets.top, bottom: geo.safeAreaInsets.bottom)
            ZStack(alignment: .top) {
                FloatingLyricsHostView().frame(width: 300, height: 100).allowsHitTesting(false).accessibilityHidden(true)
                Color.black
                tabs(slide: reduceMotion ? 0 : screen.size.width / 8)
                bottomShade(screen).opacity(bare ? 0 : 1)
                TabBar()
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, PlayerMetrics(screen: screen).tabBarGap)
                    .offset(y: bare ? 220 : progress * 140)
                    .accessibilityHidden(progress > 0.5 || bare)
                if player.current != nil {
                    PlayerSheet(progress: $progress)
                        .offset(y: bare ? 220 : 0).accessibilityHidden(bare)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                if router.styles, player.current != nil { StylesPicker() }
                if router.lockScreen { LockScreenPlayer().transition(.move(edge: .bottom).combined(with: .opacity)) }
                if router.welcome { Welcome() }
                message(screen)
                if router.account { AccountPopup().transition(.scale(scale: 0.6, anchor: .topTrailing).combined(with: .opacity)) }
            }
            .frame(width: screen.size.width, height: screen.size.height)
            // The page steps back behind a menu.
            .clipShape(RoundedRectangle(cornerRadius: behind ? 32 : 0, style: .continuous))
            .scaleEffect(behind ? 0.92 : 1, anchor: .top)
            .offset(y: behind ? screen.top * 0.85 : 0)
            .animation(Motion.sheet, value: behind)
            .background(.black)
            .environment(\.screen, screen)
            .environment(\.zoomSpace, zoom)
            .ignoresSafeArea()
            .animation(reduceMotion ? Motion.fade : Motion.bars, value: player.current == nil)
            .animation(reduceMotion ? Motion.fade : Motion.bars, value: bare)
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: router.tab) { _, tab in visited.insert(tab) }
        // The player leaves with its last song, so it can't bring the tab bar back itself.
        .onChange(of: player.current == nil) { _, gone in if gone { progress = 0 } }
        .onChange(of: player.notice) { _, text in if let text { router.say(text); player.notice = nil } }
        .statusBarHidden(player.expanded && prefs.on(.hideTopBar))
        .persistentSystemOverlays(player.expanded && prefs.on(.hideBottomBar) ? .hidden : .automatic)
        .sheet(item: $router.menu, onDismiss: menuGone) { SongMenu(target: $0) }
        .sheet(item: $router.listMenu, onDismiss: menuGone) { ListMenu(target: $0) }
        .onChange(of: prefs.on(.keepAwake) && player.expanded, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .sheet(item: $router.sheet) { SettingsSheetView(sheet: $0) }
        .fileImporter(isPresented: $router.importing, allowedContentTypes: [.audio, .folder], allowsMultipleSelection: true, onCompletion: importFiles)
        .alert("Something went wrong", isPresented: problemShown) {
            if player.problem != nil, player.current != nil {
                Button("Skip song") { player.next() }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.problem ?? library.problem ?? "")
        }
    }

    private var bare: Bool { router.bare && !player.expanded }
    private var behind: Bool { !reduceMotion && (router.menu != nil || router.listMenu != nil) }

    private func menuGone() {
        let next = router.afterMenu
        router.afterMenu = nil
        next?()
    }

    /// Pages slide an eighth of the screen the way the tabs lie, while one fades into the other. Source: ui/utils/PageMotion.kt.
    private func tabs(slide: CGFloat) -> some View {
        ZStack { ForEach(AppTab.allCases) { tab in
            if visited.contains(tab) || tab == router.tab {
                NavigationStack(path: router.path(tab)) {
                    root(tab)
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationDestination(for: Route.self) { route in
                            destination(route).toolbar(.hidden, for: .navigationBar).grown(from: router.cards[route], in: zoom)
                        }
                }
                .opacity(tab == router.tab ? 1 : 0)
                .offset(x: tab == router.tab ? 0 : tab.rawValue < router.tab.rawValue ? -slide : slide)
                // A tab seen for the first time has no place to come from yet.
                .transition(.opacity.combined(with: .offset(x: tab.rawValue < router.lastTab.rawValue ? -slide : slide)))
                .allowsHitTesting(tab == router.tab)
                .accessibilityHidden(tab != router.tab || progress > 0.5)
            }
        } }
        .animation(Motion.pageOpen, value: router.tab)
    }

    @ViewBuilder private func root(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .search: SearchView()
        case .library: LibraryView()
        case .settings: MochyTab()
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        switch route {
        case .album(let id): AlbumPage(id: id)
        case .artist(let name): ArtistPage(name: name)
        case .onlineArtist(let id, let name): ArtistPage(name: name, onlineID: id)
        case .onlinePlaylist(let list): OnlinePage(title: list.title, by: list.by, cover: list.cover, id: list.id) { try await Audius.songs(inPlaylist: list.id) }
        case .ytmCollection(let col): OnlinePage(title: col.title, by: col.subtitle, cover: col.cover) { try await YouTubeMusic.collection(browseId: col.id) }
        case .onlineGenre(let name): OnlinePage(title: name) { YouTubeMusic.allowed ? try await YouTubeMusic.genreSongs(name) : try await Audius.trending(genre: name) }
        case .onlineMood(let name): OnlinePage(title: name) { YouTubeMusic.allowed ? try await YouTubeMusic.moodSongs(name) : try await Audius.songs(mood: Audius.moods.first { $0.name == name }?.word ?? name) }
        case .imported(let service, let lists): ImportedPage(service: service, lists: lists)
        case .playlist(let id): PlaylistPage(id: id)
        case .genre(let name): GenrePage(name: name)
        case .liked: LikedPage()
        case .recentlyAdded: RecentlyAddedPage()
        case .recentlyPlayed: RecentlyPlayedPage()
        case .songs, .albums, .artists, .playlists: LibraryListPage(route: route)
        case .settings: SettingsHome()
        case .setting(let place): PlacePage(place: place).grown(from: place, in: zoom)
        case .module(let module): ModulePage(module: module)
        case .looks(let kind): ModuleListPage(kind: kind)
        case .licence(let file): LicencePage(file: file)
        }
    }

    /// Lets the page fade out under the floating bars.
    private func bottomShade(_ screen: Screen) -> some View {
        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            .frame(height: Theme.barsInset + screen.bottom)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
    }

    @ViewBuilder private func message(_ screen: Screen) -> some View {
        if let text = router.message, router.menu == nil, router.listMenu == nil {
            Note(text: text)
                // Never over the YouTube video.
                .padding(.top, player.expanded && player.isYouTube ? PlayerMetrics(screen: screen).videoFrame.maxY + 8 : screen.top + 6)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var problemShown: Binding<Bool> {
        Binding(get: { player.problem != nil || library.problem != nil },
                set: { if !$0 { player.problem = nil; library.problem = nil } })
    }

    private func importFiles(_ result: Swift.Result<[URL], Error>) {
        switch result {
        case .failure(let error): library.problem = error.localizedDescription
        case .success(let urls):
            guard !urls.isEmpty else { return }
            router.say("Importing…")
            Task {
                let read = await ImportedMusic.read(urls)
                let added = library.add(read.tracks)
                let known = read.tracks.count - added
                if !read.failed.isEmpty {
                    library.problem = "iOS can't play these files, so they were not added: \(read.failed.joined(separator: ", "))"
                }
                if added == 0, read.failed.isEmpty { router.say(known > 0 ? "Already in your library" : "No songs in this folder") }
                else if added > 0 { router.say(added == 1 ? "1 song added" : "\(added) songs added") }
            }
        }
    }
}
