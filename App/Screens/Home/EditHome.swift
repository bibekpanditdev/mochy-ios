import SwiftUI

/// The rows of Home below the big cards. The names are stored, so they must not change.
enum HomePart: String, CaseIterable, Identifiable {
    case recent, pinned, mostPlayed, added, artists, playlists, forgotten, videos, discover, trending, popular, genre, month
    var id: String { rawValue }

    var title: String {
        switch self {
        case .recent: "Recently Played"
        case .pinned: "Pinned"
        case .mostPlayed: "Most played songs"
        case .added: "Recently added"
        case .artists: "Artists"
        case .playlists: "Your playlists"
        case .forgotten: "Don't forget these songs"
        case .videos: "Music videos"
        case .discover: "Try something new"
        case .trending: "Trending now"
        case .popular: "Popular playlists"
        case .genre: "More of your favourite genre"
        case .month: "Best of the month"
        }
    }

    var icon: String {
        switch self {
        case .recent: "clock.arrow.circlepath"
        case .pinned: "pin"
        case .mostPlayed: "star"
        case .added: "plus.square.on.square"
        case .artists: "person"
        case .playlists: "music.note.list"
        case .forgotten: "heart"
        case .videos: "play.rectangle"
        case .discover: "safari"
        case .trending: "chart.line.uptrend.xyaxis"
        case .popular: "sparkles"
        case .genre: "guitars"
        case .month: "calendar"
        }
    }
}

/// Which rows Home shows, and in what order. Stored as a list of names, hidden ones with a minus in front.
struct HomeOrder: RawRepresentable, Equatable {
    static let key = "homeOrder"
    var shown = HomePart.allCases
    var hidden: [HomePart] = []

    init() {}

    init(rawValue: String) {
        let names = rawValue.split(separator: ",").map(String.init)
        let off = names.filter { $0.hasPrefix("-") }.compactMap { HomePart(rawValue: String($0.dropFirst())) }
        let on = names.compactMap { HomePart(rawValue: $0) }
        hidden = off
        // Rows that came with a newer version go to the end.
        shown = on + HomePart.allCases.filter { !on.contains($0) && !off.contains($0) }
    }

    var rawValue: String { (shown.map(\.rawValue) + hidden.map { "-" + $0.rawValue }).joined(separator: ",") }

    mutating func hide(_ part: HomePart) {
        shown.removeAll { $0 == part }
        hidden.append(part)
    }

    mutating func restore(_ part: HomePart) {
        hidden.removeAll { $0 == part }
        shown.append(part)
    }
}

/// Reorders and hides Home's rows. Source: EditHomeSheet.kt.
struct EditHomeSheet: View {
    @AppStorage(HomeOrder.key) private var order = HomeOrder()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Edit home").type(24, .bold, em: -0.03).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Text("Drag to reorder, swipe left to remove").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if order != HomeOrder() {
                    Button { change { $0 = HomeOrder() } } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.counterclockwise").font(.system(size: 12, weight: .bold))
                            Text("Reset").type(13, .semibold, em: -0.02)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13).frame(height: 34)
                        .background(.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(PressBounce())
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            List {
                ForEach(order.shown) { part in
                    row(part, "minus", "Remove \(part.title)") { $0.hide(part) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { change { $0.hide(part) } } label: { Label("Remove", systemImage: "trash") }
                                .tint(Color(hex: 0xD9383A))
                        }
                }
                .onMove { from, to in order.shown.move(fromOffsets: from, toOffset: to) }
                if !order.hidden.isEmpty {
                    Text("Add back").type(13, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.52))
                        .padding(.top, 10)
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    ForEach(order.hidden) { part in
                        row(part, "plus", "Add \(part.title) back") { $0.restore(part) }
                            .swipeActions(edge: .leading) {
                                Button { change { $0.restore(part) } } label: { Label("Add back", systemImage: "plus") }
                                    .tint(Color(hex: 0x2E9E5B))
                            }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .padding(.top, 30)
        .presentationDetents([.fraction(0.85)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .presentationBackground(Color(hex: 0x0A0A0A))
    }

    private func change(_ edit: (inout HomeOrder) -> Void) {
        Haptic.tick()
        withAnimation(Motion.bars) { edit(&order) }
    }

    private func row(_ part: HomePart, _ icon: String, _ label: String, edit: @escaping (inout HomeOrder) -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: part.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                .frame(width: 36, height: 36).background(.white.opacity(0.08), in: Circle())
            Text(part.title).type(15, .semibold, em: -0.03).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 0)
            Button { change(edit) } label: {
                Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                    .frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressBounce())
            .accessibilityLabel(label)
            if icon == "minus" {
                Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                    .frame(width: 30).accessibilityHidden(true)
            }
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6)
        .background(Theme.tileHigh, in: RoundedRectangle(cornerRadius: 18))
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
