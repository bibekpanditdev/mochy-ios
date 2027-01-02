import Observation
import SwiftUI

@MainActor @Observable
final class SearchModel {
    enum YouTube { case idle, loading, found([Track]), failed(String) }

    /// What the online catalogues have for the text.
    struct Found {
        /// From Monochrome (lossless FLAC).
        var monochrome: [Track] = []
        /// From YouTube Music.
        var tube: [Track] = []
        /// From JioSaavn (plain AAC up to 320 kbps).
        var jioSaavn: [Track] = []
        /// From the user's Navidrome / OpenSubsonic server.
        var navidrome: [Track] = []
        /// From Audius.
        var songs: [Track] = []
        /// From installed custom HTTP / JS modules.
        var modules: [Track] = []
        var ytArtists: [YouTubeMusic.YTMArtist] = []
        var ytAlbums: [YouTubeMusic.YTMCollection] = []
        var ytPlaylists: [YouTubeMusic.YTMCollection] = []
        var artists: [Audius.Artist] = []
        var playlists: [Audius.Playlist] = []
    }

    var text = "" {
        didSet {
            guard text != oldValue else { return }
            if text != submitted { youTube = .idle; submitted = "" }
            lookUp()
        }
    }
    private(set) var found = Found()
    private(set) var looking = false
    private(set) var problem: String?
    let online: Bool
    private(set) var submitted = ""
    private(set) var youTube = YouTube.idle
    private(set) var history: [String] = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    /// `found` still belongs to the text before this one.
    @ObservationIgnored private var stale = false

    init(online: Bool) { self.online = online }

    /// Asks YouTube Music and Audius a moment after the last letter.
    func lookUp() {
        lookup?.cancel()
        problem = nil
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard online, query.count > 1 else {
            found = Found()
            looking = false
            return
        }
        looking = true
        stale = true
        lookup = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            async let monochrome: Void = ask(\.monochrome) { try await Monochrome.songs(query) }
            async let tube: Void = ask(\.tube) { try await YouTubeMusic.songs(query) }
            async let jioSaavn: Void = ask(\.jioSaavn) { try await JioSaavn.songs(query) }
            async let navidrome: Void = ask(\.navidrome) { try await Navidrome.songs(query) }
            async let ytArtists: Void = ask(\.ytArtists) { try await YouTubeMusic.artists(query) }
            async let ytAlbums: Void = ask(\.ytAlbums) { try await YouTubeMusic.albums(query) }
            async let ytPlaylists: Void = ask(\.ytPlaylists) { try await YouTubeMusic.playlists(query) }
            async let modules: Void = ask(\.modules) { await CustomModules.shared.search(query) }
            async let songs: Void = ask(\.songs) { try await Audius.songs(query) }
            async let artists: Void = ask(\.artists) { try await Audius.artists(query) }
            async let playlists: Void = ask(\.playlists) { try await Audius.playlists(query) }
            _ = await (monochrome, tube, jioSaavn, navidrome, ytArtists, ytAlbums, ytPlaylists, modules, songs, artists, playlists)
            guard !Task.isCancelled else { return }
            if stale { found = Found(); stale = false }
            looking = false
        }
    }

    /// Shows what one source has as soon as it answers. The first answer takes the last search's results away.
    func ask<T>(_ part: WritableKeyPath<Found, [T]>, _ search: @Sendable () async throws -> [T]) async {
        guard let answer = try? await search(), !answer.isEmpty, !Task.isCancelled else { return }
        withAnimation(Motion.fade) {
            if stale { found = Found(); stale = false }
            found[keyPath: part] = answer
        }
    }

    /// Asks YouTube's official search, unless InnerTubeX already did. Only on Search, never while typing, because each search uses up the key's daily quota.
    func submit() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        submitted = text
        if !Prefs.shared.on(.pauseSearchHistory) { history = Array(([query] + history.filter { $0.localizedCaseInsensitiveCompare(query) != .orderedSame }).prefix(10)) }
        saveHistory()
        task?.cancel()
        guard !Pref.innerTube.on else { return }
        youTube = .loading
        task = Task {
            do {
                let tracks = try await YouTubeSearch.songs(query)
                if !Task.isCancelled { youTube = .found(tracks) }
            } catch {
                if !Task.isCancelled { youTube = .failed(error.localizedDescription) }
            }
        }
    }

    func forget(_ query: String) {
        history.removeAll { $0 == query }
        saveHistory()
    }

    private func saveHistory() { UserDefaults.standard.set(history, forKey: "searchHistory") }
}

