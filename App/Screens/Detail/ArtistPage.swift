import SwiftUI

struct ArtistPage: View {
    let name: String
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @State private var scrolled = false
    @State private var colors = CoverColors.fallback

    var body: some View {
        if let artist = library.artists.first(where: { $0.name == name }) {
            page(artist)
        } else {
            PlainPage(title: name) { NothingToShow(text: "No songs by this artist in your library yet.") }
        }
    }

    private func page(_ artist: Artist) -> some View {
        let albums = library.albums.filter { $0.artist == name }
        let latest = albums.max { ($0.tracks.first?.added ?? .distantPast) < ($1.tracks.first?.added ?? .distantPast) }
        let videos = artist.tracks.filter { $0.source == .youtube }
        let genres = Set(artist.tracks.map(\.genre)).subtracting([""])
        let similar = library.artists.filter { other in other.name != name && other.tracks.contains { genres.contains($0.genre) } }
        let playlists = library.playlists.filter { list in artist.tracks.contains { list.trackIDs.contains($0.id) } }

        return ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                banner(artist)
                if let latest { latestCard(latest).padding(.horizontal, Theme.homeInset).padding(.top, -10) }
                section("Top songs") { TrackGrid(tracks: Array(artist.tracks.prefix(12)), ranked: true, title: name) }
                if !albums.isEmpty {
                    section("Albums") {
                        Shelf {
                            ForEach(albums) { album in
                                CoverCard(title: album.title, subtitle: summary(album.tracks), action: { router.open(.album(album.id)) }) { CoverImage(album.cover) }
                            }
                        }
                    }
                }
                if !videos.isEmpty { section("Videos") { TrackGrid(tracks: videos, title: "\(name) videos") } }
                if !playlists.isEmpty {
                    section("In your playlists") {
                        Shelf {
                            ForEach(playlists) { playlist in
                                CoverCard(title: playlist.name, subtitle: "", action: { router.open(.playlist(playlist.id)) }) { PlaylistCover(playlist: playlist) }
                            }
                        }
                    }
                }
                if !similar.isEmpty {
                    section("Similar artists") {
                        Shelf {
                            ForEach(similar) { other in
                                CoverCard(title: other.name, subtitle: "", size: 104, round: true, action: { router.open(.artist(other.name)) }) { CoverImage(other.cover) }
                            }
                        }
                    }
                }
            }
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -300 } action: { past in
                withAnimation(Motion.bars) { scrolled = past }
            }
        }
        .clearsBars()
        .ignoresSafeArea(edges: .top)
        .background { colors.page.ignoresSafeArea().animation(.easeInOut(duration: 0.4), value: colors) }
        .task(id: artist.cover) { colors = await Artwork.colors(artist.cover) }
        .overlay(alignment: .topLeading) { BackButton(cover: scrolled ? artist.cover : nil, plain: true).padding(.leading, 26).padding(.top, 6) }
        .overlay(alignment: .topTrailing) { ProfileButton().padding(.trailing, 30).padding(.top, 9) }
    }

    private func banner(_ artist: Artist) -> some View {
        let height = screen.size.height * 0.46
        let playing = player.isPlaying && player.queue.title == name
        return CoverImage(artist.cover, large: true)
            .frame(width: screen.size.width, height: height)
            .overlay {
                CoverImage(artist.cover).blur(radius: 34, opaque: true)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 0.7)], startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: colors.page.opacity(0.1), location: 0.3), .init(color: colors.page, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    CoverImage(artist.cover).frame(width: 96, height: 96).clipShape(Circle()).padding(.bottom, 12)
                    Text(name).type(36, .bold).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary(artist.tracks)).type(12, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.62)).padding(.top, 2)
                    HStack(spacing: 9) {
                        PlayPill(playing: playing) {
                            if player.queue.title == name, player.current != nil { player.toggle() } else { player.play(artist.tracks, title: name) }
                        }
                        CircleAction(icon: "shuffle", label: "Shuffle", spins: true) { player.shufflePlay(artist.tracks, title: name) }
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, Theme.homeInset)
            }
    }

    private func latestCard(_ album: Album) -> some View {
        Button { Haptic.tap(); router.open(.album(album.id)) } label: {
            HStack(spacing: 14) {
                CoverImage(album.cover).frame(width: 74, height: 74).clipShape(RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Newest in your library").type(12, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.55))
                    Text(album.title).type(17, .bold).foregroundStyle(.white).lineLimit(1)
                    Text(summary(album.tracks)).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(height: 98)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.13), lineWidth: 1) }
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title: title)
            content()
        }
    }
}
