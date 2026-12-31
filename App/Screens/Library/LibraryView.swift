import SwiftUI

struct LibraryView: View {
    enum Part: String, CaseIterable, Identifiable {
        case all = "All", local = "Local", history = "History", genres = "Genres"
        var id: String { rawValue }
    }

    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var part = Part.all
    @State private var text = ""
    @State private var naming = false
    @FocusState private var focused: Bool

    var body: some View {
        CollapsingPage(title: "Library", tab: .library) {
            SearchField(prompt: "Search your library", text: $text, focused: $focused)
        } content: {
            if text.isEmpty {
                PartPicker(selection: $part)
                    .padding(.horizontal, Theme.pageInset)
                    .padding(.bottom, 14)
                switch part {
                case .all: all
                case .local: TrackList(tracks: library.tracks.filter { $0.source == .file || $0.source == .demo }, title: "Local", empty: "Import songs from the Files app to see them here.")
                case .history: history
                case .genres: genres
                }
            } else {
                TrackList(tracks: library.search(text), title: "Library", empty: "No song matches “\(text)”.")
            }
        }
        .playlistNameAlert("New playlist", isPresented: $naming) { name in
            router.open(.playlist(library.createPlaylist(name).id))
        }
    }

    // MARK: All

    @ViewBuilder private var all: some View {
        let pinned = library.playlists.filter(\.pinned)
        let kept = library.kept
        VStack(spacing: 10) {
            if !pinned.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(pinned) { playlist in
                        Button { Haptic.tap(); router.open(.playlist(playlist.id)) } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { PlaylistCover(playlist: playlist) }
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(PressBounce(scale: 0.95))
                        .accessibilityLabel(playlist.name)
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                category("Songs", kept.count, kept.map(\.cover), .songs)
                category("Playlists", library.playlists.count, library.playlists.flatMap { library.tracks(in: $0) }.map(\.cover), .playlists)
                category("Albums", library.albums.count, library.albums.map(\.cover), .albums)
                category("Artists", library.artists.count, library.artists.map(\.cover), .artists)
            }
            category("Recently added", kept.count, kept.map(\.cover), .recentlyAdded, wide: true)
            category("Liked", library.liked.count, [.liked] + library.liked.map(\.cover), .liked, wide: true)
            HStack(spacing: 9) {
                LightPill(title: "Import music", icon: "plus") { router.importing = true }
                    .accessibilityIdentifier("import")
                LightPill(title: "New playlist", icon: "text.badge.plus") { naming = true }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func category(_ title: String, _ count: Int, _ covers: [Cover], _ route: Route, wide: Bool = false) -> some View {
        Button { Haptic.tap(); router.open(route) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).type(15, .bold, em: -0.04).foregroundStyle(.white)
                Text("\(count)").type(32, .bold).foregroundStyle(Theme.secondary)
            }
            .padding(.leading, 14).padding(.top, 12)
            .frame(maxWidth: .infinity, minHeight: wide ? 104 : 78, maxHeight: wide ? 104 : 78, alignment: .leading)
            .overlay(alignment: .bottomTrailing) { FannedCovers(covers: covers, size: wide ? 60 : 46).offset(x: 6, y: 12) }
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressBounce(scale: 0.96))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("category-\(title)")
    }

    // MARK: History and genres

    @ViewBuilder private var history: some View {
        let songs = library.recent
        let days = Dictionary(grouping: songs) { Calendar.current.startOfDay(for: $0.lastPlayed ?? .distantPast) }
        if songs.isEmpty { NothingToShow(text: "Songs you play show up here.") }
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                Text(day.formatted(date: .long, time: .omitted)).type(20, .bold).foregroundStyle(.white)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                ForEach(days[day] ?? []) { track in
                    TrackRow(track: track) { player.play(songs, at: songs.firstIndex(of: track) ?? 0, title: "History") }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    @ViewBuilder private var genres: some View {
        if library.genres.isEmpty {
            NothingToShow(text: "Genres of the songs you play or import show up here.")
        } else {
            LazyVStack(spacing: 6) {
                ForEach(library.genres, id: \.name) { genre in
                    LinkRow(title: genre.name, subtitle: summary(genre.tracks), arrow: false, route: .genre(genre.name)) { CoverImage(genre.tracks[0].cover) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

/// Two covers fanned out, the back one dimmed.
struct FannedCovers: View {
    let covers: [Cover]
    let size: CGFloat

    var body: some View {
        let front = covers.first
        let back = covers.first { $0 != front }
        ZStack {
            if let back { layer(back).opacity(0.55).rotationEffect(.degrees(-9)).offset(x: -size * 0.42) }
            if let front { layer(front).rotationEffect(.degrees(7)) }
        }
        .accessibilityHidden(true)
    }

    private func layer(_ cover: Cover) -> some View {
        CoverImage(cover).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2))
    }
}

struct PartPicker: View {
    @Binding var selection: LibraryView.Part
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(LibraryView.Part.allCases) { part in
                Button { Haptic.tick(); withAnimation(Motion.tabs) { selection = part } } label: {
                    Text(part.rawValue).type(13, .semibold, em: -0.03)
                        .foregroundStyle(.white.opacity(part == selection ? 1 : 0.72))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background {
                            if part == selection {
                                Capsule().fill(Theme.chipSelected).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .background(Theme.chip, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PressBounce(scale: 0.95))
                .accessibilityAddTraits(part == selection ? .isSelected : [])
                .accessibilityIdentifier("part-\(part.rawValue)")
            }
        }
        .padding(3)
        .background(Theme.chipTrack, in: Capsule())
    }
}

struct NothingToShow: View {
    var text = "Nothing to show"
    var body: some View {
        Text(text).type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.homeInset).padding(.vertical, 60)
    }
}

struct TrackList: View {
    let tracks: [Track]
    let title: String
    var empty = "Nothing to show"
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if tracks.isEmpty {
            NothingToShow(text: empty)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                    TrackRow(track: track) { player.play(tracks, at: i, title: title) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }
}

struct GenreTiles: View {
    /// Shows the online catalogue's genres instead of the library's.
    var online = false
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    private static let tints: [Color] = [0xD36B8F, 0x4F8FD9, 0x5FA66A, 0xD98B3E, 0x8A6BD1, 0x3FA9A5, 0xC75450, 0xB79A3B].map { Color(hex: $0) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            if online {
                ForEach(Array(Audius.genres.enumerated()), id: \.element) { i, name in
                    MoodTile(title: name, tint: Self.tints[i % Self.tints.count], covers: [.generated(name), .generated("\(name)|back")]) { router.open(.onlineGenre(name)) }
                }
            } else {
                ForEach(Array(library.genres.enumerated()), id: \.element.name) { i, genre in
                    MoodTile(title: genre.name, tint: Self.tints[i % Self.tints.count], covers: covers(genre.tracks)) { router.open(.genre(genre.name)) }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }

    private func covers(_ tracks: [Track]) -> [Cover] {
        let first = tracks.first?.cover
        return [first, tracks.first { $0.cover != first }?.cover].compactMap { $0 }
    }
}

/// Songs, albums, artists or playlists, under letters.
struct LibraryListPage: View {
    let route: Route
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        PlainPage(title: title) {
            switch route {
            case .songs:
                let songs = library.kept.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                letters(songs, name: \.title) { track in
                    TrackRow(track: track) { player.play(songs, at: songs.firstIndex(of: track) ?? 0, title: "Songs") }
                }
            case .albums:
                letters(library.albums, name: \.title) { album in
                    LinkRow(title: album.title, subtitle: "\(album.artist) · \(summary(album.tracks))", route: .album(album.id)) { CoverImage(album.cover) }
                }
            case .artists:
                letters(library.artists, name: \.name) { artist in
                    LinkRow(title: artist.name, subtitle: summary(artist.tracks), round: true, route: .artist(artist.name)) { CoverImage(artist.cover) }
                }
            default:
                letters(library.playlists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, name: \.name) { playlist in
                    LinkRow(title: playlist.name, subtitle: summary(library.tracks(in: playlist)), route: .playlist(playlist.id)) { PlaylistCover(playlist: playlist) }
                }
            }
        }
    }

    private var title: String {
        switch route {
        case .songs: "Songs"
        case .albums: "Albums"
        case .artists: "Artists"
        default: "Playlists"
        }
    }

    @ViewBuilder private func letters<Item: Identifiable>(_ items: [Item], name: (Item) -> String, @ViewBuilder row: @escaping (Item) -> some View) -> some View {
        let groups = Dictionary(grouping: items) { item -> String in
            let first = name(item).prefix(1).uppercased()
            return first.first?.isLetter == true ? first : "#"
        }
        if items.isEmpty { NothingToShow() }
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(groups.keys.sorted(), id: \.self) { letter in
                Text(letter).type(22, .bold).foregroundStyle(.white).padding(.top, 10)
                    .accessibilityAddTraits(.isHeader)
                ForEach(groups[letter] ?? []) { row($0) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
    }
}

struct LinkRow<Art: View>: View {
    let title: String
    let subtitle: String
    var round = false
    var arrow = true
    let route: Route
    @ViewBuilder let art: Art
    @Environment(Router.self) private var router

    var body: some View {
        Button { Haptic.tap(); router.open(route) } label: {
            HStack(spacing: 13) {
                art.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: round ? 27 : 14))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).type(15, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.94)).lineLimit(1)
                    Text(subtitle).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if arrow { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.35)) }
            }
        }
        .buttonStyle(RowPress())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("row-\(title)")
    }
}

struct RecentlyAddedPage: View {
    @Environment(Library.self) private var library
    var body: some View {
        PlainPage(title: "Recently added") { TrackList(tracks: library.kept, title: "Recently added") }
    }
}

struct RecentlyPlayedPage: View {
    @Environment(Library.self) private var library
    var body: some View {
        PlainPage(title: "Recently Played") { TrackList(tracks: library.recent, title: "Recently Played") }
    }
}

/// A pushed page with a back button and a title.
struct PlainPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.screen) private var screen

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).type(34, .bold).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Theme.pageInset)
                    .padding(.top, screen.top + 62).padding(.bottom, 14)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clearsBars()
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { TopFade() }
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 17).padding(.top, 6) }
        .background(.black)
    }
}

/// The round back button. On detail pages it grows to hold the cover once the header has scrolled away.
struct BackButton: View {
    var cover: Cover?
    var plain = false
    @Environment(Router.self) private var router

    var body: some View {
        Button { Haptic.tap(); router.close() } label: {
            HStack(spacing: 10) {
                Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 20)
                if let cover {
                    CoverImage(cover).frame(width: 33, height: 33).clipShape(RoundedRectangle(cornerRadius: 9))
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .padding(.horizontal, cover == nil ? 5 : 14)
            .frame(height: cover == nil ? 30 : 47)
            .background {
                if cover != nil { Glass(shape: Capsule()) } else if !plain { Capsule().fill(Color(white: 0.24).opacity(0.7)) }
            }
            .frame(minWidth: 44, minHeight: 47)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce())
        .accessibilityLabel("Back")
        .accessibilityIdentifier("back")
    }
}
