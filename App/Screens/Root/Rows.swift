import SwiftUI

/// One song in a list. Sizes differ between Home, the playlist pages and search results.
struct TrackRow: View {
    enum Style {
        case home, page, result
        var cover: CGFloat { self == .home ? 54 : self == .page ? 39 : 46 }
        var corner: CGFloat { self == .home ? 14 : self == .page ? 5 : 6 }
        var title: CGFloat { self == .page ? 14 : 15 }
        var gap: CGFloat { self == .home ? 13 : 11 }
    }

    let track: Track
    var style = Style.home
    var rank: Int?
    var playlist: Playlist?
    /// Off in rows that already scroll sideways.
    var swipes = true
    let play: () -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        if swipes { row.modifier(SongSwipe(track: track)) } else { row }
    }

    private var row: some View {
        let current = player.current?.id == track.id
        return HStack(spacing: 0) {
            Button {
                // Letting go after a long press must not start the song.
                guard router.menu == nil else { return }
                Haptic.tap()
                current ? player.toggle() : play()
            } label: {
                HStack(spacing: style.gap) {
                    if let rank {
                        Text("\(rank)").type(22, .bold, em: -0.06).foregroundStyle(.white.opacity(0.5))
                            .frame(width: 26, alignment: .leading)
                    }
                    CoverImage(track.cover)
                        .overlay { if current { PlayingBars(playing: player.isPlaying) } }
                        .frame(width: style.cover, height: style.cover)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner(style.corner)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).type(style.title, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.94)).lineLimit(1)
                        HStack(spacing: 4) {
                            if track.source == .youtube {
                                Image(systemName: "play.rectangle.fill").font(.system(size: 10)).accessibilityLabel("YouTube")
                            }
                            Text(style == .home || track.duration <= 0 ? track.artist : "\(track.artist) • \(track.duration.clock)")
                                .type(12, .medium, em: -0.02).lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress(corner: 18, spill: 5))
            .accessibilityAddTraits(current ? .isSelected : [])
            .accessibilityIdentifier("track-\(track.id)")
            Button { showMenu() } label: {
                Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(style == .home ? 0.14 : 0), in: Circle())
                    .frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressBounce(scale: 0.85))
            .accessibilityLabel("More for \(track.title)")
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in showMenu() })
    }

    private func showMenu() {
        Haptic.tap()
        router.menu = MenuTarget(track: track, playlist: playlist)
    }
}

/// A cover with two lines under it.
struct CoverCard<Art: View>: View {
    let title: String
    let subtitle: String
    var size: CGFloat = 137
    var round = false
    let action: () -> Void
    @ViewBuilder let cover: Art
    @Environment(Router.self) private var router
    @State private var id = UUID()

    var body: some View {
        let corner = round ? size / 2 : Theme.cardCorner
        Button { router.tap(id, action) } label: {
            VStack(alignment: round ? .center : .leading, spacing: 0) {
                cover
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: corner))
                    .grows(id, corner: corner)
                    .padding(.bottom, 8)
                Text(title).type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            }
            .frame(width: size)
        }
        .buttonStyle(RowPress(corner: 31, spill: 7))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A sideways shelf that starts at Home's inset and runs off the screen.
struct Shelf<Content: View>: View {
    var inset: CGFloat = Theme.homeInset
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Theme.cardSpacing) { content }
                .padding(.vertical, 8)
        }
        .contentMargins(.horizontal, inset, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .padding(.vertical, -8)
    }
}

/// Songs in columns of three that snap sideways.
struct TrackGrid: View {
    let tracks: [Track]
    var ranked = false
    let title: String
    /// When true (Home discovery/quick-picks/trending grids), tapping a song starts related radio around it instead of queuing unrelated neighbors.
    var standaloneRadio = false
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen

    var body: some View {
        let rows = min(tracks.count, 3)
        ScrollView(.horizontal) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(54), spacing: 12), count: rows), spacing: 39) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                    TrackRow(track: track, rank: ranked ? i + 1 : nil, swipes: false) {
                        if standaloneRadio { player.playSong(track) } else { player.play(tracks, at: i, title: title) }
                    }
                        .frame(width: screen.size.width - 100)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, Theme.homeInset, for: .scrollContent)
        .scrollIndicators(.hidden)
        .frame(height: CGFloat(rows) * 54 + CGFloat(max(rows - 1, 0)) * 12)
    }
}

/// Counts as one line under a title: "12 songs · 48m".
func summary(_ tracks: [Track]) -> String {
    let minutes = Int((tracks.reduce(0) { $0 + $1.duration } / 60).rounded())
    let songs = tracks.count == 1 ? "1 song" : "\(tracks.count) songs"
    guard minutes > 0 else { return songs }
    return minutes >= 60 ? "\(songs) · \(minutes / 60)h \(minutes % 60)m" : "\(songs) · \(minutes)m"
}
