import SwiftUI

struct LibraryView: View {
    enum Part: String, CaseIterable, Identifiable {
        case all = "All", local = "Local", offline = "Offline", history = "History", genres = "Genres", imported = "Imported"
        var id: String { rawValue }
    }

    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var part = Part.all
    @State private var text = ""
    @FocusState private var focused: Bool
    private let prefs = Prefs.shared

    var body: some View {
        CollapsingPage(title: "Library", tab: .library) {
            SearchField(prompt: part == .local ? "Search your local music" : part == .offline ? "Search offline music" : "Search your library", text: $text, focused: $focused)
        } content: {
            if text.isEmpty {
                PartPicker(selection: $part)
                    .padding(.horizontal, Theme.pageInset)
                    .padding(.bottom, 14)
                switch part {
                case .all: all
                case .local: local
                case .offline: TrackList(tracks: library.tracks.filter(isOffline), title: "Offline", empty: "Nothing saved for offline yet")
                case .history: history
                case .genres: genres
                case .imported: imported
                }
            } else {
                let found = library.search(text).filter { part == .local ? isLocal($0) : part != .offline || isOffline($0) }
                TrackList(tracks: found, title: "Library", empty: "Nothing in your library matches “\(text)”")
            }
        }
    }

    /// Songs from the user's own files.
    private var files: [Track] { library.tracks.filter(isLocal) }
    private func isLocal(_ track: Track) -> Bool { track.source == .file || track.source == .demo }
    /// These play without a connection.
    private func isOffline(_ track: Track) -> Bool { isLocal(track) || Downloads.shared.files[track.id] != nil }

    // MARK: All

