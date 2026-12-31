import SwiftUI

/// The app drawn as boxes and cables: what each part of Mochy uses, and what a song passes on its way out.
/// Source: ui/screens/settings/appmanager. shortcut: cables can't be pulled to other sockets, add that when a part can choose its sources.
struct AppManagerView: View {
    @Environment(Router.self) private var router
    @Environment(PlayerModel.self) private var player
    @Environment(\.screen) private var screen
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var moved: [String: CGSize] = [:]
    @State private var holding: String?
    @State private var cables = true
    @State private var map = true
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag = CGSize.zero
    private let prefs = Prefs.shared

    private struct Node: Identifiable {
        let id: String
        var x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
        var frame: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    }
    private struct Wire { let from: CGPoint, to: CGPoint, color: Color, lit: Bool }
    private struct Slot { let name: String, detail: String, icon: String, color: Color, uses: [ModuleInfo] }

    private static let slots = [
        Slot(name: "Search", detail: "Songs, artists, albums", icon: "searcb", color: Color(hex: 0x6BD98B), uses: [.youTube, .files, .monochrome, .audius]),
        Slot(name: "Home & algorithm", detail: "Your picks + feed", icon: "sparks", color: Color(hex: 0x9B8CF0), uses: [.youTube, .files, .audius]),
        Slot(name: "Up next", detail: "Radio & autoplay", icon: "queue_music", color: Color(hex: 0x56CCF2), uses: [.youTube, .files, .audius]),
        Slot(name: "Stream", detail: "Plays the song", icon: "play", color: Color(hex: 0xE3D16B), uses: [.youTube, .files, .monochrome, .audius]),
        Slot(name: "Download", detail: "Offline saves", icon: "download", color: Color(hex: 0xF2994A), uses: [.youTube, .monochrome, .audius]),
        Slot(name: "Lyrics", detail: "9 providers", icon: "lyrics", color: Color(hex: 0xEE7FA5), uses: [.lyricsPack]),
    ]
    private static let size = CGSize(width: 1290, height: 1120)
    private static let chain = ["Equalizer", "Sound Mixer", "3D Sims", "Transition", "Normalisation", "Volume", "Speed", "DAC", "Out", "Song"]

    private var nodes: [Node] {
        var all = [Node(id: "user", x: 24, y: 0, w: 256, h: 84), Node(id: "mode", x: 24, y: 142, w: 256, h: 98), Node(id: "pack", x: 24, y: 298, w: 256, h: 246)]
        all += Self.slots.enumerated().map { Node(id: $1.name, x: 420, y: 40 + CGFloat($0) * 168, w: 236, h: 78) }
        all += ModuleInfo.allCases.enumerated().map { Node(id: $1.rawValue, x: 752, y: 40 + CGFloat($0) * 168, w: 210, h: 78) }
        all += Self.chain.enumerated().map { Node(id: $1, x: 1050, y: CGFloat($0) * 108, w: 220, h: 72) }
        for i in all.indices { if let by = moved[all[i].id] { all[i].x += by.width; all[i].y += by.height } }
        return all
    }

