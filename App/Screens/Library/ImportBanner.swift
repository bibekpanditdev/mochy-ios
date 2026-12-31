import SwiftUI

/// The apps music can come from. Their logos are trademarks, so each gets its colour and a plain icon.
struct MusicService: Identifiable {
    var id: String { name }
    let name: String, detail: String, icon: String
    let color: UInt32

    static let all = [MusicService(name: "Spotify", detail: "Liked Songs and playlists", icon: "graphic_eq", color: 0x1ED760),
                      MusicService(name: "YouTube", detail: "Liked music and playlists", icon: "play", color: 0xFF0000),
                      MusicService(name: "Apple Music", detail: "Library playlists and Favorite Songs", icon: "music_note", color: 0xFA3452),
                      MusicService(name: "Tidal", detail: "My Tracks and your playlists", icon: "album", color: 0x000000)]
    /// Lists from a .csv that named no app.
    static let other = MusicService(name: "From .csv", detail: "", icon: "link", color: 0x6C5CF0)

    func tile(_ size: CGFloat) -> some View {
        Ic(icon, size * 0.5).foregroundStyle(.white).frame(width: size, height: size)
            .background(Color(hex: color), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// "Import your music here!", or how far a running import is. Source: LibraryImport.kt.
struct ImportBanner: View {
    var dismiss: (() -> Void)?
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var still
    private let job = PlaylistImport.shared

    var body: some View {
        Button { Haptic.tap(); router.open(.setting(.imports)) } label: {
            VStack(alignment: .leading, spacing: 20) {
                if job.running { progress } else {
                    marquee
                    Text("Import your music here!").type(21, .bold, em: -0.02).padding(.horizontal, 22)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 22)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressBounce(scale: 0.985))
        .accessibilityIdentifier("import-banner")
        .overlay(alignment: .topTrailing) {
            if let dismiss, !job.running {
                Button { Haptic.tap(); dismiss() } label: {
                    Ic("close", 16).foregroundStyle(.white).frame(width: 28, height: 28).background(.black.opacity(0.55), in: Circle()).padding(10).contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
            }
        }
        .animation(Motion.fade, value: job.running)
        .padding(.horizontal, Theme.pageInset)
    }

    private var marquee: some View {
        let step: CGFloat = 70, lap = step * CGFloat(MusicService.all.count)
        return TimelineView(.animation(paused: still || router.tab != .library)) { now in
            let turn = now.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10.4) / 10.4
            HStack(spacing: 14) {
                ForEach(0..<12, id: \.self) { i in MusicService.all[[0, 2, 3, 1][i % 4]].tile(56) }
            }
            .fixedSize()
            .offset(x: still ? 22 : -lap * CGFloat(turn))
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 56, maxHeight: 56, alignment: .leading)
        .clipped()
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Adding \(job.done) of \(job.total) tracks").type(17, .bold, em: -0.03)
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.15)).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: geo.size.width * CGFloat(job.done) / CGFloat(max(job.total, 1))) }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 22)
    }
}

/// Songs or playlists that came from one app.
struct ImportedPage: View {
    let service: String
    let lists: Bool
    @Environment(Library.self) private var library

    var body: some View {
        let playlists = PlaylistImport.playlists(from: service, in: library)
        PlainPage(title: lists ? "Playlists" : service) {
            Text(lists ? "Playlists imported from \(service)." : "Songs imported from \(service).").type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                .padding(.horizontal, Theme.pageInset).padding(.bottom, 18)
            if lists {
                LazyVStack(spacing: 10) {
                    ForEach(playlists) { list in
                        LinkRow(title: list.name, subtitle: summary(library.tracks(in: list)), route: .playlist(list.id)) { PlaylistCover(playlist: list) }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
            } else {
                TrackList(tracks: PlaylistImport.songs(from: service, in: library), title: "Imported from \(service)")
            }
        }
    }
}
