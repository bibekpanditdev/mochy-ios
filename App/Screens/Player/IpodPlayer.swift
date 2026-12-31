import SwiftUI

private enum IpodPage: Hashable {
    case main, music, now, flow, playlists, artists, albums, songs, liked, playlist(UUID), artist(String), album(String)
}

private struct IpodRow {
    let title: String
    var detail: String?
    var cover: Cover?
    /// Another list follows, so the line ends in an arrow.
    var opens = true
    let pick: () -> Void
}

/// Mochy's iPod: a click wheel, and a small screen that browses the library. Sources: ui/player/ipod/*.
struct IpodPlayer: View {
    let track: Track
    let visible: Bool
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.screen) private var screen
    @State private var stack: [IpodPage] = [.main, .now]
    @State private var chosen: [IpodPage: Int] = [:]
    @State private var forward = true
    /// Shown instead of the time for a moment after the wheel has turned.
    @State private var volume: Double?
    @State private var hideVolume: Task<Void, Never>?
    @State private var phone = PhoneVolume()

    private var page: IpodPage { stack.last ?? .main }

    var body: some View {
        let w: CGFloat = screen.size.width, h: CGFloat = screen.size.height, unit: CGFloat = w / 572
        let glass = CGRect(x: 43 * unit, y: screen.top + w * 0.155, width: 486 * unit, height: 367 * unit)
        let room: CGFloat = h - screen.bottom - glass.maxY
        let wheel: CGFloat = min(375 * unit, room * 0.84), rim: CGFloat = 6 * unit
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: 0xE9E9E9), Color(hex: 0xD9D9D9)], startPoint: .top, endPoint: .bottom)
            Button { player.expanded = false } label: {
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: w * 0.0367, y: w * 0.026))
                    path.addLine(to: CGPoint(x: w * 0.0734, y: 0))
                }
                .stroke(Color(hex: 0x555555), style: StrokeStyle(lineWidth: w * 0.0075, lineCap: .round, lineJoin: .round))
                .frame(width: w * 0.0734, height: w * 0.026)
                .frame(width: 64, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("Close player")
            .position(x: w / 2, y: screen.top + w * 0.064)
            display(width: glass.width - 2 * rim, height: glass.height - 2 * rim)
                .clipShape(RoundedRectangle(cornerRadius: glass.width * 0.036))
                .padding(rim)
                .background(Color(hex: 0x8A8A8A), in: RoundedRectangle(cornerRadius: glass.width * 0.045))
                .offset(x: glass.minX, y: glass.minY)
            ClickWheel(size: wheel, turn: turn, press: press, hold: hold)
                .position(x: w / 2, y: glass.maxY + room * 0.548)
            SystemVolume(control: phone).frame(width: 1, height: 1).opacity(0.011).allowsHitTesting(false).accessibilityHidden(true)
        }
        .frame(width: w, height: h)
        .environment(\.colorScheme, .light)
    }

    // MARK: Screen

    private func display(width: CGFloat, height: CGFloat) -> some View {
        let u = width / 474, body = height - 28 * u
        return VStack(spacing: 0) {
            header(u)
            ZStack {
                content(page, u, CGSize(width: width, height: body))
                    .frame(width: width, height: body)
                    .background(.white)
                    .id(page)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading), removal: .move(edge: forward ? .leading : .trailing)))
            }
            .frame(width: width, height: body).clipped()
        }
        .frame(width: width, height: height)
        .background(.white)
        .foregroundStyle(.black)
    }

    private func header(_ u: CGFloat) -> some View {
        HStack(spacing: 8 * u) {
            Text(name(page)).type(17 * u, .bold, em: -0.02).lineLimit(1)
            Spacer()
            Image(systemName: player.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 12 * u)).foregroundStyle(Color(hex: 0x3E87DB))
            Battery().frame(width: 28 * u, height: 13 * u)
        }
        .padding(.horizontal, 10 * u)
        .frame(height: 28 * u)
        .background(LinearGradient(colors: [Color(hex: 0xFDFDFD), Color(hex: 0xE2E4E6), Color(hex: 0xA9AEB3)], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Color(hex: 0x8C8C8C).frame(height: 1) }
    }

    @ViewBuilder private func content(_ page: IpodPage, _ u: CGFloat, _ size: CGSize) -> some View {
        switch page {
        case .now: nowPlaying(u, size)
        case .flow: CoverFlow(albums: shelf, at: chosen[.flow] ?? 0, u: u)
        case .main, .music:
            HStack(spacing: 0) {
                list(page, u, CGSize(width: size.width / 2, height: size.height))
                CoverImage(track.cover, large: true).frame(width: size.width / 2, height: size.height).clipped()
            }
        default: list(page, u, size)
        }
    }

    private func list(_ page: IpodPage, _ u: CGFloat, _ size: CGSize) -> some View {
        let rows = rows(page), covers = rows.contains { $0.cover != nil }
        let line: CGFloat = (covers ? 66 : 46.6) * u
        let count: Int = max(Int((size.height / line).rounded()), 3), at: Int = chosen[page] ?? 0
        let height: CGFloat = size.height / CGFloat(count)
        // The chosen line is always on the screen, the list moves only when it has to.
        let first = min(max(at - count + 1, 0), max(rows.count - count, 0))
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()).dropFirst(first).prefix(count), id: \.offset) { i, row in
                    HStack(spacing: 10 * u) {
                        if let cover = row.cover { CoverImage(cover).frame(width: height - 8 * u, height: height - 8 * u) }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(row.title).type(20 * u, .bold, em: -0.02).lineLimit(1)
                            if let detail = row.detail { Text(detail).type(15 * u, .medium, em: -0.02).opacity(0.7).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                        if row.opens { Image(systemName: "chevron.right").font(.system(size: 14 * u, weight: .bold)).opacity(i == at ? 1 : 0.4) }
                    }
                    .padding(.horizontal, 12 * u)
                    .frame(height: height)
                    .foregroundStyle(i == at ? .white : .black)
                    .background { if i == at { LinearGradient(colors: [Color(hex: 0x3CB8FF), Color(hex: 0x347AB5)], startPoint: .top, endPoint: .bottom) } }
                    .contentShape(Rectangle())
                    .onTapGesture { chosen[page] = i; row.pick() }
                    .accessibilityAddTraits(.isButton)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            if rows.count > count {
                let bar: CGFloat = max(size.height * CGFloat(count) / CGFloat(rows.count), 16 * u)
                let way: CGFloat = CGFloat(first) / CGFloat(rows.count - count)
                Capsule().fill(Color(hex: 0x3E87DB)).frame(width: 7 * u, height: bar).offset(x: -2 * u, y: (size.height - bar) * way)
            }
            if rows.isEmpty { Text("Nothing here yet").type(18 * u, .semibold).foregroundStyle(Color(hex: 0x6F6F6F)).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }

    private func nowPlaying(_ u: CGFloat, _ size: CGSize) -> some View {
        let side: CGFloat = 205 * u, top: CGFloat = max((size.height - 45 * u - side) / 2, 20 * u)
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                CoverImage(track.cover, large: true).frame(width: side, height: side)
                CoverImage(track.cover).frame(width: side, height: side).scaleEffect(y: -1)
                    .mask(alignment: .top) { LinearGradient(colors: [.black.opacity(0.17), .clear], startPoint: .top, endPoint: .bottom).frame(height: side * 0.3) }
                    .frame(height: side * 0.3, alignment: .top)
            }
            .rotation3DEffect(.degrees(30), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
            .offset(x: 28 * u, y: top)
            VStack(alignment: .leading, spacing: u) {
                Text(track.title).type(20 * u, .bold, em: -0.02).lineLimit(2)
                Group {
                    Text(track.artist)
                    if !track.album.isEmpty { Text(track.album) }
                }
                .type(16.5 * u, .semibold, em: -0.02).foregroundStyle(Color(hex: 0x6F6F6F)).lineLimit(1)
            }
            .frame(width: 208 * u, height: side, alignment: .leading)
            .offset(x: 252 * u, y: top)
            Group {
                if let volume { bar(u, volume, left: Image(systemName: "speaker.fill"), right: Image(systemName: "speaker.wave.3.fill")) } else {
                    bar(u, Double(player.played), left: Text(player.time.clock), right: Text("-" + max(player.duration - player.time, 0).clock))
                }
            }
            .frame(width: size.width, height: 30 * u)
            .offset(y: size.height - 45 * u)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func bar(_ u: CGFloat, _ part: Double, left: some View, right: some View) -> some View {
        let done: CGFloat = 268 * u * CGFloat(min(max(part, 0), 1))
        return HStack(spacing: 0) {
            left.frame(width: 96 * u, alignment: .center)
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(hex: 0xEDEDED))
                Rectangle().fill(LinearGradient(colors: [Color(hex: 0x9FCBF4), Color(hex: 0x5A9EE6), Color(hex: 0x3E87DB), Color(hex: 0x7DC0FA)], startPoint: .top, endPoint: .bottom))
                    .frame(width: done)
            }
            .overlay { Rectangle().strokeBorder(Color(hex: 0x8C8C8C), lineWidth: 0.7) }
            .frame(width: 268 * u, height: 24 * u)
            right.frame(maxWidth: .infinity, alignment: .center)
        }
        .type(17 * u, .bold, em: 0).monospacedDigit()
    }

    // MARK: Lists

    /// Cover Flow shows albums, or single songs while no song names its album.
    private var shelf: [Album] {
        let albums = library.albums
        return albums.isEmpty ? library.kept.map { Album(id: $0.id, title: $0.title, artist: $0.artist, tracks: [$0]) } : albums
    }

    private func name(_ page: IpodPage) -> String {
        switch page {
        case .main: "Mochy"
        case .music: "Music"
        case .now: "Now Playing"
        case .flow: "Cover Flow"
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .liked: "Liked songs"
        case .playlist(let id): library.playlist(id)?.name ?? "Playlist"
        case .artist(let name): name
        case .album(let id): shelf.first { $0.id == id }?.title ?? "Album"
        }
    }

    private func rows(_ page: IpodPage) -> [IpodRow] {
        switch page {
        case .main: [open("Cover Flow", .flow), open("Music", .music), open("Now Playing", .now)]
        case .music:
            [open("Playlists", .playlists), open("Artists", .artists), open("Albums", .albums), open("Songs", .songs), open("Liked songs", .liked),
             IpodRow(title: "Shuffle songs", opens: false) { player.shufflePlay(library.kept, title: "Songs"); push(.now) }, open("Cover Flow", .flow)]
        case .playlists: library.playlists.map { open($0.name, .playlist($0.id)) }
        case .artists: library.artists.map { open($0.name, .artist($0.name)) }
        case .albums: library.albums.map { open($0.title, .album($0.id), detail: $0.artist, cover: $0.cover) }
        case .songs: songs(library.kept, "Songs")
        case .liked: songs(library.liked, "Liked songs")
        case .playlist(let id): library.playlist(id).map { songs(library.tracks(in: $0), $0.name) } ?? []
        case .artist(let name): songs(library.artists.first { $0.name == name }?.tracks ?? [], name)
        case .album(let id): shelf.first { $0.id == id }.map { songs($0.tracks, $0.title) } ?? []
        case .now, .flow: []
        }
    }

    private func open(_ title: String, _ page: IpodPage, detail: String? = nil, cover: Cover? = nil) -> IpodRow {
        IpodRow(title: title, detail: detail, cover: cover) { push(page) }
    }

    private func songs(_ tracks: [Track], _ title: String) -> [IpodRow] {
        tracks.enumerated().map { i, track in
            IpodRow(title: track.title, detail: track.artist, opens: false) { player.play(tracks, at: i, title: title); push(.now) }
        }
    }

    // MARK: Wheel

    private func push(_ page: IpodPage) {
        guard page != self.page else { return }
        forward = true
        withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.3)) { stack.append(page) }
    }

    private func back(all: Bool = false) {
        guard stack.count > 1 else { return }
        forward = false
        withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.3)) { stack = all ? [.main] : Array(stack.dropLast()) }
    }

    private func turn(_ steps: Int) {
        if page == .now {
            let new = min(max((volume ?? phone.now) + Double(steps) / 24, 0), 1)
            phone.set(new)
            volume = new
            hideVolume?.cancel()
            hideVolume = Task {
                try? await Task.sleep(for: .seconds(1.6))
                if !Task.isCancelled { volume = nil }
            }
        } else {
            let count = page == .flow ? shelf.count : rows(page).count
            let old = chosen[page] ?? 0, new = min(max(old + steps, 0), max(count - 1, 0))
            guard new != old else { return }
            withAnimation(page == .flow ? Motion.spring(0.86, 220) : nil) { chosen[page] = new }
        }
        Haptic.tick()
    }

    private func press(_ key: ClickWheel.Key) {
        Haptic.tap()
        switch key {
        case .menu: back()
        case .next: player.next()
        case .previous: player.previous()
        case .play: player.toggle()
        case .middle:
            let at = chosen[page] ?? 0
            if page == .flow { if shelf.indices.contains(at) { push(.album(shelf[at].id)) } } else {
                let rows = rows(page)
                if rows.indices.contains(at) { rows[at].pick() }
            }
        }
    }

    /// Asked again and again while a key is held down.
    private func hold(_ key: ClickWheel.Key) {
        switch key {
        case .menu: back(all: true)
        case .next: player.seek(to: min(player.time + 5, max(player.duration - 1, 0)))
        case .previous: player.seek(to: max(player.time - 5, 0))
        case .play, .middle: break
        }
    }
}