    @ViewBuilder private var all: some View {
        let pinned = library.playlists.filter(\.pinned)
        let kept = library.kept
        VStack(spacing: 10) {
            if !prefs.on(.hideImportBanner) {
                ImportBanner { withAnimation(Motion.bars) { prefs.set(.hideImportBanner, true) } }.padding(.bottom, 12)
            }
            if kept.isEmpty, library.playlists.isEmpty {
                NothingToShow(text: prefs.on(.hideImportBanner) ? "Nothing here yet. Import your music to fill your library." : "Nothing here yet. Import your music above to fill your library.")
                if prefs.on(.hideImportBanner) { ManagePill(title: "Manage imports") { router.open(.setting(.imports)) } }
            } else {
                if !pinned.isEmpty {
                    Text("Pinned").type(20, .bold).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.pageInset).accessibilityAddTraits(.isHeader)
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
                    .padding(.horizontal, Theme.pageInset).padding(.bottom, 12)
                }
                cards {
                    LibraryCard("Songs", kept.count, kept.map(\.cover)) { router.open(.songs) }
                    LibraryCard("Playlists", library.playlists.count, library.playlists.flatMap { library.tracks(in: $0) }.map(\.cover)) { router.open(.playlists) }
                    LibraryCard("Albums", library.albums.count, library.albums.map(\.cover)) { router.open(.albums) }
                    LibraryCard("Artists", library.artists.count, library.artists.map(\.cover)) { router.open(.artists) }
                }
                VStack(spacing: 10) {
                    LibraryCard("Recently added", kept.count, kept.map(\.cover), wide: true) { router.open(.recentlyAdded) }
                    LibraryCard("Liked", library.liked.count, [.liked] + library.liked.map(\.cover), wide: true) { router.open(.liked) }
                }
                .padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private func cards(@ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10, content: content).padding(.horizontal, Theme.pageInset)
    }

    // MARK: Local

    @ViewBuilder private var local: some View {
        let songs = files
        if songs.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                LocalCard(title: "Import your local music here", count: 0) { router.importing = true }.accessibilityIdentifier("import")
                Text("Or").type(13, .bold, em: 0).foregroundStyle(.white).padding(.horizontal, 2).padding(.vertical, 10)
                LocalCard(title: "Let Mochy read a folder to find all your songs") { router.importing = true }
            }
            .padding(.horizontal, Theme.pageInset)
        } else {
            cards {
                LibraryCard("All songs", songs.count, songs.map(\.cover)) { player.play(songs, title: "Local") }
                LibraryCard("Recently added", songs.count, songs.dropFirst(2).map(\.cover)) { router.open(.recentlyAdded) }
            }
            .padding(.bottom, 22)
            TrackList(tracks: songs, title: "Local")
        }
        ManagePill(title: songs.isEmpty ? "Manage folders" : "Add music") { router.importing = true }.padding(.top, 14)
            .accessibilityIdentifier("manage-local")
    }

    // MARK: History and genres

    @ViewBuilder private var history: some View {
        let songs = library.recent
        let days = Dictionary(grouping: songs) { Calendar.current.startOfDay(for: $0.lastPlayed ?? .distantPast) }
        let shown = days.keys.sorted(by: >).prefix(3)
        if songs.isEmpty { NothingToShow(text: "Nothing played yet. Songs show up here as you listen.") } else {
            LibraryCard("All history", nil, songs.map(\.cover), wide: true) { router.open(.recentlyPlayed) }.padding(.horizontal, Theme.pageInset)
        }
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(shown, id: \.self) { day in
                Text(day.formatted(date: .long, time: .omitted)).type(20, .bold).foregroundStyle(.white)
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                ForEach((days[day] ?? []).prefix(8)) { track in
                    TrackRow(track: track) { player.play(songs, at: songs.firstIndex(of: track) ?? 0, title: "History") }
                }
            }
        }
        .padding(.horizontal, Theme.pageInset).padding(.top, 8)
    }

    @ViewBuilder private var genres: some View {
        if library.genres.isEmpty {
            NothingToShow(text: "No genres yet. Save, like or play a few songs and they'll sort themselves in here.")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(library.genres, id: \.name) { genre in
                    LinkRow(title: genre.name, subtitle: genre.tracks.count == 1 ? "1 song" : "\(genre.tracks.count) songs", arrow: false, route: .genre(genre.name)) { CoverImage(genre.tracks[0].cover) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    // MARK: Imported

    @ViewBuilder private var imported: some View {
        let found = (MusicService.all + [.other]).map { service in
            (service: service, songs: PlaylistImport.songs(from: service.name, in: library), lists: PlaylistImport.playlists(from: service.name, in: library))
        }
        let shown = found.filter { $0.service.id != MusicService.other.id || !$0.lists.isEmpty }
        VStack(alignment: .leading, spacing: 22) {
            ImportBanner()
            group("All music") {
                ForEach(shown, id: \.service.id) { item in
                    LibraryCard(item.service.name, item.songs.count, item.songs.map(\.cover), service: item.service) {
                        router.open(item.songs.isEmpty ? .setting(.imports) : .imported(item.service.name, lists: false))
                    }
                }
            }
            group("Playlists") {
                ForEach(shown, id: \.service.id) { item in
                    LibraryCard(item.service.name, item.lists.count, item.lists.compactMap { library.tracks(in: $0).first?.cover }, service: item.service) {
                        router.open(item.lists.isEmpty ? .setting(.imports) : .imported(item.service.name, lists: true))
                    }
                }
            }
            ManagePill(title: "Manage imports") { router.open(.setting(.imports)) }
        }
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).type(13, .bold, em: 0.03).foregroundStyle(.white).padding(.horizontal, Theme.pageInset).accessibilityAddTraits(.isHeader)
            cards(content)
        }
    }
}

/// A name, a number and two covers. Opens one part of the library. Source: LibraryDesign.kt.
private struct LibraryCard: View {
    let title: String
    let count: Int?
    let covers: [Cover]
    let wide: Bool
    let service: MusicService?
    let action: () -> Void
    @Environment(Router.self) private var router
    @State private var id = UUID()

    init(_ title: String, _ count: Int?, _ covers: [Cover], wide: Bool = false, service: MusicService? = nil, action: @escaping () -> Void) {
        self.title = title; self.count = count; self.covers = covers; self.wide = wide; self.service = service; self.action = action
    }

    var body: some View {
        let height: CGFloat = wide ? 104 : 78
        Button { router.tap(id, action) } label: {
            VStack(alignment: .leading, spacing: 4) {
                if count == nil { Spacer(minLength: 0) }
                HStack(spacing: 6) {
                    if let service { service.tile(18) }
                    Text(title).type(15, .bold, em: -0.04).foregroundStyle(.white).lineLimit(1)
                }
                if let count { Text("\(count)").type(32, .bold).foregroundStyle(Theme.secondary) }
            }
            .padding(.leading, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) { FannedCovers(covers: covers, size: wide ? 60 : 46).offset(x: 6, y: 12) }
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .grows(id, corner: 16)
        }
        .buttonStyle(PressBounce(scale: 0.96))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("category-\(title)")
    }
}

private struct LocalCard: View {
    let title: String
    var count: Int?
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).type(21, .bold, em: -0.03).multilineTextAlignment(.leading)
                if let count {
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text("\(count)").font(.system(size: 44, weight: .thin)).foregroundStyle(Theme.secondary)
                        Text("Imported from local").type(12, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18).background(Theme.tile, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressBounce(scale: 0.985))
        .accessibilityElement(children: .combine)
    }
}

