import SwiftUI

/// The page behind a playlist, an album, a genre and the liked songs.
struct CollectionPage: View {
    let title: String
    let creators: String
    let cover: Cover
    let tracks: [Track]
    var playlist: Playlist?
    var online: Online?
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var colors = CoverColors.fallback
    @State private var scrolled = false
    @State private var searching = false
    @State private var text = ""
    @State private var sort = Sort.custom
    @State private var renaming = false
    @State private var deleting = false
    @FocusState private var focused: Bool

    /// How far the songs of an online page have come.
    struct Online {
        let loading: Bool
        let problem: String?
        let retry: () -> Void
    }

    enum Sort: String, CaseIterable, Identifiable {
        case custom = "custom order", title, artist, newest = "newest first"
        var id: String { rawValue }
    }

    private var headerHeight: CGFloat { screen.size.height * 0.6 }
    private var shown: [Track] {
        let found = text.isEmpty ? tracks : tracks.filter { "\($0.title) \($0.artist)".localizedStandardContains(text) }
        switch sort {
        case .custom: return found
        case .title: return found.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return found.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .newest: return found.sorted { $0.added > $1.added }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if searching {
                    SearchField(prompt: "Search in \(title)", text: $text, focused: $focused)
                        .padding(.horizontal, Theme.pageInset).padding(.bottom, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                list
            }
            .onGeometryChange(for: Bool.self) { [headerHeight] in $0.frame(in: .scrollView).minY < -headerHeight * 0.75 } action: { past in
                withAnimation(Motion.bars) { scrolled = past }
            }
        }
        .clearsBars()
        .scrollDismissesKeyboard(.immediately)
        .ignoresSafeArea(edges: .top)
        .background { pageColor.ignoresSafeArea() }
        .overlay(alignment: .top) { TopFade(color: colors.page).opacity(scrolled ? 1 : 0) }
        .overlay(alignment: .topLeading) { BackButton(cover: scrolled ? cover : nil).padding(.leading, 19).padding(.top, 6) }
        .overlay(alignment: .topTrailing) { if let playlist { playlistMenu(playlist) } }
        .task(id: cover) {
            colors = Artwork.cachedColors(cover) ?? colors
            colors = await Artwork.colors(cover)
        }
        .playlistNameAlert("Rename playlist", isPresented: $renaming, start: title) { name in
            if let playlist { library.edit(playlist) { $0.name = name } }
        }
        .confirmationDialog("Delete “\(title)”?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) {
                router.close()
                if let playlist { library.delete(playlist) }
            }
        } message: { Text("The songs stay in your library.") }
    }

    private var pageColor: some View {
        colors.page.overlay(.black.opacity(0.12)).animation(.easeInOut(duration: 0.4), value: colors)
    }

