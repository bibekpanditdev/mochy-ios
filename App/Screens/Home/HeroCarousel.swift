import SwiftUI

struct HeroCarousel: View {
    let items: [HomeFeed.Hero]
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts across many repeats of the items, so the carousel never has to jump back to the first.
    @State private var place: Int?
    @State private var touching = false

    private var count: Int { max(items.count, 1) }
    private var index: Int { (place ?? 0) % count }
    private var height: CGFloat { screen.size.height * 0.6 }
    private var moves: Bool {
        items.count > 1 && !touching && !reduceMotion && router.tab == .home && !player.expanded && player.active && router.path(.home).wrappedValue.isEmpty
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<(items.count > 1 ? count * 100 : 1), id: \.self) { i in
                    page(items[i % count]).frame(width: screen.size.width, height: height)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $place)
        .scrollIndicators(.hidden)
        .frame(height: height)
        .overlay(alignment: .bottomLeading) { dots }
        .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in touching = true }.onEnded { _ in touching = false })
        .onAppear { if place == nil, items.count > 1 { place = count * 50 } }
        .task(id: "\(place ?? 0)|\(moves)") {
            guard moves else { return }
            try? await Task.sleep(for: .seconds(5.5))
            guard !Task.isCancelled else { return }
            withAnimation(.timingCurve(0.32, 0, 0.15, 1, duration: 1.15)) { place = (place ?? 0) + 1 }
        }
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(items.indices, id: \.self) { i in
                Capsule().fill(.white.opacity(i == index ? 0.9 : 0.3)).frame(width: i == index ? 16 : 5, height: 5)
            }
        }
        .animation(Motion.tabs, value: index)
        .padding(.leading, Theme.homeInset).padding(.bottom, 34)
        .opacity(items.count > 1 ? 1 : 0)
        .accessibilityHidden(true)
    }

    private func page(_ item: HomeFeed.Hero) -> some View {
        let playing = player.isPlaying && player.queue.title == item.title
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
                    Text(item.label).type(14, .semibold, em: -0.04).foregroundStyle(.white.opacity(0.69)).lineLimit(1)
                    Text(item.title).type(24, .bold, em: -0.06).foregroundStyle(.white).lineLimit(2)
                        .padding(.bottom, 11)
                    PlayPill(playing: playing) {
                        if player.queue.title == item.title, player.current != nil { player.toggle() } else { player.play(item.tracks, title: item.title) }
                    }
                }
                .padding(.horizontal, Theme.homeInset)
                .padding(.bottom, 64)
            }
    }
}
