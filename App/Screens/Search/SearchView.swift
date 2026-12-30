import Observation
import SwiftUI

@MainActor @Observable
final class SearchModel {
    enum YouTube { case idle, loading, found([Track]), failed(String) }

    var text = "" {
        didSet { if text != submitted { youTube = .idle; submitted = "" } }
    }
    private(set) var submitted = ""
    private(set) var youTube = YouTube.idle
    private(set) var history: [String] = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Asks YouTube. Only on Search, never while typing, because each search uses up the key's daily quota.
    func submit() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        submitted = text
        history = Array(([query] + history.filter { $0.localizedCaseInsensitiveCompare(query) != .orderedSame }).prefix(10))
        saveHistory()
        task?.cancel()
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

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", songs = "Songs", artists = "Artists", albums = "Albums", playlists = "Playlists", youTube = "YouTube"
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var model = model
        CollapsingPage(title: "Search", compact: focused || !model.text.isEmpty, tab: .search) {
            SearchField(prompt: "Songs, artists, albums", text: $model.text, focused: $focused) { model.submit() }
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
    }

    // MARK: Before a search

    @ViewBuilder private var browse: some View {
        if library.genres.isEmpty {
            EmptyState(icon: "square.grid.2x2", title: "Nothing to browse yet", message: "Genres of the songs you import show up here.")
        } else {
            header("Browse", rule: false)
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
        let songs = library.search(model.text)
        let artists = library.artists.filter { $0.name.localizedStandardContains(model.text) }
        let albums = library.albums.filter { "\($0.title) \($0.artist)".localizedStandardContains(model.text) }
        let playlists = library.playlists.filter { $0.name.localizedStandardContains(model.text) }

        chips
        if filter == .all, let top = songs.first {
            header("Top Results", rule: false)
            TopResult(track: top) { player.play(songs, title: "Search") }
        }
        if shows(.songs), songs.count > (filter == .all ? 1 : 0) {
            header("Songs", rule: filter == .all)
            rows(filter == .all ? Array(songs.prefix(6)) : songs, title: "Search")
        }
        if shows(.artists), !artists.isEmpty {
            header("Artists", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(artists) { artist in
                    CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(artist.name)) }) { CoverImage(artist.cover) }
                }
            }
        }
        if shows(.albums), !albums.isEmpty {
            header("Albums", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(albums) { album in
                    CoverCard(title: album.title, subtitle: album.artist, action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                }
            }
        }
        if shows(.playlists), !playlists.isEmpty {
            header("Playlists", rule: filter == .all)
            Shelf(inset: Theme.pageInset) {
                ForEach(playlists) { playlist in
                    CoverCard(title: playlist.name, subtitle: "Playlist", action: { router.open(.playlist(playlist.id)) }) { PlaylistCover(playlist: playlist) }
                }
            }
        }
        if shows(.youTube) {
            header("YouTube", rule: filter == .all && !songs.isEmpty)
            youTube
        } else if (filter == .songs && songs.isEmpty) || (filter == .artists && artists.isEmpty) || (filter == .albums && albums.isEmpty) || (filter == .playlists && playlists.isEmpty) {
            NothingToShow(text: "Nothing in your library matches “\(model.text)”.")
        }
    }

    private func shows(_ part: Filter) -> Bool { filter == .all || filter == part }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { item in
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
        .padding(.top, -4).padding(.bottom, 30)
    }

    private func rows(_ tracks: [Track], title: String) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                if i > 0 { Theme.divider.frame(height: 1) }
                TrackRow(track: track, style: .result) { focused = false; player.play(tracks, at: i, title: title) }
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
                    if APIKey.read() == nil {
                        LightPill(title: "Open Settings") { focused = false; router.tab = .settings; router.paths[.settings] = [.preferences] }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary).padding(.horizontal, Theme.pageInset)
    }

    private func header(_ title: String, rule: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if rule { Theme.divider.frame(height: 1).padding(.top, 22) }
            Text(title).type(22, .bold).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.bottom, 16)
    }
}

struct MoodTile: View {
    let title: String
    let tint: Color
    let covers: [Cover]
    let action: () -> Void

    var body: some View {
        Button { Haptic.tap(); action() } label: {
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
                    Text(title).type(15, .semibold, em: -0.04).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.35), radius: 6)
                        .padding(.leading, 14).padding(.trailing, 70)
                }
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressBounce(scale: 0.96))
    }

    private func layer(_ cover: Cover, _ size: CGFloat, _ angle: Double) -> some View {
        CoverImage(cover).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 9))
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
                CoverImage(track.cover).frame(width: 108, height: 108).clipShape(RoundedRectangle(cornerRadius: 8))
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