private struct ManagePill: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title).type(12, .semibold, em: -0.02).foregroundStyle(.white).padding(.horizontal, 18).frame(minHeight: 30).background(Color(hex: 0x2E2E31), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.95))
        .frame(maxWidth: .infinity)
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

/// The parts of the library. Those that don't fit go to a second row. Source: LibraryTabs.kt.
struct PartPicker: View {
    @Binding var selection: LibraryView.Part

    var body: some View {
        ChipRows {
            // One track behind each row. There are never more rows than chips.
            ForEach(LibraryView.Part.allCases) { _ in Capsule().fill(Theme.chipTrack).accessibilityHidden(true) }
            ForEach(LibraryView.Part.allCases) { part in
                Button { Haptic.tick(); withAnimation(Motion.tabs) { selection = part } } label: {
                    Text(part.rawValue).type(13, .semibold, em: -0.03)
                        .foregroundStyle(.white.opacity(part == selection ? 1 : 0.72))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background(part == selection ? Theme.chipSelected : Theme.chip, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PressBounce(scale: 0.95))
                .accessibilityAddTraits(part == selection ? .isSelected : [])
                .accessibilityIdentifier("part-\(part.rawValue)")
            }
        }
    }
}

/// The first half of the views are the tracks, the second half the chips on them.
private struct ChipRows: Layout {
    private let pad: CGFloat = 3, gap: CGFloat = 4, rowGap: CGFloat = 6

    /// Each chip's place and each row's size.
    private func arrange(_ subviews: Subviews, _ width: CGFloat) -> (chips: [CGRect], rows: [CGRect]) {
        var chips: [CGRect] = [], rows: [CGRect] = []
        var x = pad, y = pad, height: CGFloat = 0
        func close() { rows.append(CGRect(x: 0, y: y - pad, width: x - gap + pad, height: height + 2 * pad)) }
        for chip in subviews.dropFirst(subviews.count / 2) {
            let size = chip.sizeThatFits(.unspecified)
            if x > pad, x + size.width > width - pad {
                close()
                y += height + 2 * pad + rowGap
                x = pad; height = 0
            }
            chips.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + gap
            height = max(height, size.height)
        }
        if !chips.isEmpty { close() }
        return (chips, rows)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity, rows = arrange(subviews, width).rows
        return CGSize(width: width.isFinite ? width : rows.map(\.width).max() ?? 0, height: rows.last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (chips, rows) = arrange(subviews, bounds.width)
        let half = subviews.count / 2
        for i in 0..<half {
            let row = i < rows.count ? rows[i] : CGRect(x: 0, y: 0, width: 0, height: 0)
            subviews[i].place(at: CGPoint(x: bounds.minX + row.minX, y: bounds.minY + row.minY), proposal: ProposedViewSize(row.size))
        }
        for (i, chip) in chips.enumerated() {
            subviews[half + i].place(at: CGPoint(x: bounds.minX + chip.minX, y: bounds.minY + chip.minY), proposal: ProposedViewSize(chip.size))
        }
    }
}

struct NothingToShow: View {
    var text = "Nothing to show"
    var body: some View {
        Text(text).type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary)
            .lineSpacing(5)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.pageInset).padding(.vertical, 60)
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
    @State private var naming = false

    var body: some View {
        PlainPage(title: title) {
            if route == .playlists {
                LightPill(title: "New playlist", icon: "text.badge.plus") { naming = true }.padding(.horizontal, Theme.pageInset).padding(.bottom, 12)
                    .playlistNameAlert("New playlist", isPresented: $naming) { name in router.open(.playlist(library.createPlaylist(name).id)) }
            }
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
        PlainPage(title: "History") { TrackList(tracks: library.recent, title: "History") }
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