    var body: some View {
        let nodes = nodes, frames = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.frame) })
        let scale = min(max(zoom * pinch, 0.24), 2), shift = CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
        ZStack(alignment: .topLeading) {
            dots(scale, shift)
            ZStack(alignment: .topLeading) {
                wires(frames)
                ForEach(nodes) { node in
                    face(node.id).frame(width: node.w, height: node.h)
                        .scaleEffect(holding == node.id ? 1.04 : 1)
                        .offset(x: node.x, y: node.y)
                        .simultaneousGesture(carry(node.id, scale))
                }
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(shift)
            // The board is wider than the screen; what floats above it isn't.
            header.frame(width: screen.size.width)
            tools(frames, scale, shift).frame(width: screen.size.width)
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
        .background(Color(hex: 0x0B0B0D)).clipped().contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 6).updating($drag) { value, state, _ in if holding == nil { state = value.translation } }
            .onEnded { value in if holding == nil { pan.width += value.translation.width; pan.height += value.translation.height } })
        .simultaneousGesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                let new = min(max(zoom * value.magnification, 0.24), 2), k = new / zoom
                let centre = CGPoint(x: screen.size.width / 2, y: screen.size.height / 2)
                pan = CGSize(width: centre.x - (centre.x - pan.width) * k, height: centre.y - (centre.y - pan.height) * k)
                zoom = new
            })
        .ignoresSafeArea()
        .onAppear { if pan == .zero { start() } }
        .accessibilityIdentifier("app-manager")
    }

    private func start() { zoom = 1; pan = CGSize(width: 24, height: screen.top + 92) }
    private func fit() {
        zoom = min((screen.size.width - 24) / Self.size.width, (screen.size.height - 300) / Self.size.height)
        pan = CGSize(width: 12, height: screen.top + 92)
    }

    private func carry(_ id: String, _ scale: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if holding == nil { holding = id; from = moved[id] ?? .zero; Haptic.tap() }
                if let drag { moved[id] = CGSize(width: from.width + drag.translation.width / scale, height: from.height + drag.translation.height / scale) }
            }
            .onEnded { _ in withAnimation(Motion.bars) { holding = nil } }
    }
    @State private var from = CGSize.zero

    // MARK: Around the canvas

    private func dots(_ scale: CGFloat, _ shift: CGSize) -> some View {
        Canvas { c, size in
            let step = max(18 * scale, 12)
            var path = Path()
            for x in stride(from: shift.width.truncatingRemainder(dividingBy: step), to: size.width, by: step) {
                for y in stride(from: shift.height.truncatingRemainder(dividingBy: step), to: size.height, by: step) { path.addEllipse(in: CGRect(x: x, y: y, width: 1.4, height: 1.4)) }
            }
            c.fill(path, with: .color(.white.opacity(0.07)))
        }
        .accessibilityHidden(true)
    }

    private var header: some View {
        HStack(alignment: .top) {
            RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back")
            Spacer()
            VStack(spacing: 2) {
                Text("App Manager").type(21, .semibold, em: -0.02).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Text("Template · Mochy default").type(12, .regular, em: 0).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.top, 2)
            Spacer()
            RoundIcon(icon: "add", label: "Add a node") { router.say("Every part this app has is already on the board. iPhone apps may not load new ones.") }
        }
        .padding(.horizontal, 18).padding(.top, screen.top + 14).padding(.bottom, 28)
        .background(LinearGradient(stops: [.init(color: Color(hex: 0x0B0B0D), location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
    }

    private func tools(_ frames: [String: CGRect], _ scale: CGFloat, _ shift: CGSize) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                tool("Cables", on: cables) { withAnimation(Motion.fade) { cables.toggle() } } icon: { c, w in
                    var fork = Path()
                    fork.move(to: CGPoint(x: w * 0.13, y: w / 2)); fork.addLine(to: CGPoint(x: w * 0.47, y: w / 2))
                    fork.move(to: CGPoint(x: w * 0.87, y: w * 0.19)); fork.addLine(to: CGPoint(x: w * 0.47, y: w / 2)); fork.addLine(to: CGPoint(x: w * 0.87, y: w * 0.81))
                    c.stroke(fork, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
                HStack(spacing: 10) {
                    tool("Map", on: map) { withAnimation(Motion.fade) { map.toggle() } } icon: { c, w in
                        c.stroke(Path(roundedRect: CGRect(x: 2, y: 4, width: w - 4, height: w - 8), cornerRadius: 4), with: .color(.white), lineWidth: 2)
                        c.fill(Path(roundedRect: CGRect(x: w * 0.42, y: w * 0.4, width: w * 0.34, height: w * 0.26), cornerRadius: 2), with: .color(.white))
                    }
                    tool("Show everything", on: false) { withAnimation(Motion.bars) { fit() } } icon: { c, w in
                        var corners = Path()
                        let sides: [CGFloat] = [2, w - 2], reach = w * 0.3
                        for x in sides { for y in sides {
                            let at = CGPoint(x: x, y: y)
                            corners.move(to: CGPoint(x: at.x + (x < reach ? reach : -reach), y: at.y)); corners.addLine(to: at)
                            corners.addLine(to: CGPoint(x: at.x, y: at.y + (y < reach ? reach : -reach)))
                        } }
                        c.stroke(corners, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    .accessibilityIdentifier("nodes-fit")
                    tool("Tidy up", on: false) { withAnimation(Motion.bars) { moved = [:]; start() } } icon: { c, w in
                        for tile in [CGRect(x: 0.08, y: 0.14, width: 0.36, height: 0.72), CGRect(x: 0.56, y: 0.14, width: 0.36, height: 0.3), CGRect(x: 0.56, y: 0.56, width: 0.36, height: 0.3)] {
                            c.fill(Path(roundedRect: CGRect(x: tile.minX * w, y: tile.minY * w, width: tile.width * w, height: tile.height * w), cornerRadius: 2), with: .color(.white))
                        }
                    }
                }
            }
            Spacer()
            if map { miniature(frames, scale, shift).transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottomTrailing))) }
        }
        .padding(.horizontal, 18).padding(.bottom, screen.bottom + 14)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private static let mapSize = CGSize(width: 150, height: 100)

    /// The whole board, small. A finger on it moves the view there.
    private func miniature(_ frames: [String: CGRect], _ scale: CGFloat, _ shift: CGSize) -> some View {
        let area = frames.values.reduce(CGRect(origin: .zero, size: Self.size)) { $0.union($1) }.insetBy(dx: -Self.size.width * 0.05, dy: -Self.size.width * 0.05)
        let k = min(Self.mapSize.width / area.width, Self.mapSize.height / area.height)
        let left = (Self.mapSize.width - area.width * k) / 2 - area.minX * k, top = (Self.mapSize.height - area.height * k) / 2 - area.minY * k
        return Canvas { c, _ in
            for (id, frame) in frames {
                let color = Self.slots.first { $0.name == id }?.color ?? (Self.chain.contains(id) ? Color(hex: 0x5BD37A) : .white.opacity(0.35))
                c.fill(Path(roundedRect: CGRect(x: left + frame.minX * k, y: top + frame.minY * k, width: frame.width * k, height: frame.height * k), cornerRadius: 2), with: .color(color.opacity(0.6)))
            }
            let seen = CGRect(x: left - shift.width / scale * k, y: top - shift.height / scale * k, width: screen.size.width / scale * k, height: screen.size.height / scale * k)
            c.stroke(Path(roundedRect: seen, cornerRadius: 6), with: .color(.white.opacity(0.34)), lineWidth: 1)
        }
        .frame(width: Self.mapSize.width, height: Self.mapSize.height).background(Color(hex: 0x141416)).clipShape(RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { touch in
            let there = CGPoint(x: (touch.location.x - left) / k, y: (touch.location.y - top) / k)
            pan = CGSize(width: screen.size.width / 2 - there.x * zoom, height: screen.size.height / 2 - there.y * zoom)
        })
        .accessibilityHidden(true)
    }

    private func tool(_ label: String, on: Bool, _ action: @escaping () -> Void, icon: @escaping (GraphicsContext, CGFloat) -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            Canvas { c, size in icon(c, size.width) }.frame(width: 19, height: 19).frame(width: 46, height: 46).background(Color(hex: on ? 0x303036 : 0x1A1A1E), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(PressBounce()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Cables

    private func wires(_ frames: [String: CGRect]) -> some View {
        let online = !prefs.on(.offline)
        return Canvas { c, _ in
            guard let user = frames["user"], let mode = frames["mode"], let pack = frames["pack"] else { return }
            link(c, CGPoint(x: user.midX, y: user.maxY + 8), CGPoint(x: mode.midX, y: mode.minY - 8), Color(hex: 0x4A4A4E))
            link(c, CGPoint(x: mode.midX, y: mode.maxY + 8), CGPoint(x: pack.midX, y: pack.minY - 8), Color(hex: 0x4A4A4E))
            // The dock of sockets beside the module pack.
            let dock = CGRect(x: pack.maxX + 10, y: pack.minY - 30, width: 16, height: CGFloat(Self.slots.count) * 30 + 14)
            c.fill(Path(roundedRect: dock, cornerRadius: 8), with: .color(Color(hex: 0x1A1A1D)))
            for (i, slot) in Self.slots.enumerated() {
                guard let to = frames[slot.name] else { continue }
                let from = CGPoint(x: dock.midX, y: dock.minY + 22 + CGFloat(i) * 30)
                socket(c, from, slot.color)
                socket(c, CGPoint(x: to.minX - 7, y: to.midY), slot.color)
                if cables { curve(c, from, CGPoint(x: to.minX - 7, y: to.midY), slot.color, 1) }
                for (n, module) in slot.uses.enumerated() {
                    guard let end = frames[module.rawValue] else { continue }
                    let start = CGPoint(x: to.maxX + 7, y: to.midY + (CGFloat(n) - CGFloat(slot.uses.count - 1) / 2) * 20)
                    let lit = module.on && (online || module == .files)
                    socket(c, start, lit ? slot.color : Color(hex: 0x4A4A4E))
                    if cables { curve(c, start, CGPoint(x: end.minX - 7, y: end.midY), slot.color, lit ? 0.9 : 0.15) }
                }
            }
            for module in ModuleInfo.allCases {
                guard let from = frames[module.rawValue], let to = frames[Self.chain[0]] else { continue }
                socket(c, CGPoint(x: from.minX - 7, y: from.midY), .white.opacity(module.on ? 0.9 : 0.25))
                if module == .files || module == .monochrome || module == .audius || module == .youTube, cables, module.on { curve(c, CGPoint(x: from.maxX, y: from.midY), CGPoint(x: to.minX, y: to.midY), Color(hex: 0x5BD37A), 0.8) }
            }
            for (a, b) in zip(Self.chain, Self.chain.dropFirst()) {
                if let from = frames[a], let to = frames[b] { link(c, CGPoint(x: from.midX, y: from.maxY + 5), CGPoint(x: to.midX, y: to.minY - 5), Color(hex: 0x5BD37A)) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func socket(_ c: GraphicsContext, _ p: CGPoint, _ color: Color) { c.fill(Path(roundedRect: CGRect(x: p.x - 4, y: p.y - 9, width: 8, height: 18), cornerRadius: 3), with: .color(color)) }
    private func curve(_ c: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color, _ strength: Double) {
        var path = Path()
        path.move(to: a)
        let bend = max(abs(b.x - a.x) * 0.5, 40)
        path.addCurve(to: b, control1: CGPoint(x: a.x + bend, y: a.y), control2: CGPoint(x: b.x - bend, y: b.y))
        c.stroke(path, with: .color(color.opacity(strength)), lineWidth: 2)
    }
    /// A bar with a foot at both ends.
    private func link(_ c: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color) {
        var path = Path()
        path.move(to: a); path.addLine(to: b)
        c.stroke(path, with: .color(color), lineWidth: 2.5)
        for p in [a, b] { c.fill(Path(roundedRect: CGRect(x: p.x - 12, y: p.y - 2.5, width: 24, height: 5), cornerRadius: 2.5), with: .color(color)) }
    }

    // MARK: Boxes

    @ViewBuilder private func face(_ id: String) -> some View {
        switch id {
        case "user": user
        case "mode": mode
        case "pack": pack
        case "Song": song
        default:
            if let module = ModuleInfo(rawValue: id) { source(module) } else if let slot = Self.slots.first(where: { $0.name == id }) { self.slot(slot) } else { step(id) }
        }
    }

    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().foregroundStyle(.white).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(Color(hex: 0x17171A), in: RoundedRectangle(cornerRadius: 20))
    }

    private var user: some View {
        HStack(spacing: 14) {
            Avatar(size: 76)
            VStack(alignment: .leading, spacing: -4) {
                Text("USER").type(42, .bold, em: -0.04).foregroundStyle(Color(hex: 0x9A9AA0))
                Text(prefs.text(.profileName).isEmpty ? "Your name" : prefs.text(.profileName)).type(26, .bold, em: -0.04).foregroundStyle(Color(hex: 0x5E5E64)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var mode: some View {
        let off = prefs.on(.offline)
        return box {
            VStack(spacing: 12) {
                HStack { Text("Mode").type(17, .semibold, em: -0.03); Spacer(); Image("mochyMark").resizable().scaledToFit().frame(width: 18) }
                Segments(names: ["Offline", "Online"], selected: off ? "Offline" : "Online") { prefs.set(.offline, $0 == "Offline") }.frame(height: 36)
            }
        }
    }

    private var pack: some View {
        box {
            VStack(alignment: .leading, spacing: 10) {
                Text("Modulepack").type(17, .semibold, em: -0.03)
                Button { Haptic.tap(); router.open(.setting(.sources)) } label: {
                    HStack(spacing: 10) {
                        Image("mochyMark").resizable().scaledToFit().frame(width: 14).frame(width: 28, height: 28).background(.black, in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mochy Essentials").type(14, .semibold, em: -0.03)
                            Text("Stream, Search, Home and Lyrics").type(11, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        let all = ModuleInfo.allCases.allSatisfy(\.on)
                        Text(all ? "Complete" : "Partly off").type(11, .semibold, em: -0.02).foregroundStyle(Color(hex: all ? 0x34D27B : 0xE3D16B)).fixedSize()
                    }
                    .padding(10).frame(height: 66).background(Color(hex: 0x222225), in: RoundedRectangle(cornerRadius: 14))
                }
                Button { Haptic.tap(); router.open(.setting(.modules)) } label: {
                    HStack(spacing: 10) {
                        Text("O").type(13, .bold).foregroundStyle(.black.opacity(0.7)).frame(width: 28, height: 28).background(Color(hex: 0x8E9BF5), in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 3) { Text("Other modules").type(14, .semibold, em: -0.03); Text("\(CustomModules.shared.modules.count) modules").type(11, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
                        Spacer()
                    }
                    .padding(10).frame(height: 58).background(Color(hex: 0x222225), in: RoundedRectangle(cornerRadius: 14))
                }
                Button { Haptic.tap(); router.open(.setting(.store)) } label: { Text("+  Add more").type(13, .semibold, em: -0.03).opacity(0.5).frame(maxWidth: .infinity, minHeight: 36).background(Color(hex: 0x222225), in: RoundedRectangle(cornerRadius: 12)) }
            }
            .buttonStyle(PressBounce(scale: 0.98))
        }
    }

    private func slot(_ slot: Slot) -> some View {
        box {
            HStack(spacing: 12) {
                Ic(slot.icon, 18).foregroundStyle(.black.opacity(0.75)).frame(width: 34, height: 34).background(slot.color, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(slot.name).type(16, .semibold, em: -0.03)
                    Text("\(slot.detail) · \(slot.uses.filter(\.on).count) of \(slot.uses.count)").type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private func power(_ label: String, _ on: Bool, _ flip: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); flip() } label: { Image(systemName: "power").font(.system(size: 13, weight: .bold)).foregroundStyle(on ? Color(hex: 0x5BD37A) : .white.opacity(0.35)).frame(width: 36, height: 44).contentShape(Rectangle()) }
            .buttonStyle(PressBounce()).accessibilityLabel(label).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle).accessibilityIdentifier("node-" + label)
    }

    private func source(_ module: ModuleInfo) -> some View {
        box {
            HStack(spacing: 10) {
                Button { Haptic.tap(); router.open(.module(module)) } label: {
                    HStack(spacing: 10) {
                        module.icon(34)
                        VStack(alignment: .leading, spacing: 3) { Text(module.rawValue).type(15, .semibold, em: -0.03); Text(module.on ? "On" : "Off").type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let pref = module.pref { power(module.rawValue, module.on) { prefs.set(pref, !pref.on) } }
            }
        }
        .opacity(module.on ? 1 : 0.55)
    }

    @ViewBuilder private func step(_ id: String) -> some View {
        let route = AudioRoute.now()
        switch id {
        case "Equalizer": effect(id, prefs.on(.equalizer) ? "On" : "Off", .equalizer)
        case "Sound Mixer": effect(id, prefs.on(.mixerEnabled) ? "On" : "Off", on: prefs.on(.mixerEnabled)) { MixerStore.shared.setEnabled(!prefs.on(.mixerEnabled)) }
        case "3D Sims": effect(id, prefs.on(.stageEnabled) ? "On" : "Off", on: prefs.on(.stageEnabled)) { StageStore.shared.setEnabled(!prefs.on(.stageEnabled)) }
        case "Transition":
            // A switch here goes between Auto and Off. The lengths are on the Transition page.
            let mode = prefs.text(.transition)
            effect(id, mode == "Off" ? "Gapless" : mode == "CrossMix" ? "CrossMix" : mode == "Auto" ? "Auto Crossfade" : "Manual Crossfade", on: mode != "Off") { prefs.set(.transition, mode == "Off" ? "Auto" : "Off") }
        case "Normalisation": effect(id, prefs.on(.normalize) ? "On" : "Off", .normalize)
        case "Volume": effect(id, prefs.on(.volumeCurve) ? "Exponential" : "Off", .volumeCurve)
        case "Speed":
            box {
                HStack {
                    VStack(alignment: .leading, spacing: 3) { Text(id).type(15, .semibold, em: -0.03); Text(AudioFXView.times(prefs.number(.speed))).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
                    Spacer()
                    speed("minus", -0.05); speed("plus", 0.05)
                }
            }
        case "DAC": plain(id, route.external ? route.kind : "Built in")
        default: plain(route.name, "\((route.rate / 1000).formatted()) kHz")
        }
    }

    private func speed(_ symbol: String, _ by: Double) -> some View {
        Button { Haptic.tick(); prefs.set(.speed, min(max(((Pref.speed.number + by) * 20).rounded() / 20, 0.5), 2)) } label: { Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 32, height: 40).contentShape(Rectangle()) }
            .buttonStyle(PressBounce()).accessibilityLabel(by > 0 ? "Faster" : "Slower")
    }

    private func plain(_ title: String, _ detail: String) -> some View {
        box { VStack(alignment: .leading, spacing: 3) { Text(title).type(15, .semibold, em: -0.03).lineLimit(1); Text(detail).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) } }
    }

    private func effect(_ title: String, _ detail: String, _ pref: Pref) -> some View {
        effect(title, detail, on: prefs.on(pref)) { prefs.set(pref, !pref.on) }
    }
    private func effect(_ title: String, _ detail: String, on: Bool, flip: @escaping () -> Void) -> some View {
        box {
            HStack {
                VStack(alignment: .leading, spacing: 3) { Text(title).type(15, .semibold, em: -0.03); Text(detail).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
                Spacer()
                power(title, on, flip)
            }
        }
    }

    private var song: some View {
        box {
            HStack(spacing: 10) {
                if let track = player.current {
                    CoverImage(track.cover).frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) { Text(track.title).type(14, .semibold, em: -0.03); Text(track.artist).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }.lineLimit(1)
                    Spacer(minLength: 0)
                    Button { Haptic.tap(); player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 36, height: 44) }.buttonStyle(PressBounce()).accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                } else { Text("Nothing playing").type(14, .semibold, em: -0.03).opacity(0.5) }
            }
        }
    }
}