    private var header: some View {
        let height = headerHeight, still = reduceMotion
        return CoverImage(cover, large: true)
            .frame(width: screen.size.width, height: height)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.34), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.24))
            }
            .visualEffect { content, proxy in
                let y = proxy.frame(in: .scrollView).minY
                return content
                    .scaleEffect(y > 0 ? 1 + y / height : 1, anchor: .bottom)
                    .offset(y: y < 0 && !still ? -y * 0.2 : 0)
                    .blur(radius: y < 0 && !still ? min(-y / height * 14, 14) : 0)
            }
            // The cover lags behind while scrolling and must not show under the songs. Above, it may stretch when pulled down.
            .mask(alignment: .bottom) { Rectangle().padding(.top, -height) }
            .overlay {
                LinearGradient(stops: [.init(color: colors.page.opacity(0), location: 0.5), .init(color: colors.page.opacity(0.75), location: 0.78),
                                       .init(color: colors.page, location: 1)], startPoint: .top, endPoint: .bottom)
                    .overlay {
                        LinearGradient(colors: [.clear, .black.opacity(0.12)], startPoint: .center, endPoint: .bottom)
                    }
            }
            .overlay(alignment: .bottomLeading) { headerText }
    }

    private var headerText: some View {
        let playing = player.isPlaying && player.queue.title == title
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).type(24, .bold, em: -0.06).lineLimit(2).accessibilityAddTraits(.isHeader)
            if !creators.isEmpty {
                Text(creators).type(15, .bold, em: -0.04).foregroundStyle(.white.opacity(0.86)).lineLimit(1).padding(.top, 2)
            }
            Text(online?.loading == true ? "Loading…" : summary(tracks)).type(11, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.62)).padding(.top, 4)
            HStack(spacing: 4) {
                PlayPill(playing: playing) {
                    if player.queue.title == title, player.current != nil { player.toggle() } else { player.play(shown, title: title) }
                }
                .accessibilityIdentifier("play-all")
                .padding(.trailing, 5)
                CircleAction(icon: "shuffle", label: "Shuffle", spins: true) { player.shufflePlay(tracks, title: title) }
                CircleAction(icon: "magnifyingglass", label: "Search in this list") {
                    withAnimation(Motion.bars) { searching.toggle(); text = "" }
                    focused = searching
                }
                if online != nil {
                    CircleAction(icon: "plus", label: "Save as a playlist") {
                        library.createPlaylist(title, tracks: tracks)
                        router.say("Saved to your playlists")
                    }
                }
                if let playlist {
                    CircleAction(icon: playlist.pinned ? "pin.fill" : "pin", label: playlist.pinned ? "Unpin" : "Pin") {
                        library.edit(playlist) { $0.pinned.toggle() }
                    }
                }
            }
            .disabled(tracks.isEmpty)
            .padding(.top, 16)
            Menu {
                Picker("Sort by", selection: $sort) { ForEach(Sort.allCases) { Text($0.rawValue.capitalized).tag($0) } }
            } label: {
                HStack(spacing: 5) {
                    Text(sort.rawValue).type(13, .semibold, em: -0.03)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.7))
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .padding(.top, 12)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Theme.homeInset)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var list: some View {
        if let online, tracks.isEmpty, online.loading || online.problem != nil {
            if let problem = online.problem {
                NothingToShow(text: problem)
                LightPill(title: "Try again", action: online.retry)
            } else {
                VStack(spacing: 6) { ForEach(0..<7, id: \.self) { _ in BoneRow() } }.padding(.horizontal, Theme.homeInset)
            }
        } else if shown.isEmpty {
            NothingToShow(text: text.isEmpty ? "No songs here yet. Use a song's menu to add it." : "No song matches “\(text)”.")
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, track in
                    TrackRow(track: track, style: .page, playlist: playlist) { player.play(shown, at: i, title: title) }
                        .padding(.vertical, 6.5)
                }
            }
            .padding(.horizontal, Theme.homeInset)
            // Mochy ends a list like a till receipt.
            Text("\(shown.count) × songs ........ \(shown.reduce(0) { $0 + $1.duration }.clock)")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.4))
                .padding(.vertical, 28)
                .accessibilityHidden(true)
        }
    }

    private func playlistMenu(_ playlist: Playlist) -> some View {
        Menu {
            Button { renaming = true } label: { Label("Rename", systemImage: "pencil") }
            Button(role: .destructive) { deleting = true } label: { Label("Delete playlist", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.35), in: Circle())
                .frame(width: 47, height: 47)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Playlist options")
        .padding(.trailing, 14).padding(.top, 6)
    }
}

struct AlbumPage: View {
    let id: String
    @Environment(Library.self) private var library
    var body: some View {
        if let album = library.albums.first(where: { $0.id == id }) {
            CollectionPage(title: album.title, creators: album.artist, cover: album.cover, tracks: album.tracks)
        } else {
            PlainPage(title: "Album") { NothingToShow(text: "This album is no longer in your library.") }
        }
    }
}

struct PlaylistPage: View {
    let id: UUID
    @Environment(Library.self) private var library
    var body: some View {
        if let playlist = library.playlist(id) {
            let tracks = library.tracks(in: playlist)
            CollectionPage(title: playlist.name, creators: names(tracks), cover: tracks.first?.cover ?? .generated(playlist.name), tracks: tracks, playlist: playlist)
        } else {
            PlainPage(title: "Playlist") { NothingToShow(text: "This playlist was deleted.") }
        }
    }
}

struct GenrePage: View {
    let name: String
    @Environment(Library.self) private var library
    var body: some View {
        let tracks = library.genres.first { $0.name == name }?.tracks ?? []
        CollectionPage(title: name, creators: names(tracks), cover: tracks.first?.cover ?? .generated(name), tracks: tracks)
    }
}

struct LikedPage: View {
    @Environment(Library.self) private var library
    var body: some View {
        CollectionPage(title: "Liked", creators: names(library.liked), cover: .liked, tracks: library.liked)
    }
}

/// "Ada, Bo and 3 more"
func names(_ tracks: [Track]) -> String {
    var seen: [String] = []
    for track in tracks where !track.artist.isEmpty && !seen.contains(track.artist) { seen.append(track.artist) }
    return seen.count <= 2 ? seen.joined(separator: " and ") : "\(seen[0]), \(seen[1]) and \(seen.count - 2) more"
}
