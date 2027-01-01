import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(Discover.self) private var discover
    @Environment(\.screen) private var screen
    @State private var summoned = false
    @State private var scroll = HomeScroll()
    @AppStorage(HomeOrder.key) private var order = HomeOrder()

    var body: some View {
        @Bindable var router = router
        let feed = HomeFeed(library)
        let dial = fullDial(from: feed.dial)
        let pool = library.tracks.filter { $0.source != .youtube } + discover.trending
        let style = Prefs.shared.text(.homeStyle), compact = style != "Mochyy" && !feed.recent.isEmpty
        let cards = compact ? 140 : screen.size.height * 0.6
        let heroes = heroes(feed, dial: !dial.isEmpty, random: pool.count >= 4)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if compact { if style == "Hop in" { hopIn(feed) } else { listenNow(feed) } } else if heroes.isEmpty { nothingYet } else {
                        // Starts over when the online songs arrive, because the pages are counted from the middle.
                        HeroCarousel(items: heroes, dial: dial, pool: pool) { summoned = true }.id(heroes.count)
                    }
                    VStack(alignment: .leading, spacing: 38) { ForEach(order.shown) { row($0, feed) } }
                }
                .id("top")
                .onGeometryChange(for: CGFloat.self) { min(max(-$0.frame(in: .scrollView).minY / cards, 0), 1) } action: { scroll.progress = $0 }
            }
            .clearsBars()
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) { HomeTopBar(scroll: scroll) }
            .background(.black)
            .sheet(isPresented: $summoned) { SpeedDialSheet(items: dial) }
            .sheet(isPresented: $router.editingHome) { EditHomeSheet() }
            .task(id: "\(player.active)|\(library.recent.first?.id ?? "")|\(library.liked.count)") {
                if player.active {
                    let seeds = Array(library.recent.prefix(2)) + Array(library.mostPlayed.prefix(2))
                    let fav = library.mostPlayed.first { !$0.genre.isEmpty }?.genre
                    await discover.load(favourite: fav, library: library, seeds: seeds)
                }
            }
            .onChange(of: router.scrollToTop) {
                if router.tab == .home { withAnimation(Motion.fade) { proxy.scrollTo("top", anchor: .top) } }
            }
        }
    }

    /// Trending songs fill the first page of the speed dial while the user has played little.
    private func fullDial(from own: [DialItem]) -> [DialItem] {
        guard own.count < 9 else { return own }
        let known = Set(own.map(\.id))
        let extra = discover.trending.filter { !known.contains($0.id) }.prefix(9 - own.count)
        return own + extra.map { DialItem($0) }
    }

    /// Speed dial and Random plays follow the first card, as in Mochy.
    private func heroes(_ feed: HomeFeed, dial: Bool, random: Bool) -> [HomeFeed.Hero] {
        // Offline / empty test mode has neither library nor online heroes, so it shows Mochy's empty card.
        var cards = Array((feed.heroes + discover.heroes).prefix(6))
        guard !cards.isEmpty else { return [] }
        if random { cards.insert(HomeFeed.Hero(kind: .random, id: "random", label: "", title: "Random plays", cover: .liked, tracks: [], route: nil), at: 1) }
        if dial { cards.insert(HomeFeed.Hero(kind: .speedDial, id: "dial", label: "", title: "Speed Dial", cover: .liked, tracks: [], route: nil), at: 1) }
        return cards
    }

    private func listenNow(_ feed: HomeFeed) -> some View {
        var seen = Set<String>()
        let songs = Array((feed.recent + feed.mostPlayed + feed.forgotten).filter { seen.insert($0.id).inserted }.prefix(18))
        return CompactTop(title: "Start listening now", covers: songs.prefix(2).map(\.cover)) { TrackGrid(tracks: songs, title: "Start listening now", standaloneRadio: true) }
    }

    /// Four things to go back to, two and two.
    private func hopIn(_ feed: HomeFeed) -> some View {
        var seen = Set<String>()
        let songs: [DialItem] = (feed.recent + feed.mostPlayed).map { DialItem($0) }
        let lists: [DialItem] = library.playlists.compactMap { list in library.tracks(in: list).first.map { DialItem(list, cover: $0.cover) } }
        let all: [DialItem] = Array(songs.prefix(2)) + Array(lists.prefix(2)) + songs
        let items = Array(all.filter { seen.insert($0.id).inserted }.prefix(4))
        return CompactTop(title: "Hop in", covers: items.prefix(2).map(\.cover)) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(items) { item in
                    HopInCard(item: item) {
                        if let list = item.playlist { router.open(.playlist(list.id)) } else if let song = item.song { player.playSong(song) }
                    }
                }
            }
            .padding(.horizontal, Theme.homeInset)
        }
    }

    private var nothingYet: some View {
        let offline = discover.problem != nil
        return VStack(alignment: .leading, spacing: 0) {
            Text(offline ? "Online music could not be loaded" : "Nothing here yet").type(14, .semibold, em: -0.04).foregroundStyle(.white.opacity(0.69))
            Text(discover.problem ?? "Play something and it shows up here").type(24, .bold, em: -0.06).foregroundStyle(.white)
            if offline { LightPill(title: "Try again") { Task { await discover.load(favourite: nil) } }.padding(.top, 11) }
        }
        .padding(.horizontal, Theme.homeInset).padding(.bottom, 64)
        .frame(width: screen.size.width, height: screen.size.height * 0.6, alignment: .bottomLeading)
        .background(LinearGradient(colors: [Color(hex: 0x111111), .black], startPoint: .top, endPoint: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("nothing-yet")
    }

    /// A shelf's shape while its songs are on their way.
    private var boneShelf: some View {
        HStack(spacing: Theme.cardSpacing) {
            ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardCorner).fill(Theme.bone).frame(width: 137, height: 137) }
        }
        .padding(.leading, Theme.homeInset)
        .frame(width: screen.size.width, height: 176, alignment: .topLeading)
        .clipped()
        .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
    }

    /// One row of Home. Nothing when there is nothing to show in it.
    @ViewBuilder private func row(_ part: HomePart, _ feed: HomeFeed) -> some View {
        switch part {
        case .recent:
            if !feed.recent.isEmpty {
                section(part, action: { router.open(.recentlyPlayed) }) { Shelf { ForEach(feed.recent) { track in songCard(track, in: feed.recent, part.title) } } }
            }
        case .pinned:
            if !feed.pinned.isEmpty {
                section(part) { Shelf { ForEach(feed.pinned) { playlistCard($0) } } }
            }
        case .mostPlayed:
            if !feed.mostPlayed.isEmpty {
                section(part) { TrackGrid(tracks: feed.mostPlayed, ranked: true, title: part.title, standaloneRadio: true) }
            }
        case .added:
            if !feed.albums.isEmpty {
                section(part, action: { router.open(.recentlyAdded) }) {
                    Shelf {
                        ForEach(feed.albums) { album in
                            CoverCard(title: album.title, subtitle: album.artist, action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                        }
                    }
                }
            }
        case .artists:
            if feed.artists.count > 1 {
                section(part, action: { router.open(.artists) }) {
                    Shelf {
                        ForEach(feed.artists) { artist in
                            CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(artist.name)) }) { CoverImage(artist.cover) }
                        }
                    }
                }
            }
        case .playlists:
            if !library.playlists.isEmpty {
                section(part, action: { router.open(.playlists) }) { Shelf { ForEach(library.playlists) { playlistCard($0) } } }
            }
        case .forgotten:
            if !feed.forgotten.isEmpty {
                section(part) { TrackGrid(tracks: feed.forgotten, title: part.title, standaloneRadio: true) }
            }
        case .videos:
            if !feed.videos.isEmpty {
                section(part) {
                    Shelf {
                        ForEach(Array(feed.videos.enumerated()), id: \.element.id) { i, track in
                            videoCard(track) { player.play(feed.videos, at: i, title: part.title) }
                        }
                    }
                }
            }
        case .discover:
            if !discover.picks.isEmpty {
                section(part, small: "Based on what you listen to", title: "Quick picks") {
                    TrackGrid(tracks: Array(discover.picks.prefix(16)), title: "Quick picks", standaloneRadio: true)
                }
            }
            ForEach(discover.becauseYouLike) { shelf in
                section(part, small: shelf.eyebrow, title: shelf.title) {
                    Shelf {
                        ForEach(shelf.tracks) { track in
                            songCard(track, in: shelf.tracks, shelf.title)
                        }
                        ForEach(shelf.collections) { col in
                            CoverCard(title: col.title, subtitle: col.subtitle, action: { router.open(.ytmCollection(col)) }) { CoverImage(col.cover) }
                        }
                    }
                }
            }
            ForEach(discover.moreLikeArtists) { shelf in
                section(part, small: shelf.eyebrow, title: shelf.title) {
                    Shelf {
                        ForEach(shelf.tracks) { track in
                            songCard(track, in: shelf.tracks, shelf.title)
                        }
                    }
                }
            }
            if !discover.ytShelves.isEmpty {
                ForEach(discover.ytShelves) { shelf in
                    section(part, small: "YouTube Music", title: shelf.title) {
                        Shelf {
                            ForEach(shelf.collections) { col in
                                CoverCard(title: col.title, subtitle: col.subtitle, action: { router.open(.ytmCollection(col)) }) { CoverImage(col.cover) }
                            }
                            ForEach(shelf.tracks) { track in
                                songCard(track, in: shelf.tracks, shelf.title)
                            }
                        }
                    }
                }
            } else {
                ForEach(Discover.shelves, id: \.1) { small, title, genre in
                    if let songs = discover.rows.first(where: { $0.title == title })?.tracks {
                        section(part, small: small, title: title, action: { router.open(.onlineGenre(genre)) }) { Shelf { ForEach(songs) { track in songCard(track, in: songs, title) } } }
                    } else if discover.loading {
                        section(part, small: small, title: title) { boneShelf }
                    }
                }
            }
        case .trending:
            if !discover.trending.isEmpty {
                section(part) { TrackGrid(tracks: Array(discover.trending.prefix(30)), ranked: true, title: part.title, standaloneRadio: true) }
            }
        case .popular:
            if !discover.ytPlaylists.isEmpty {
                section(part) {
                    Shelf {
                        ForEach(discover.ytPlaylists) { col in
                            CoverCard(title: col.title, subtitle: col.subtitle, action: { router.open(.ytmCollection(col)) }) { CoverImage(col.cover) }
                                .accessibilityIdentifier("online-list")
                        }
                    }
                }
            } else if !discover.playlists.isEmpty {
                section(part) {
                    Shelf {
                        ForEach(discover.playlists) { list in
                            CoverCard(title: list.title, subtitle: list.by, action: { router.open(.onlinePlaylist(list)) }) { CoverImage(list.cover) }
                                .accessibilityIdentifier("online-list")
                        }
                    }
                }
            }
        case .genre:
            if let genre = discover.genre {
                section(part, title: "More \(genre.name)", action: { router.open(.onlineGenre(genre.name)) }) {
                    Shelf { ForEach(genre.tracks) { track in songCard(track, in: genre.tracks, "More \(genre.name)") } }
                }
            }
        case .month:
            if !discover.month.isEmpty {
                section(part) { Shelf { ForEach(discover.month) { track in songCard(track, in: discover.month, part.title) } } }
            }
        }
    }

    private func section(_ part: HomePart, small: String? = nil, title: String? = nil, action: (() -> Void)? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title ?? part.title, small: small, action: action)
            content()
        }
        // The rows come in one after the other, the first six of them.
        .reveal(order.shown.firstIndex(of: part) ?? 0)
    }

    private func songCard(_ track: Track, in list: [Track], _ title: String) -> some View {
        CoverCard(title: track.title, subtitle: track.artist, action: {
            player.playSong(track)
        }) { CoverImage(track.cover) }
    }

    private func playlistCard(_ playlist: Playlist) -> some View {
        CoverCard(title: playlist.name, subtitle: playlist.trackIDs.count == 1 ? "1 song" : "\(playlist.trackIDs.count) songs",
                  action: { router.open(.playlist(playlist.id)) }) { PlaylistCover(playlist: playlist) }
    }

    private func videoCard(_ track: Track, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CoverImage(track.cover)
                    .frame(width: 236, height: 236 * 247 / 314)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cardCorner))
                VStack(alignment: .leading, spacing: 0) {
                    Text(track.title).type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                    Text(track.artist).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            }
            .frame(width: 236)
        }
        .buttonStyle(RowPress(corner: 31, spill: 7))
    }
}

