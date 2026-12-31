import SwiftUI

/// The song's name beside the small cover, above the lyrics and the queue.
struct PageHeader: View {
    let track: Track
    let page: PlayerPage
    let video: Bool

    var body: some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 5) {
                Text(track.title).type(18, .bold).lineLimit(1)
                Text(track.artist).type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if page == .queue { LikeButton(track: track) }
        }
        .foregroundStyle(.white)
        .padding(.leading, video ? 36 : 36 + 60 + 18)
        .padding(.trailing, Theme.playerInset)
    }
}

/// The round buttons above the seek bar on the lyrics and the queue.
struct PageButtons: View {
    let track: Track
    let page: PlayerPage
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 7) {
            RoundButton(icon: "chevron.up", label: "More", lit: false) { router.menu = MenuTarget(track: track, fromPlayer: true) }
            if page == .queue {
                RoundButton(icon: "shuffle", label: "Shuffle", lit: player.queue.shuffled) { player.toggleShuffle() }
                RoundButton(icon: player.queue.repeatMode == .one ? "repeat.1" : "repeat", label: repeatLabel,
                            lit: player.queue.repeatMode != .off) { player.cycleRepeat() }
            } else {
                LikeButton(track: track)
            }
        }
    }

    private var repeatLabel: String {
        switch player.queue.repeatMode {
        case .off: "Repeat, off"
        case .all: "Repeat, all songs"
        case .one: "Repeat, this song"
        }
    }
}

struct LyricsPage: View {
    @Binding var controlsHidden: Bool
    let tint: SIMD3<Double>
    let bottom: CGFloat
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set while the user scrolls, so the page stops following the song.
    @State private var browsing = false
    @State private var touches = 0

    var body: some View {
        Group {
            switch player.lyrics.state {
            case .synced(let lines): synced(lines)
            case .plain(let text):
                ScrollView {
                    Text(text).type(22, .bold, em: -0.03).lineSpacing(9).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 36).padding(.vertical, 24)
                }
                .contentMargins(.bottom, bottom + 60, for: .scrollContent)
                .scrollIndicators(.hidden)
            case .loading:
                note("Looking for lyrics…")
            case .none:
                note("No lyrics found")
            case .failed:
                VStack(spacing: 14) {
                    note("Lyrics could not be loaded")
                    LightPill(title: "Retry") { player.lyrics.retry() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(touches)|\(player.lyrics.isSynced)|\(player.current?.id ?? "")") {
            // Three and a half quiet seconds: hide the controls and go back to the line being sung.
            guard player.lyrics.isSynced else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            browsing = false
            if player.isPlaying, !UIAccessibility.isVoiceOverRunning { withAnimation(Motion.tabs) { controlsHidden = true } }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(16, .semibold).foregroundStyle(.white.opacity(0.6)).padding(.bottom, bottom * 0.6)
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        let current = player.lyrics.current
        return GeometryReader { geo in ScrollViewReader { proxy in
            // The line being sung always starts this far down, with room for the last one above it.
            let anchor = UnitPoint(x: 0.5, y: 74 / max(geo.size.height, 74))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        // Scrolling goes to these marks, because a line's own height would move it.
                        Color.clear.frame(height: 0).id(line.id)
                        LyricRow(line: line, next: lines.indices.contains(line.id + 1) ? lines[line.id + 1].time : player.duration,
                                 words: player.lyrics.script.words(of: line.id), distance: line.id - (current ?? -1), sharp: browsing, tint: tint)
                            .onTapGesture {
                                browsing = false
                                touches += 1
                                player.seek(to: line.time)
                            }
                    }
                }
                .padding(.top, 74).padding(.bottom, 420)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged { _ in
                if !browsing { browsing = true }
                if controlsHidden { withAnimation(Motion.tabs) { controlsHidden = false } }
            }.onEnded { _ in touches += 1 })
            .simultaneousGesture(TapGesture().onEnded {
                touches += 1
                withAnimation(Motion.tabs) { controlsHidden = false }
            })
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                       .init(color: .black, location: controlsHidden ? 0.72 : 0.42),
                                       .init(color: .clear, location: controlsHidden ? 1 : 0.64)],
                               startPoint: .top, endPoint: .bottom)
            }
            .onAppear { proxy.scrollTo(mark(lines, current), anchor: anchor) }
            .onChange(of: current) { if !browsing { follow(proxy, mark(lines, current), anchor) } }
            .onChange(of: browsing) { if !browsing { follow(proxy, mark(lines, current), anchor) } }
        } }
    }

    /// After a break the line slides up into the place of the dots, so its mark is theirs.
    private func mark(_ lines: [LyricLine], _ line: Int?) -> Int {
        let line = line ?? 0
        return lines.indices.contains(line - 1) && lines[line - 1].text.isEmpty ? line - 1 : line
    }

    private func follow(_ proxy: ScrollViewProxy, _ mark: Int, _ anchor: UnitPoint) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .timingCurve(0.5, 0.45, 0, 1, duration: 0.95)) {
            proxy.scrollTo(mark, anchor: anchor)
        }
    }
}