struct SearchView: View {
    @Environment(SearchModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @FocusState private var focused: Bool
    @State private var filter = Filter.all
    /// What the library has for the text. Kept, so that an online answer doesn't look through every song again.
    @State private var mine = Mine()

    private struct Mine {
        var songs: [Track] = []
        var artists: [Artist] = []
        var albums: [Album] = []
        var playlists: [Playlist] = []
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", songs = "Songs", artists = "Artists", albums = "Albums", playlists = "Playlists", youTube = "YouTube"
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var model = model
        CollapsingPage(title: "Search", compact: focused, tab: .search) {
            SearchField(prompt: "Search for tracks, albums, lyrics…", text: $model.text, focused: $focused, submit: { model.submit() },
                        back: focused || !model.text.isEmpty ? { model.text = ""; focused = false } : nil)
        } content: {
            if !model.text.isEmpty {
                results
            } else if focused {
                history
            } else {
                browse
            }
        }
        .onChange(of: router.focusSearch) { focused = true }
        // Else the keyboard comes back with this page.
        .onChange(of: router.path(.search).wrappedValue.count) { focused = false }
        .onChange(of: model.text, initial: true) { lookThroughLibrary() }
        .onChange(of: library.tracks) { lookThroughLibrary() }
        .onChange(of: library.playlists) { lookThroughLibrary() }
    }

    private func lookThroughLibrary() {
        let text = model.text
        guard !text.isEmpty else { mine = Mine(); return }
        func imported(_ track: Track) -> Bool { track.source == .file || track.source == .demo }
        // "Your files" only includes imported/local library files so playing an online result (which calls library.recordPlay) never yanks it to Top Result and shuffles the list.
        mine = Mine(songs: library.search(text).filter(imported),
                    artists: library.artists.filter { $0.name.localizedStandardContains(text) && $0.tracks.contains(where: imported) },
                    albums: library.albums.filter { "\($0.title) \($0.artist)".localizedStandardContains(text) && $0.tracks.contains(where: imported) },
                    playlists: library.playlists.filter { $0.name.localizedStandardContains(text) })
    }

    // MARK: Before a search

    @ViewBuilder private var browse: some View {
        if model.online {
            header("Moods & moments", rule: false, under: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(Audius.moods, id: \.name) { mood in
                    MoodTile(title: mood.name, tint: Color(hex: mood.tint), covers: [.generated(mood.name), .generated("\(mood.name)|back")]) { router.open(.onlineMood(mood.name)) }
                }
            }
            .padding(.horizontal, Theme.pageInset).padding(.bottom, 34)
            header("Genres", rule: false, under: true)
            GenreTiles(online: true)
        } else if library.genres.isEmpty {
            EmptyState(icon: "square.grid.2x2", title: "Nothing to browse yet", message: "Genres of the songs you import show up here.")
        } else {
            header("Genres", rule: false, under: true)
            GenreTiles()
        }
    }

    @ViewBuilder private var history: some View {
        if !model.history.isEmpty {
            header("Search history", rule: false)
            ForEach(model.history, id: \.self) { query in
                HStack {
                    Button { model.text = query; model.submit(); focused = false } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.secondary)
                            Text(query).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                            Spacer()
                        }
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPress())
                    Button { model.forget(query) } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Remove \(query)")
                }
                .padding(.horizontal, Theme.pageInset)
            }
        }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        let known = Set(mine.songs.map(\.id))
        // The order of the sources on Audio Quality.
        let order = Prefs.shared.list(.sourceOrder), official = !Prefs.shared.on(.innerTube)
        // Until Monochrome has a live session or custom server, keep immediately-playable sources ahead of it in Search.
        let places: [String] = {
            var list = order.contains("Your files") ? order : ["Your files"] + order
            if !Monochrome.isReadyToPlay, let mcIdx = list.firstIndex(of: "Monochrome") {
                list.remove(at: mcIdx)
                list.append("Monochrome")
            }
            return list
        }()
        let orderedSongs = places.flatMap { name -> [Track] in
            switch name {
            case "Your files": return mine.songs
            case "Monochrome": return model.found.monochrome.filter { !known.contains($0.id) }
            case "JioSaavn": return model.found.jioSaavn.filter { !known.contains($0.id) }
            case "Navidrome": return model.found.navidrome.filter { !known.contains($0.id) }
            case "Audius": return model.found.songs.filter { !known.contains($0.id) }
            case "YouTube": return (official ? [] : model.found.tube).filter { !known.contains($0.id) }
            default: return []
            }
        }
        let seenOrdered = Set(orderedSongs.map(\.id))
        let songs = orderedSongs + model.found.modules.filter { !known.contains($0.id) && !seenOrdered.contains($0.id) }
        let ytArtistNames = Set(model.found.ytArtists.map { $0.name.lowercased() })
        let artists = mine.artists.filter { !ytArtistNames.contains($0.name.lowercased()) }
        let albums = mine.albums, playlists = mine.playlists
        // The large card would fill all the room above the keyboard, so the songs start right away while typing.
        let card = filter == .all && !focused

        chips
        if official, order.first == "YouTube", shows(.youTube) {
            header("YouTube", rule: false)
            youTube
        }
        if card, let top = songs.first {
            header("Top Results", rule: false)
            TopResult(track: top) { focused = false; player.playSong(top) }
        }
        if shows(.songs), songs.count > (card ? 1 : 0) {
            header("Songs", rule: card)
            rows(filter == .all ? Array(songs.prefix(6)) : songs, title: "Search")
        }
        if shows(.songs), songs.isEmpty, model.looking {
            VStack(spacing: 6) { ForEach(0..<5, id: \.self) { _ in BoneRow() } }.padding(.horizontal, Theme.pageInset)
        }
        if let problem = model.problem {
            VStack(alignment: .leading, spacing: 14) {
                note("Online music could not be searched. \(problem)")
                LightPill(title: "Try again") { model.lookUp() }.padding(.horizontal, Theme.pageInset)
            }
            .padding(.top, 14)
        }
        if shows(.artists), !artists.isEmpty || !model.found.ytArtists.isEmpty || !model.found.artists.isEmpty {
            header("Artists", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(artists) { artist in
                    CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(artist.name)) }) { CoverImage(artist.cover) }
                }
                ForEach(model.found.ytArtists) { artist in
                    CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.onlineArtist(id: artist.id, name: artist.name)) }) { CoverImage(artist.cover) }
                }
                ForEach(model.found.artists) { artist in
                    CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.onlineArtist(id: artist.id, name: artist.name)) }) { CoverImage(artist.cover) }
                }
            }
        }
        if shows(.albums), !albums.isEmpty || !model.found.ytAlbums.isEmpty {
            header("Albums", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(albums) { album in
                    CoverCard(title: album.title, subtitle: album.artist, action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                }
                ForEach(model.found.ytAlbums) { album in
                    CoverCard(title: album.title, subtitle: album.subtitle, action: { router.open(.ytmCollection(album)) }) { CoverImage(album.cover) }
                }
            }
        }
        if shows(.playlists), !playlists.isEmpty || !model.found.ytPlaylists.isEmpty || !model.found.playlists.isEmpty {
            header("Playlists", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(playlists) { playlist in
                    CoverCard(title: playlist.name, subtitle: "Playlist", action: { router.open(.playlist(playlist.id)) }) { PlaylistCover(playlist: playlist) }
                }
                ForEach(model.found.ytPlaylists) { list in
                    CoverCard(title: list.title, subtitle: list.subtitle, action: { router.open(.ytmCollection(list)) }) { CoverImage(list.cover) }
                }
                ForEach(model.found.playlists) { list in
                    CoverCard(title: list.title, subtitle: list.by, action: { router.open(.onlinePlaylist(list)) }) { CoverImage(list.cover) }
                }
            }
        }
        if official, shows(.youTube), order.first != "YouTube", order.contains("YouTube") {
            header("YouTube", rule: filter == .all && !songs.isEmpty)
            youTube
        } else if !model.looking, model.problem == nil, isEmpty(songs.count, artists.count + model.found.ytArtists.count + model.found.artists.count, albums.count + model.found.ytAlbums.count, playlists.count + model.found.ytPlaylists.count + model.found.playlists.count) {
            NothingToShow(text: "Nothing matches “\(model.text)”.")
        }
    }

    private func shows(_ part: Filter) -> Bool { filter == .all || filter == part }

    private func isEmpty(_ songs: Int, _ artists: Int, _ albums: Int, _ playlists: Int) -> Bool {
        switch filter {
        case .songs: songs == 0
        case .artists: artists == 0
        case .albums: albums == 0
        case .playlists: playlists == 0
        case .all, .youTube: false
        }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases.filter { $0 != .youTube || !Prefs.shared.on(.innerTube) }) { item in
                    Button { Haptic.tick(); withAnimation(Motion.tabs) { filter = item } } label: {
                        Text(item.rawValue).type(15, .medium)
                            .foregroundStyle(item == filter ? .black : .white)
                            .padding(.horizontal, 16)
                            .frame(height: 34)
                            .background(item == filter ? .white : Theme.field, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressBounce(scale: 0.95))
                    .accessibilityAddTraits(item == filter ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, Theme.pageInset, for: .scrollContent)
        .scrollIndicators(.hidden)
        .padding(.top, -16).padding(.bottom, 28)
    }

    private func rows(_ tracks: [Track], title: String) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                if i > 0 { Theme.divider.frame(height: 1) }
                TrackRow(track: track, style: .result) { focused = false; player.playSong(track) }
                    .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    @ViewBuilder private var youTube: some View {
        switch model.youTube {
        case .idle:
            note("Press Search on the keyboard to look on YouTube.")
        case .loading:
            ForEach(0..<5, id: \.self) { _ in BoneRow() }.padding(.horizontal, Theme.pageInset)
        case .found(let tracks) where tracks.isEmpty:
            note("YouTube found nothing.")
        case .found(let tracks):
            rows(tracks, title: "YouTube")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 14) {
                note(message)
                HStack(spacing: 9) {
                    LightPill(title: "Retry") { model.submit() }
                    if APIKey.youTube.read() == nil {
                        LightPill(title: "Use without API key") {
                            Prefs.shared.set(.innerTube, true)
                            model.lookUp()
                        }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary).padding(.horizontal, Theme.pageInset)
    }

    private func header(_ title: String, rule: Bool = true, under: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if rule { Theme.divider.frame(height: 1).padding(.top, 22) }
            Text(title).type(22, .bold).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            if under { Theme.divider.frame(height: 1).padding(.top, -6) }
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.bottom, under ? 20 : 16)
    }
}

struct MoodTile: View {
    let title: String
    let tint: Color
    let covers: [Cover]
    let action: () -> Void
    @Environment(Router.self) private var router
    @State private var id = UUID()

    var body: some View {
        Button { router.tap(id, action) } label: {
            LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.16)], startPoint: .leading, endPoint: .trailing)
                .background(Theme.tile)
                .overlay(alignment: .trailing) {
                    ZStack {
                        if covers.count > 1 { layer(covers[1], 44, -24).offset(x: -20, y: 2) }
                        if let first = covers.first { layer(first, 48, -6).offset(x: 12, y: 13) }
                    }
                    .frame(width: 84)
                }
                .overlay(alignment: .leading) {
                    // A name like Hip-Hop/Rap would run into the covers on one line.
                    Text(title.replacingOccurrences(of: "/", with: "/\n")).type(15, .semibold, em: -0.04).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.35), radius: 6)
                        .padding(.leading, 14).padding(.trailing, 70)
                }
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner(14)))
                .grows(id, corner: Theme.corner(14))
        }
        .buttonStyle(PressBounce(scale: 0.96))
        .accessibilityIdentifier("genre-\(title)")
    }

    private func layer(_ cover: Cover, _ size: CGFloat, _ angle: Double) -> some View {
        CoverImage(cover).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: Theme.corner(9)))
            .rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.3), radius: 5)
    }
}