/// The top of the two smaller home styles: a short list under the glow of its first covers. Source: HomeCompactTop in ui/screens/HomeScreen.kt.
private struct CompactTop<Content: View>: View {
    let title: String
    let covers: [Cover]
    @ViewBuilder let content: Content
    @Environment(\.screen) private var screen
    @State private var glow: [Color] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            content
        }
        .padding(.top, screen.top + 78).padding(.bottom, 34)
        .frame(width: screen.size.width, alignment: .leading)
        .background(alignment: .top) {
            ZStack {
                ForEach(Array(glow.enumerated()), id: \.offset) { i, color in
                    RadialGradient(colors: [color.opacity(0.6), .clear], center: UnitPoint(x: i == 0 ? 0.08 : 0.92, y: 0), startRadius: 0, endRadius: screen.size.width * 0.75)
                }
            }
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .frame(height: screen.top + 150)
            .accessibilityHidden(true)
        }
        .task(id: covers) {
            var new: [Color] = []
            for cover in covers { new.append(await Artwork.colors(cover).page) }
            withAnimation(.easeInOut(duration: 0.7)) { glow = new }
        }
    }
}

private struct HopInCard: View {
    let item: DialItem
    let action: () -> Void
    @Environment(Router.self) private var router
    @State private var id = UUID()

