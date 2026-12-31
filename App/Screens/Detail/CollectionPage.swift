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
    @FocusState private var focused: Bool

    /// How far the songs of an online page have come.
    struct Online {
        /// The playlist's id, for its page on audius.co. Nil for a genre.
        var id: String?
        let loading: Bool
        let problem: String?
        let retry: () -> Void
    }

    enum Sort: String, CaseIterable, Identifiable {
        case custom = "custom order", title, artist, newest = "newest first"
        var id: String { rawValue }
    }

    /// Flow, Classic or Minimal. Numbers: ui/component/detail/PlaylistDetail.kt.
    private var look: String { Prefs.shared.text(.playlistStyle) }
    private var framed: CGFloat { min(screen.size.width * 0.72, 340) }
    private var headerHeight: CGFloat {
        let text: CGFloat = screen.top + 198
        return look == "Classic" ? text + framed + 22 : look == "Minimal" ? text : screen.size.height * 0.6
    }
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
                if look == "Classic" || look == "Minimal" { compactHeader } else { header }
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
        .background { backdrop.ignoresSafeArea() }
        .overlay(alignment: .top) { TopFade(color: look == "Minimal" ? .black : colors.page).opacity(scrolled ? 1 : 0) }
        .overlay(alignment: .topLeading) { BackButton(cover: scrolled ? cover : nil).padding(.leading, 19).padding(.top, 6) }
        .overlay(alignment: .topTrailing) { more }
        .task(id: cover) {
            colors = Artwork.cachedColors(cover) ?? colors
            colors = await Artwork.colors(cover)
        }
    }

    private var pageColor: some View {
        colors.page.overlay(.black.opacity(0.12)).animation(.easeInOut(duration: 0.4), value: colors)
    }

    @ViewBuilder private var backdrop: some View {
        if look == "Minimal" {
            Color.black.overlay {
                pageColor.mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.86), location: 0.34),
                                                      .init(color: .black.opacity(0.18), location: 0.78), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
        } else { pageColor }
    }

    /// Classic stands the cover in a frame before its own blur, Minimal leaves it out.
    private var compactHeader: some View {
        VStack(spacing: 0) {
            if look == "Classic" {
                CoverImage(cover, large: true).frame(width: framed, height: framed).clipShape(RoundedRectangle(cornerRadius: Theme.cardCorner)).padding(.bottom, 22)
            }
            headerText.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, screen.top + 78)
        .background(alignment: .top) {
            if look == "Classic" {
                CoverImage(cover).frame(width: screen.size.width, height: headerHeight).blur(radius: 40, opaque: true)
                    .mask(LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .clear, location: 0.95)], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
        }
    }

    private var header: some View {
        let height = headerHeight, still = reduceMotion, soft = Prefs.shared.on(.elementBlur)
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
                    .blur(radius: y < 0 && !still && soft ? min(-y / height * 14, 14) : 0)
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
            Text(title).type(look == "Minimal" ? 32 : 24, .bold, em: -0.06).lineLimit(2).accessibilityAddTraits(.isHeader)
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
            endOfLine
            let artists = Array(shown.reduce(into: [String: Int]()) { $0[$1.artist, default: 0] += 1 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(12).map(\.key))
            if artists.count > 1 {
                SectionTitle(title: "Featured Artist").padding(.top, 22)
                Shelf {
                    ForEach(artists, id: \.self) { name in
                        if let song = shown.first(where: { $0.artist == name }) {
                            CoverCard(title: name, subtitle: "", size: 95, round: true, action: { router.open(song.artistRoute) }) { CoverImage(song.cover) }
                        }
                    }
                }
                .padding(.top, 9)
            }
        }
    }

    /// Mochy ends a list like a till receipt.
    private var endOfLine: some View {
        let minutes = Int((shown.reduce(0) { $0 + $1.duration } + 30) / 60)
        return HStack(spacing: 0) {
            Text(shown.count == 1 ? "1 SONG" : "\(shown.count) SONGS").font(.system(size: 8.5, weight: .medium, design: .monospaced)).tracking(0.3).opacity(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("END OF LINE").font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(4.2).opacity(0.78).fixedSize()
            Text(minutes == 1 ? "1 MINUTE" : "\(minutes) MINUTES").font(.system(size: 8.5, weight: .medium, design: .monospaced)).tracking(0.3).opacity(0.6)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(.white).lineLimit(1)
        .frame(height: 25)
        .overlay(alignment: .top) { Color.white.opacity(0.24).frame(height: 0.75) }
        .overlay(alignment: .bottom) { Color.white.opacity(0.24).frame(height: 0.75) }
        .padding(.horizontal, Theme.homeInset).padding(.top, 18).padding(.bottom, 6)
        .accessibilityHidden(true)
    }

    private var more: some View {
        Button {
            Haptic.tap()
            router.listMenu = ListTarget(title: title, cover: cover, tracks: tracks, playlist: playlist?.id, online: online?.id)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.35), in: Circle())
                .frame(width: 47, height: 47)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.85))
        .disabled(tracks.isEmpty)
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