struct LyricRow: View {
    let line: LyricLine
    let next: TimeInterval
    let words: [TimedWord]
    /// 0 is the line being sung, 1 the one after it.
    let distance: Int
    let sharp: Bool
    /// Mochy sets waiting lines in soft light. This is what white looks like in it.
    let tint: SIMD3<Double>
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Group {
            if line.text.isEmpty {
                // A short gap needs no dots.
                if next - line.time >= 4 { InterludeDots(line: line, next: next, active: distance == 0) } else { Color.clear.frame(height: 0) }
            } else {
                Group {
                    if distance == 0 {
                        // The words light up one after the other.
                        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying)) { _ in lit(at: player.now) }
                    } else {
                        Text(line.text).foregroundStyle(Color(tint))
                    }
                }
                .type(32, .bold, em: -0.045)
                .lineSpacing(1)
                .padding(.vertical, 16)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(opacity)
        .scaleEffect(scale, anchor: .leading)
        .blur(radius: sharp ? 0 : [0, 1.2, 2.7][min(abs(distance), 2)])
        .padding(.horizontal, 36)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.42), value: distance)
        .animation(.easeInOut(duration: 0.3), value: sharp)
        .accessibilityAddTraits(distance == 0 ? [.isButton, .isSelected] : .isButton)
        .accessibilityHidden(line.text.isEmpty)
    }

    private func lit(at time: TimeInterval) -> Text {
        words.enumerated().reduce(Text("")) { text, item in
            let word = Text((item.offset == 0 ? "" : " ") + item.element.text)
            // Words still to come are the tint with a little white in it.
            let light = 0.22 + 0.78 * item.element.sung(time)
            let ink: SIMD3<Double> = tint + (SIMD3<Double>(repeating: 1) - tint) * light
            return text + word.foregroundStyle(Color(ink))
        }
    }

    private var opacity: Double { distance == 0 ? 1 : distance == 1 ? 0.6 : distance < 0 ? 0.29 : 0.46 }
    private var scale: CGFloat { distance == 0 ? 1.06 : distance == 1 ? 0.98 : distance < 0 ? 0.93 : 0.95 }
}

/// Three dots that fill up during a break in the singing.
struct InterludeDots: View {
    let line: LyricLine
    let next: TimeInterval
    let active: Bool
    /// Poster has bigger ones.
    var size: CGFloat = 12
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: size * 0.58) {
            ForEach(0..<3, id: \.self) { i in
                Circle().frame(width: size, height: size).opacity(fill(i)).offset(y: bob(i))
            }
        }
        .opacity(active ? 1 : 0)
        .frame(height: active ? 56 : 0)
    }

    private func fill(_ dot: Int) -> Double {
        let done = (player.time - line.time) / max((next - line.time) * 0.88, 0.1)
        return 0.3 + 0.7 * min(max(done * 3 - Double(dot), 0), 1)
    }

    private func bob(_ dot: Int) -> CGFloat {
        guard active, !reduceMotion else { return 0 }
        return CGFloat(1.8 * sin(player.time / 2.6 * 2 * Double.pi + Double(dot) * 0.9))
    }
}

struct QueuePage: View {
    @Binding var controlsHidden: Bool
    let bottom: CGFloat
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let queue = player.queue
        let manual = queue.upcoming.prefix { $0.manual }
        List {
            if !queue.history.isEmpty {
                header("History") {
                    Button("Clear") { player.editQueue { $0.clearHistory() } }
                        .type(13, .semibold, em: -0.02)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(.white.opacity(0.12), in: Capsule())
                        .buttonStyle(.plain)
                }
                ForEach(Array(queue.history)) { item in
                    row(item).opacity(0.6)
                        .swipeActions(edge: .trailing) { removeButton(item) }
                }
            }
            if let current = queue.current {
                header("Now Playing") {}
                row(current, playing: true)
            }
            if queue.upcoming.isEmpty {
                header("Continue Playing") {}
                Text("The queue is empty").type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45))
                    .queueRow()
            } else {
                header(manual.isEmpty ? "Continue Playing" : "Next in queue", subtitle: manual.isEmpty ? from : nil) {}
                ForEach(Array(queue.upcoming)) { item in
                    row(item, handle: true)
                        .swipeActions(edge: .trailing) { removeButton(item) }
                        .swipeActions(edge: .leading) {
                            Button { player.editQueue { $0.playNext(id: item.id) } } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
                                .tint(.indigo)
                        }
                }
                .onMove { from, to in player.editQueue { $0.moveUpcoming(from: from, to: to) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.bottom, bottom + 40, for: .scrollContent)
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                   .init(color: .black, location: controlsHidden ? 0.86 : 0.48),
                                   .init(color: .clear, location: controlsHidden ? 1 : 0.64)],
                           startPoint: .top, endPoint: .bottom)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onChanged { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            let down = value.translation.height < 0
            if down != controlsHidden { withAnimation(Motion.tabs) { controlsHidden = down } }
        })
    }

    private var from: String? { player.queue.title.isEmpty ? nil : "Queue from \(player.queue.title)" }

    private func removeButton(_ item: QueueItem) -> some View {
        Button(role: .destructive) { player.editQueue { $0.remove(id: item.id) } } label: { Label("Remove", systemImage: "minus.circle") }
    }

    private func header(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).type(17, .bold)
                if let subtitle {
                    Text(subtitle).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .foregroundStyle(.white)
        .padding(.top, 16).padding(.bottom, 8)
        .queueRow()
    }

    private func row(_ item: QueueItem, playing: Bool = false, handle: Bool = false) -> some View {
        Button { playing ? player.toggle() : player.jump(to: item) } label: {
            HStack(spacing: 12) {
                CoverImage(item.track.cover)
                    .overlay { if playing { PlayingBars(playing: player.isPlaying) } }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.track.title).type(15, .semibold, em: -0.03).lineLimit(1)
                    Text(item.track.artist).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if handle {
                    Image(systemName: "line.3.horizontal").font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5)).frame(width: 34, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            if playing { RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.07)).padding(.horizontal, -26) }
        }
        .queueRow()
    }
}

private extension View {
    func queueRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 36, bottom: 0, trailing: 32))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