    var body: some View {
        let corner = min(Theme.cardCorner * 0.65, 18), shape = RoundedRectangle(cornerRadius: corner)
        Button { router.tap(id, action) } label: {
            HStack(spacing: 0) {
                CoverImage(item.cover).frame(width: 60, height: 60).clipShape(shape)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).type(13.5, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.94))
                    Text(item.song?.artist ?? "\(item.playlist?.trackIDs.count ?? 0) songs").type(11, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1).padding(.horizontal, 11)
                Spacer(minLength: 0)
            }
            .background(Color(hex: 0x1A1A1C), in: shape).grows(id, corner: corner).contentShape(shape)
        }
        .buttonStyle(PressBounce(scale: 0.97))
    }
}

/// How far the big cards have scrolled away, 0 to 1. A class, so that scrolling redraws only the bar.
@MainActor @Observable
final class HomeScroll {
    var progress: CGFloat = 0
}

/// Mochy's mark over the cards. Once they scroll away it turns into the word Home, on glass.
private struct HomeTopBar: View {
    let scroll: HomeScroll
    @Environment(\.screen) private var screen

    var body: some View {
        let away = scroll.progress > 0.5
        HStack {
            ZStack(alignment: .leading) {
                Image("mochyMark").resizable().scaledToFit().frame(width: 31, height: 34)
                    .scaleEffect(away ? 0.75 : 1, anchor: .leading).softBlur(away ? 5 : 0).opacity(away ? 0 : 1)
                Text("Home").type(32, .bold, em: -0.06)
                    .softBlur(away ? 0 : 5).opacity(away ? 1 : 0)
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mochy, Home")
            .accessibilityAddTraits(.isHeader)
            Spacer()
            ProfileButton().scaleEffect(away ? 0.9 : 1, anchor: .trailing)
        }
        .animation(Motion.bars, value: away)
        .padding(.leading, Theme.homeInset).padding(.trailing, 30)
        .frame(height: 44)
        .padding(.top, 14)
        .background(alignment: .top) {
            LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0), .init(color: .black.opacity(0.6), location: 0.3),
                                   .init(color: .black.opacity(0.3), location: 0.6), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .background(Prefs.shared.on(.blur) && Prefs.shared.on(.progressiveBlur) ? AnyShapeStyle(Material.ultraThinMaterial) : AnyShapeStyle(Color.clear))
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .frame(height: screen.top + 74)
                .opacity(scroll.progress)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }
}

/// What Home shows, worked out from the library.
struct HomeFeed {
    struct Hero: Identifiable {
        enum Kind { case pick, resume, speedDial, random }
        var kind = Kind.pick
        let id: String
        let label: String
        /// The song the label talks about, shown with its cover.
        var seed: Track?
        let title: String
        let cover: Cover
        let tracks: [Track]
        let route: Route?
    }