struct TopResult: View {
    let track: Track
    let play: () -> Void

    var body: some View {
        Button { Haptic.tap(); play() } label: {
            VStack(alignment: .leading, spacing: 0) {
                CoverImage(track.cover).frame(width: 108, height: 108).clipShape(RoundedRectangle(cornerRadius: Theme.corner(8)))
                Spacer(minLength: 0)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).type(18, .bold).foregroundStyle(.white)
                        Text("Song • by \(track.artist)").type(13, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                    Image("playGlyph").resizable().scaledToFit().frame(height: 22).foregroundStyle(.black)
                        .frame(width: 46, height: 46).background(.white, in: Circle())
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 200, maxHeight: 200, alignment: .leading)
            .background { CoverImage(track.cover).blur(radius: 40, opaque: true).overlay(.black.opacity(0.62)) }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.06), lineWidth: 1) }
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("track-\(track.id)")
        .padding(.horizontal, Theme.pageInset)
    }
}

/// A row still loading.
struct BoneRow: View {
    var body: some View {
        HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 14).fill(Theme.bone).frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(Theme.bone).frame(width: 150, height: 11)
                Capsule().fill(Theme.bone).frame(width: 90, height: 9)
            }
            Spacer()
        }
        .padding(.vertical, 5)
        .accessibilityLabel("Loading")
    }
}
