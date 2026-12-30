import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(Discover.self) private var discover
    @Environment(\.screen) private var screen
    @State private var summoned = false

    var body: some View {
        let feed = HomeFeed(library)
        let dial = fullDial(from: feed.dial)
        let pool = library.tracks.filter { $0.source != .youtube } + discover.trending
        let heroes = cards(feed, dial: !dial.isEmpty, random: pool.count >= 4)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    if heroes.isEmpty {
                        if discover.enabled, discover.problem == nil { bones } else { empty }
                    } else {
                        // Starts over when the online songs arrive, because the pages are counted from the middle.
                        HeroCarousel(items: heroes, dial: dial, pool: pool) { summoned = true }.id(heroes.count)
                        sections(feed)
                        online
                    }
                }
                .id("top")
            }
            .clearsBars()
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) { topBar }
            .background(.black)
            .sheet(isPresented: $summoned) { SpeedDialSheet(items: dial) }
            .task(id: player.active) {
                if player.active { await discover.load(favourite: library.mostPlayed.first { Audius.genres.contains($0.genre) }?.genre) }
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
    private func cards(_ feed: HomeFeed, dial: Bool, random: Bool) -> [HomeFeed.Hero] {
        var cards = Array((feed.heroes + discover.heroes).prefix(6))
        guard !cards.isEmpty else { return [] }
        if random { cards.insert(HomeFeed.Hero(kind: .random, id: "random", label: "", title: "Random plays", cover: .liked, tracks: [], route: nil), at: 1) }
        if dial { cards.insert(HomeFeed.Hero(kind: .speedDial, id: "dial", label: "", title: "Speed Dial", cover: .liked, tracks: [], route: nil), at: 1) }
        return cards
    }

    private var topBar: some View {
        HStack {
            Image("mochyMark").resizable().scaledToFit().frame(width: 31, height: 34)
                .foregroundStyle(.white)
                .accessibilityLabel("Mochy")
            Spacer()
            ProfileButton()
        }
        .padding(.leading, Theme.homeInset).padding(.trailing, 30)
        .frame(height: 44)
        .padding(.top, 14)
        .background(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: screen.top + 90)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var empty: some View {
        EmptyState(icon: "music.note", title: "Your music goes here",
                   message: discover.problem.map { "Online music could not be loaded. \($0) You can still import songs from the Files app." }
                       ?? "Import songs from the Files app, or search for music online.",
                   button: discover.problem == nil ? "Import music" : "Try again") {
            if discover.problem == nil { router.importing = true } else { Task { await discover.load(favourite: nil) } }
        }
            .padding(.top, screen.size.height * 0.28)
    }

    /// Home's shape while the first online songs are on their way.
    private var bones: some View {
        VStack(alignment: .leading, spacing: 34) {
            Theme.bone.opacity(0.5).frame(height: screen.size.height * 0.6)
            VStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in BoneRow() } }.padding(.horizontal, Theme.homeInset)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    @ViewBuilder private var online: some View {
        if !discover.trending.isEmpty {
            section("Trending now", 6) { TrackGrid(tracks: Array(discover.trending.prefix(30)), ranked: true, title: "Trending now") }
        }
        if !discover.playlists.isEmpty {
            section("Popular playlists", 6) {
                Shelf {
                    ForEach(discover.playlists) { list in
                        CoverCard(title: list.title, subtitle: list.by, action: { router.open(.onlinePlaylist(list)) }) { CoverImage(list.cover) }
                    }
                }
            }
        }
        if let genre = discover.genre {
            section("More \(genre.name)", 6, action: { router.open(.onlineGenre(genre.name)) }) {
                Shelf { ForEach(genre.tracks) { track in songCard(track, in: genre.tracks, "More \(genre.name)") } }
            }
        }
        if !discover.month.isEmpty {
            section("Best of the month", 6) {
                Shelf { ForEach(discover.month) { track in songCard(track, in: discover.month, "Best of the month") } }
            }
        }
    }

    @ViewBuilder private func sections(_ feed: HomeFeed) -> some View {
        if !feed.recent.isEmpty {
            section("Recently played", 0) {
                Shelf { ForEach(feed.recent) { track in songCard(track, in: feed.recent, "Recently played") } }
            }
        }
        if !feed.pinned.isEmpty {
            section("Pinned", 1) { Shelf { ForEach(feed.pinned) { playlistCard($0) } } }
        }
        if !feed.mostPlayed.isEmpty {
            section("Most played", 2) { TrackGrid(tracks: feed.mostPlayed, ranked: true, title: "Most played") }
        }
        if !feed.albums.isEmpty {
            section("Recently added", 3, action: { router.open(.recentlyAdded) }) {
                Shelf {
                    ForEach(feed.albums) { album in
                        CoverCard(title: album.title, subtitle: album.artist, action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                    }
                }
            }
        }
        if feed.artists.count > 1 {
            section("Artists", 4, action: { router.open(.artists) }) {
                Shelf {
                    ForEach(feed.artists) { artist in
                        CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(artist.name)) }) { CoverImage(artist.cover) }
                    }
                }
            }
        }
        if !library.playlists.isEmpty {
            section("Your playlists", 5, action: { router.open(.playlists) }) { Shelf { ForEach(library.playlists) { playlistCard($0) } } }
        }
        if !feed.forgotten.isEmpty {
            section("Don't forget these songs", 6) { TrackGrid(tracks: feed.forgotten, title: "Don't forget these songs") }
        }
        if !feed.videos.isEmpty {
            section("Music videos", 6) {
                Shelf {
                    ForEach(Array(feed.videos.enumerated()), id: \.element.id) { i, track in
                        videoCard(track) { player.play(feed.videos, at: i, title: "Music videos") }
                    }
                }
            }
        }
    }

    private func section(_ title: String, _ order: Int, action: (() -> Void)? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: title, action: action)
            content()
        }
        .reveal(order)
    }

    private func songCard(_ track: Track, in list: [Track], _ title: String) -> some View {
        CoverCard(title: track.title, subtitle: track.artist, action: {
            player.play(list, at: list.firstIndex(of: track) ?? 0, title: title)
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

/// What Home shows, worked out from the library.
struct HomeFeed {
    struct Hero: Identifiable {
        enum Kind { case pick, speedDial, random }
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

/// The first letter of the user's local name.
struct Avatar: View {
    let size: CGFloat
    @AppStorage("profileName") private var name = ""
    var body: some View {
        Circle().fill(Theme.tileHigh)
            .overlay {
                if let letter = name.first {
                    Text(String(letter).uppercased()).type(size * 0.42, .bold, em: 0).foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: size, height: size)
    }
}
