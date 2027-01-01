import SwiftUI

struct HeroCarousel: View {
    let items: [HomeFeed.Hero]
    let dial: [DialItem]
    /// What Random plays picks from.
    let pool: [Track]
    let summon: () -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts across many repeats of the items, so the carousel never has to jump back to the first.
    @State private var place: Int?
    @State private var touching = false
    @State private var reel = Reel()

    /// `-stillHome YES` keeps the cards where they are, for the screen tests.
    private static let still = UserDefaults.standard.bool(forKey: "stillHome")

    private var count: Int { max(items.count, 1) }
    private var height: CGFloat { screen.size.height * 0.6 }
    private var moves: Bool {
        items.count > 1 && !touching && !reduceMotion && !Self.still && visible && !(front?.kind == .random && reel.phase != .idle)
    }
    private var visible: Bool { router.tab == .home && !player.expanded && player.active && !router.account && router.path(.home).wrappedValue.isEmpty }
    private var front: HomeFeed.Hero? { items.isEmpty ? nil : items[(place ?? 0) % count] }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<(items.count > 1 ? count * 100 : 1), id: \.self) { i in
                    card(items[i % count], inFront: i == (place ?? 0)).frame(width: screen.size.width, height: height)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $place)
        .scrollIndicators(.hidden)
        // No swiping off a reel that is still spinning.
        .scrollDisabled(reel.phase == .rolling)
        .frame(height: height)
        .onChange(of: pool.count, initial: true) { reel.fill(from: pool) }
        .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in touching = true }.onEnded { _ in touching = false })
        .onAppear { if place == nil, items.count > 1 { place = count * 50 } }
        .task(id: "\(place ?? 0)|\(moves)") {
            guard moves else { return }
            try? await Task.sleep(for: .seconds(front?.kind == .random ? 11 : 5.5))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.32, 0, 0.15, 1, duration: 1.15)) { place = (place ?? 0) + 1 }
        }
    }

    @ViewBuilder private func card(_ item: HomeFeed.Hero, inFront: Bool) -> some View {
        switch item.kind {
        case .pick, .resume: page(item)
        case .speedDial: dialPage
        case .random: randomPage(moving: inFront && visible && !reduceMotion)
        }
    }

    private var dialPage: some View {
        SpeedDialWall(items: dial)
            .contentShape(Rectangle())
            .onTapGesture(perform: summon)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 11) {
                    Text("Summon\nspeed dial").type(36, .bold, em: -0.06).foregroundStyle(.white).allowsHitTesting(false)
                    LightPill(title: "Summon", arrow: true, action: summon).accessibilityIdentifier("summon")
                }
                .padding(.horizontal, Theme.homeInset)
                .padding(.bottom, 64)
            }
    }

    private func randomPage(moving: Bool) -> some View {
        let rolling = reel.phase == .rolling
        let result = rolling ? nil : reel.result
        let playing = player.isPlaying && result != nil && player.current?.id == result?.id
        return RandomPlays(reel: reel, moving: moving, roll: roll)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(result == nil ? "Gacha here!" : playing ? "Now playing" : "You got")
                        .type(14, .semibold, em: -0.04).foregroundStyle(.white.opacity(0.69))
                    Text(result.map { "\($0.title) - \($0.artist)" } ?? "Random plays")
                        .type(24, .bold, em: -0.06).foregroundStyle(.white).lineLimit(2)
                        .padding(.bottom, 11)
                    DiePill(title: rolling ? "rolling!!" : "roll!!", spinning: rolling, action: roll).accessibilityIdentifier("roll")
                }
                .padding(.horizontal, Theme.homeInset)
                .padding(.bottom, 64)
            }
    }

    private func roll() {
        reel.roll(quick: reduceMotion) { song in
            player.playSong(song, title: "Random plays")
        }
    }

    private func page(_ item: HomeFeed.Hero) -> some View {
        let mine = (item.kind == .resume || item.tracks.count == 1) ? player.current?.id == item.tracks.first?.id : player.queue.title == item.title && player.current != nil
        let playing = player.isPlaying && mine
        return CoverImage(item.cover, large: true)
            .frame(width: screen.size.width, height: height)
            .overlay {
                // Mochy's soft band under the text.
                CoverImage(item.cover).blur(radius: 30, opaque: true)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 0.8)], startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .black.opacity(0.2), location: 0.3),
                                       .init(color: .black.opacity(0.36), location: 0.6), .init(color: .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { if let route = item.route { router.open(route) } }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(playing ? "Now playing" : item.label).foregroundStyle(.white.opacity(0.69))
                        if let seed = item.seed, !playing {
                            CoverImage(seed.cover).frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 5))
                            Text(seed.title).foregroundStyle(.white.opacity(0.88))
                        }
                    }
                    .type(14, .semibold, em: -0.04)
                    .lineLimit(1)
                    Text(item.title).type(24, .bold, em: -0.06).foregroundStyle(.white).lineLimit(2)
                        .padding(.bottom, 11)
                    PlayPill(playing: playing) {
                        if mine {
                            player.toggle()
                        } else if item.kind == .pick, item.tracks.count == 1, let song = item.tracks.first {
                            player.playSong(song, title: item.title)
                        } else {
                            player.play(item.tracks, title: item.kind == .resume ? "Recently Played" : item.title)
                        }
                    }
                }
                .padding(.horizontal, Theme.homeInset)
                .padding(.bottom, 64)
            }
    }
}