private struct Battery: View {
    var body: some View {
        // Below zero means the phone doesn't say, as in the simulator.
        let level = UIDevice.current.batteryLevel, full = level < 0 ? 1 : CGFloat(level)
        GeometryReader { geo in
            HStack(spacing: 1) {
                RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color(hex: 0x6F6F6F), lineWidth: 1)
                    .overlay(alignment: .leading) { Color(hex: 0x6CC24A).frame(width: max((geo.size.width - 7) * full, 1)).padding(1.8) }
                Color(hex: 0x6F6F6F).frame(width: 2, height: geo.size.height * 0.45)
            }
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
        .accessibilityHidden(true)
    }
}

/// Covers standing in a row, the chosen one facing forward.
private struct CoverFlow: View {
    let albums: [Album]
    let at: Int
    let u: CGFloat

    var body: some View {
        VStack(spacing: 10 * u) {
            ZStack {
                ForEach(Array(albums.enumerated()).filter { abs($0.offset - at) <= 4 }, id: \.element.id) { i, album in
                    let place = i - at, side = CGFloat(place.signum())
                    let far: CGFloat = 118 + CGFloat(abs(place) - 1) * 46
                    let x: CGFloat = place == 0 ? 0 : side * far
                    CoverImage(album.cover).frame(width: 178 * u, height: 178 * u)
                        .rotation3DEffect(.degrees(place == 0 ? 0 : Double(-side) * 62), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                        .scaleEffect(place == 0 ? 1 : 0.86)
                        .offset(x: x * u)
                        .zIndex(Double(-abs(place)))
                }
            }
            .frame(maxWidth: .infinity).frame(height: 200 * u)
            if albums.indices.contains(at) {
                VStack(spacing: 0) {
                    Text(albums[at].title).type(19 * u, .bold, em: -0.02)
                    Text(albums[at].artist).type(16 * u, .semibold, em: -0.02).opacity(0.6)
                }
                .lineLimit(1)
            } else { Text("Nothing here yet").type(18 * u, .semibold) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}

/// Turn it to move, press its edge or its middle to choose.
struct ClickWheel: View {
    enum Key { case menu, next, play, previous, middle }
    let size: CGFloat
    let turn: (Int) -> Void
    let press: (Key) -> Void
    let hold: (Key) -> Void
    @State private var last: Double?
    /// Degrees turned since the last step, and in all since the finger came down.
    @State private var rest = 0.0
    @State private var total = 0.0
    @State private var key: Key?
    @State private var held = false
    @State private var holding: Task<Void, Never>?

    var body: some View {
        ZStack {
            Circle().fill(.white).overlay { Circle().strokeBorder(Color(hex: 0xB9B9B9), lineWidth: 1) }
            Text("MENU").type(size * 0.05, .bold, em: 0.02).offset(y: -size * 0.4)
            Image(systemName: "forward.end.alt.fill").offset(x: size * 0.4)
            Image(systemName: "backward.end.alt.fill").offset(x: -size * 0.4)
            Image(systemName: "playpause.fill").offset(y: size * 0.4)
            Circle().fill(Color(hex: key == .middle ? 0xD4D4D4 : 0xE6E6E6)).frame(width: size * 0.36, height: size * 0.36)
        }
        .font(.system(size: size * 0.05))
        .foregroundStyle(Color(hex: 0xAFAFAF))
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged(moved).onEnded { _ in
            holding?.cancel()
            if let key, !held, total < 9 { press(key) }
            last = nil; rest = 0; total = 0; key = nil; held = false
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Click wheel")
        .accessibilityAdjustableAction { turn($0 == .increment ? 1 : -1) }
        .accessibilityAction { press(.middle) }
        .accessibilityAction(named: "Menu") { press(.menu) }
        .accessibilityAction(named: "Next song") { press(.next) }
        .accessibilityAction(named: "Previous song") { press(.previous) }
        .accessibilityAction(named: "Play or pause") { press(.play) }
        .accessibilityIdentifier("click-wheel")
    }

    /// The key under a point of the wheel. Angles run from the right, clockwise.
    static func key(at point: CGPoint, size: CGFloat) -> Key {
        let x = point.x - size / 2, y = point.y - size / 2
        if hypot(x, y) < size * 0.18 { return .middle }
        let degrees = Double(atan2(y, x)) * 180 / .pi
        return switch degrees {
        case -45..<45: .next
        case 45..<135: .play
        case -135 ..< -45: .menu
        default: .previous
        }
    }

    private func moved(_ value: DragGesture.Value) {
        let x = value.location.x - size / 2, y = value.location.y - size / 2
        let angle = Double(atan2(y, x)) * 180 / .pi
        guard let last else {
            last = angle
            let new = Self.key(at: value.location, size: size)
            key = new
            holding = Task {
                try? await Task.sleep(for: .seconds(0.6))
                while !Task.isCancelled, total < 9 {
                    held = true
                    hold(new)
                    try? await Task.sleep(for: .seconds(0.35))
                }
            }
            return
        }
        guard key != .middle else { return }
        var step = angle - last
        if step > 180 { step -= 360 } else if step < -180 { step += 360 }
        self.last = angle
        total += abs(step)
        guard total >= 9 else { return }
        rest += step
        let steps = Int(rest / 20)
        if steps != 0 { rest -= Double(steps) * 20; turn(steps) }
    }
}
