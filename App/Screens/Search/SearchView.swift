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

        if let top = songs.first {
            header("Top result", rule: false)
            TopResult(track: top) { player.play(songs, title: "Search") }
        }
        if songs.count > 1 {
            header("From your library")
            ForEach(Array(songs.enumerated().dropFirst().prefix(8)), id: \.element.id) { i, track in
                TrackRow(track: track) { player.play(songs, at: i, title: "Search") }
                    .padding(.vertical, 5)
            }
            .padding(.horizontal, Theme.pageInset)
        }
        if !artists.isEmpty {
            header("Artists")
            Shelf(inset: Theme.pageInset) {
                ForEach(artists) { artist in
                    CoverCard(title: artist.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(artist.name)) }) { CoverImage(artist.cover) }
                }
            }
        }
        if !albums.isEmpty {
            header("Albums")
            Shelf(inset: Theme.pageInset) {
                ForEach(albums) { album in
                    CoverCard(title: album.title, subtitle: album.artist, action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                }
            }
        }
        if !playlists.isEmpty {
            header("Playlists")
            Shelf(inset: Theme.pageInset) {
                ForEach(playlists) { playlist in
                    CoverCard(title: playlist.name, subtitle: "Playlist", action: { router.open(.playlist(playlist.id)) }) { PlaylistCover(playlist: playlist) }
                }
            }
        }
        header("YouTube", rule: !songs.isEmpty)
        youTube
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
            ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                TrackRow(track: track) { focused = false; player.play(tracks, at: i, title: "YouTube") }
                    .padding(.vertical, 5)
            }
            .padding(.horizontal, Theme.pageInset)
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
            HStack(spacing: 13) {
                CoverImage(track.cover).frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).type(18, .bold).foregroundStyle(.white).lineLimit(1)
                    Text("Song · \(track.artist)").type(13, .medium, em: -0.02).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
                Image("playGlyph").resizable().scaledToFit().frame(height: 15).foregroundStyle(Theme.pillContent)
                    .frame(width: 40, height: 40).background(Theme.pill, in: Circle())
            }
            .padding(12)
            .background(Theme.tile, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressBounce(scale: 0.97))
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