    var heroes: [Hero] = []
    var recent: [Track] = []
    var pinned: [Playlist] = []
    var mostPlayed: [Track] = []
    var albums: [Album] = []
    var artists: [Artist] = []
    var forgotten: [Track] = []
    var videos: [Track] = []
    var dial: [DialItem] = []

    @MainActor init(_ library: Library, now: Date = Date()) {
        recent = Array(library.recent.prefix(12))
        pinned = library.playlists.filter(\.pinned)
        mostPlayed = Array(library.mostPlayed.prefix(12))
        albums = library.albums.sorted { ($0.tracks.map(\.added).max() ?? now) > ($1.tracks.map(\.added).max() ?? now) }
        artists = library.artists.sorted { $0.plays > $1.plays }
        let recently = now.addingTimeInterval(-12 * 3600)
        forgotten = Array(library.liked.filter { ($0.lastPlayed ?? .distantPast) < recently }.prefix(9))
        videos = library.tracks.filter { $0.source == .youtube }
        dial = pinned.map { DialItem($0, cover: library.tracks(in: $0).first?.cover ?? .generated($0.name)) }
        for song in library.mostPlayed.prefix(20) + library.recent.prefix(20) where !dial.contains(where: { $0.id == song.id }) { dial.append(DialItem(song)) }
        dial = Array(dial.prefix(27))

        if let last = recent.first {
            heroes.append(Hero(kind: .resume, id: "continue", label: "Continue", title: "\(last.title) - \(last.artist)", cover: last.cover, tracks: recent, route: nil))
        }
        if let top = mostPlayed.first, let artist = artists.first(where: { $0.name == top.artist }) {
            heroes.append(Hero(id: "artist", label: "Because you like", seed: top, title: artist.name, cover: top.cover,
                               tracks: artist.tracks, route: .artist(artist.name)))
        }
        for album in albums.prefix(3) where album.cover != heroes.first?.cover {
            heroes.append(Hero(id: album.id, label: "New in your library", title: "\(album.title) – \(album.artist)", cover: album.cover,
                               tracks: album.tracks, route: .album(album.id)))
        }
        for playlist in pinned.prefix(1) {
            let tracks = library.tracks(in: playlist)
            guard let first = tracks.first else { continue }
            heroes.append(Hero(id: playlist.id.uuidString, label: "Pinned playlist", title: playlist.name, cover: first.cover,
                               tracks: tracks, route: .playlist(playlist.id)))
        }
        if heroes.isEmpty, let track = library.tracks.first {
            heroes.append(Hero(id: track.id, label: "New in your library", title: track.title, cover: track.cover,
                               tracks: library.tracks, route: nil))
        }
    }
}

struct ProfileButton: View {
    @Environment(Router.self) private var router
    var body: some View {
        Button { Haptic.tap(); withAnimation(Motion.spring(0.8, 420)) { router.account = true } } label: { Avatar(size: 36) }
            .buttonStyle(PressBounce())
            .accessibilityLabel("Profile and settings")
            .accessibilityIdentifier("profile")
    }
}

/// The user's picture, or the first letter of their name.
struct Avatar: View {
    let size: CGFloat
    private let prefs = Prefs.shared
    private let profile = Profile.shared
    var body: some View {
        Circle().fill(Theme.tileHigh)
            .overlay {
                if let photo = profile.photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else if let letter = prefs.text(.profileName).first {
                    Text(String(letter).uppercased()).type(size * 0.42, .bold, em: 0).foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
    }
}
