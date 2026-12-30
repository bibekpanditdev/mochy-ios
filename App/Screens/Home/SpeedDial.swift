import SwiftUI

/// One tile of the speed dial: a song that plays, or a playlist that opens.
struct DialItem: Identifiable, Hashable {
    let id: String
    let title: String
    let cover: Cover
    var song: Track?
    var playlist: Playlist?

    init(_ song: Track) {
        id = song.id; title = song.title; cover = song.cover; self.song = song
    }

    init(_ playlist: Playlist, cover: Cover) {
        id = playlist.id.uuidString; title = playlist.name; self.cover = cover; self.playlist = playlist
    }
}

/// The carousel card: a tilted wall of the speed dial's covers. Numbers: SpeedDialHero.kt.
struct SpeedDialWall: View {
    let items: [DialItem]

    var body: some View {
        GeometryReader { geo in
            let tile = geo.size.width * 0.44, gap = geo.size.width * 0.05
            VStack(spacing: gap) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<4, id: \.self) { column in
                            // One step further per row, so the same cover never stacks.
                            CoverImage(items[(row * 4 + column + row) % items.count].cover)
                                .frame(width: tile, height: tile)
                                .clipShape(RoundedRectangle(cornerRadius: tile * 0.14))
                        }
                    }
                }
            }
            .fixedSize()
            .rotationEffect(.degrees(-17))
            .position(x: geo.size.width * 0.56, y: geo.size.height * 0.36)
        }
        .background { if let first = items.first { CoverImage(first.cover).blur(radius: 50, opaque: true).overlay(.black.opacity(0.45)) } }
        .overlay {
            LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.2), location: 0.3),
                                   .init(color: .black.opacity(0.36), location: 0.6), .init(color: .black, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 6) { chevron; chevron }
                .foregroundStyle(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                .padding(.bottom, 92).offset(x: 4)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private var chevron: some View { Image(systemName: "chevron.right").font(.system(size: 44, weight: .black)) }
}

/// Nine tiles a page, and a button that picks one at random. Numbers: SpeedDialSheet.kt.
struct SpeedDialSheet: View {
    let items: [DialItem]
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.dismiss) private var dismiss
    @AppStorage("profileName") private var name = ""
    @State private var page: Int?
    @State private var picked: String?
    @State private var picking = false

    private var width: CGFloat { screen.size.width - 48 }
    private var pages: [[DialItem]] { stride(from: 0, to: items.count, by: 9).map { Array(items[$0..<min($0 + 9, items.count)]) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Avatar(size: 52).padding(.bottom, 12)
                    Text(name.isEmpty ? "Your" : "\(name)’s").type(34, .bold, em: -0.06).lineLimit(1).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text("Speed Dial").type(16, .bold, em: -0.06).foregroundStyle(.white.opacity(0.69))
                }
                Spacer()
                if items.contains(where: { $0.song != nil }) {
                    DiePill(title: picking ? "Picking…" : "Random", spinning: picking, action: pick).accessibilityIdentifier("dial-random")
                }
            }
            .padding(.horizontal, 24)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { _, tiles in grid(tiles) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .contentMargins(.horizontal, 24, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollDisabled(picking)
            .frame(height: width)
        }
        .padding(.top, 30)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(width + 230)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .presentationBackground(Color(hex: 0x0A0A0A))
        .interactiveDismissDisabled(picking)
    }

    private func grid(_ tiles: [DialItem]) -> some View {
        let side = (width - 28 - 20) / 3
        return VStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { column in
                        let place = row * 3 + column
                        if place < tiles.count {
                            tile(tiles[place], side)
                        } else {
                            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.04)).frame(width: side, height: side)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 26))
    }

    private func tile(_ item: DialItem, _ side: CGFloat) -> some View {
        let current = item.id == player.current?.id
        return Button { Haptic.tap(); open(item) } label: {
            CoverImage(item.cover)
                .overlay { if current { PlayingBars(playing: player.isPlaying) } }
                .overlay { LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    HStack(alignment: .bottom, spacing: 2) {
                        Text(item.title).type(12, .semibold, em: -0.02).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if item.playlist != nil { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)) }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 7)
                }
                .overlay(alignment: .topTrailing) {
                    if item.playlist?.pinned == true {
                        Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 20, height: 20).background(.black.opacity(0.45), in: Circle()).padding(6)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(PressBounce(scale: 0.94))
        .opacity(picked == nil || picked == item.id ? 1 : 0.35)
        .scaleEffect(picked == item.id && !picking ? 1.08 : 1)
        .animation(Motion.spring(0.4, 380), value: picking)
        .disabled(picking)
        .accessibilityLabel(item.title)
    }

    private func open(_ item: DialItem) {
        dismiss()
        if let playlist = item.playlist { return router.open(.playlist(playlist.id)) }
        let songs = items.compactMap(\.song)
        if let song = item.song { player.play(songs, at: songs.firstIndex(of: song) ?? 0, title: "Speed Dial") }
    }

    /// The highlight hops round the page, slowing down, and settles on the pick.
    private func pick() {
        guard !picking, let winner = items.filter({ $0.song != nil }).randomElement(),
              let place = items.firstIndex(of: winner) else { return }
        picking = true
        Task {
            withAnimation(Motion.sheet) { page = place / 9 }
            try? await Task.sleep(for: .milliseconds(300))
            for hop in 0..<9 {
                picked = pages[place / 9].filter { $0.id != picked }.randomElement()?.id ?? winner.id
                Haptic.tick()
                try? await Task.sleep(for: .milliseconds(45 + hop * 20))
            }
            picked = winner.id
            picking = false
            Haptic.tap()
            try? await Task.sleep(for: .milliseconds(450))
            open(winner)
        }
    }
}

/// What the picture in the corner opens.
struct AccountPopup: View {
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @AppStorage("profileName") private var name = ""

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.5).contentShape(Rectangle()).onTapGesture(perform: close)
                .accessibilityLabel("Close").accessibilityAddTraits(.isButton)
            VStack(spacing: 8) {
                VStack(spacing: 0) {
                    Avatar(size: 68).overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                    Text(name.isEmpty ? "You" : name).type(20, .bold).foregroundStyle(.white).lineLimit(1).padding(.top, 14).padding(.horizontal, 12)
                    Button { go(nil) } label: {
                        Text("Mochy page").type(13, .semibold, em: -0.03).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(.white.opacity(0.13), in: Capsule())
                    }
                    .buttonStyle(PressBounce())
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background { DotGrid() }
                .background(Theme.tileHigh)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                row("square.grid.2x2.fill", "Edit home") {
                    close()
                    router.tab = .home
                    router.paths[.home] = []
                    router.editingHome = true
                }
                row("gearshape.fill", "Settings") { go(.preferences) }
                row("info", "About") { go(.about) }
            }
            .padding(10)
            .frame(width: 251)
            .background(Theme.profileCard, in: RoundedRectangle(cornerRadius: 32))
            .overlay { RoundedRectangle(cornerRadius: 32).strokeBorder(.white.opacity(0.06), lineWidth: 1) }
            .padding(.trailing, 24)
            .padding(.top, screen.top + 6)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    private func row(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 23, height: 23).background(.white, in: Circle())
                Text(title).type(15, .semibold, em: -0.04).foregroundStyle(.white)
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(Theme.tileHigh, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .accessibilityIdentifier("account-\(title)")
    }

    private func close() { withAnimation(Motion.spring(0.8, 420)) { router.account = false } }

    private func go(_ route: Route?) {
        close()
        router.tab = .settings
        router.paths[.settings] = route.map { [$0] } ?? []
    }
}
