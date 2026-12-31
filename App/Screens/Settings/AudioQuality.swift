import SwiftUI

/// Which source comes first. Source: ui/screens/settings/audioquality in SettingsRows.kt and SourceOrderBoard.kt.
struct AudioQualityView: View {
    @Environment(Router.self) private var router
    @State private var open: ModuleInfo?
    private let prefs = Prefs.shared

    var body: some View {
        SettingsPage(title: "Audio Quality", searchable: true) { query in
            let options = RowSection(title: "Streaming options", rows: [
                .blocked("Use only studio version", "music_note", "Audius and your own files have just one version of each song."),
                .blocked("Play low quality first to replace loading lossless file", "cached", "Audius sends one quality, 320 kbps MP3, so there is nothing to swap."),
                .slider("Provider wait", "timer", .providerWait, 3...20, label: { "\(Int($0)) s" }),
            ])
            if options.rows.contains(where: { $0.matches(query) }) { RowGroup(section: options, query: query) }
            if query.isEmpty || "Streaming order".localizedStandardContains(query) {
                heading("Streaming Order", "drag to reorder, swipe to delete from order") { add }
                OrderBoard { open = $0 }.padding(.bottom, 26).id("Streaming order")
            }
            if query.isEmpty || "Download order".localizedStandardContains(query) {
                heading("Download Order", "order if unavailable") {
                    Button { Haptic.tap(); router.say(Self.noDownloads) } label: { plus }.buttonStyle(PressBounce()).accessibilityLabel("Add to the download order")
                }
                .opacity(0.38)
                Text("Nothing here: this app plays songs without downloading them. Your own files are already on this iPhone.")
                    .type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center)
                    .padding(24).frame(maxWidth: .infinity).background { Board() }.id("Download order")
            }
        }
        .sheet(item: $open) { QualitySheet(module: $0) }
    }

    private static let noDownloads = "This app doesn't download songs. Import your own files instead."
    private var plus: some View { Ic("add", 18).foregroundStyle(.white).frame(width: 34, height: 34).background(Color(hex: 0x2C2C2E), in: Circle()) }

    private var add: some View {
        let missing = ModuleInfo.allCases.filter { $0.streams && !prefs.list(.sourceOrder).contains($0.rawValue) }
        return Group {
            if missing.isEmpty {
                Button { Haptic.tap(); router.say("All available providers are already in this order") } label: { plus }
            } else {
                Menu { ForEach(missing) { module in Button(module.rawValue) { withAnimation(Motion.fade) { prefs.set(.sourceOrder, Pref.sourceOrder.list + [module.rawValue]) } } } } label: { plus }
            }
        }
        .buttonStyle(PressBounce()).accessibilityLabel("Add to the streaming order").accessibilityIdentifier("order-add")
    }

    private func heading<End: View>(_ title: String, _ detail: String, @ViewBuilder _ end: () -> End) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).type(15, .bold, em: -0.03).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Text(detail).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            end()
        }
        .padding(.bottom, 12)
    }
}

/// The dotted board behind an order.
private struct Board: View {
    var body: some View {
        Canvas { c, size in
            var dots = Path()
            for x in stride(from: 9.0, to: size.width, by: 14) { for y in stride(from: 9.0, to: size.height, by: 14) { dots.addEllipse(in: CGRect(x: x, y: y, width: 1.4, height: 1.4)) } }
            c.fill(dots, with: .color(.white.opacity(0.065)))
        }
        .background(Color(hex: 0x111113)).clipShape(RoundedRectangle(cornerRadius: 26)).accessibilityHidden(true)
    }
}

/// Numbered steps joined by a line. Hold and drag moves one, a swipe to the left takes it off.
private struct OrderBoard: View {
    let open: (ModuleInfo) -> Void
    @State private var held: ModuleInfo?
    @State private var lift: CGFloat = 0
    @State private var slide: [ModuleInfo: CGFloat] = [:]
    private let prefs = Prefs.shared
    private static let step: CGFloat = 26 + 10 + 84 + 14

    private var order: [ModuleInfo] { prefs.list(.sourceOrder).compactMap(ModuleInfo.init(rawValue:)) }

    var body: some View {
        let order = order
        VStack(alignment: .leading, spacing: 14) {
            if order.isEmpty { Text("No providers in order. Tap + to add one.").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity).padding(.vertical, 10) }
            ForEach(Array(order.enumerated()), id: \.element) { i, module in
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(i + 1)").type(12, .bold, em: 0).foregroundStyle(.white).frame(width: 26, height: 26).background(Color(hex: 0x28282C), in: Circle())
                        .offset(y: held == module ? -lift : 0)
                    card(module, i)
                }
                .offset(y: held == module ? lift : 0).zIndex(held == module ? 1 : 0)
            }
        }
        .padding(16)
        .background(alignment: .topLeading) {
            Board().overlay(alignment: .topLeading) {
                if order.count > 1 { Rectangle().fill(.white.opacity(0.14)).frame(width: 1.8, height: Self.step * CGFloat(order.count - 1)).offset(x: 28, y: 28) }
            }
        }
        .animation(Motion.spring(0.82, 520), value: order)
    }

    private func card(_ module: ModuleInfo, _ i: Int) -> some View {
        let up = held == module, x = slide[module] ?? 0
        return HStack(spacing: 14) {
            module.icon(48)
            VStack(alignment: .leading, spacing: 7) {
                Text(module.rawValue).type(17, .bold, em: -0.03).foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 6) {
                    ForEach(module.badges, id: \.self) { badge in
                        Text(badge).font(.system(size: 9.5, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).padding(.horizontal, 6).frame(height: 22)
                            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.22), lineWidth: 1) }
                    }
                }
            }
            Spacer(minLength: 0)
            Button { Haptic.tap(); open(module) } label: { Ic("settings", 20).foregroundStyle(.white.opacity(0.75)).frame(width: 40, height: 44).contentShape(Rectangle()) }
                .buttonStyle(PressBounce()).accessibilityLabel("\(module.rawValue) quality").accessibilityIdentifier("order-gear-" + module.rawValue)
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 84)
        .background(Color(hex: up ? 0x27272B : 0x1D1D20), in: RoundedRectangle(cornerRadius: 22))
        .scaleEffect(up ? 1.03 : 1).opacity(module.on ? 1 : 0.45)
        .offset(x: x)
        .background {
            RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0x3E181B)).overlay(alignment: .trailing) { Ic("delete", 22).foregroundStyle(Color(hex: 0xFF6961)).padding(.trailing, 26) }.opacity(x < 0 ? 1 : 0)
        }
        .gesture(DragGesture(minimumDistance: 16)
            .onChanged { value in if held == nil, abs(value.translation.width) > abs(value.translation.height) { slide[module] = min(value.translation.width, 0) } }
            .onEnded { value in
                let gone = value.translation.width < -120 && slide[module] ?? 0 < 0
                withAnimation(Motion.spring(0.82, 520)) { slide[module] = nil; if gone { remove(module) } }
            })
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.3).sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if held == nil { held = module; Haptic.tap() }
                lift = drag?.translation.height ?? 0
            }
            .onEnded { _ in
                let to = min(max(i + Int((lift / Self.step).rounded()), 0), order.count - 1)
                withAnimation(Motion.spring(0.82, 520)) { move(i, to); held = nil; lift = 0 }
            })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Move up") { move(i, max(i - 1, 0)) }
        .accessibilityAction(named: "Move down") { move(i, min(i + 1, order.count - 1)) }
        .accessibilityAction(named: "Remove") { remove(module) }
        .accessibilityIdentifier("order-" + module.rawValue)
    }

    private func move(_ from: Int, _ to: Int) {
        guard from != to else { return }
        var names = Pref.sourceOrder.list
        names.insert(names.remove(at: from), at: to)
        Haptic.tick()
        prefs.set(.sourceOrder, names)
    }

    private func remove(_ module: ModuleInfo) { Haptic.tap(); prefs.set(.sourceOrder, Pref.sourceOrder.list.filter { $0 != module.rawValue }) }
}

private struct QualitySheet: View {
    let module: ModuleInfo
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SheetFrame {
            VStack(spacing: 12) {
                module.icon(60)
                Text(module.rawValue).type(20, .bold, em: -0.03).foregroundStyle(.white)
                Text("Streaming quality").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity).padding(.bottom, 22)
            HStack(spacing: 12) {
                Ic("radio_button_checked", 20)
                Text("Auto").type(15, .semibold, em: -0.03)
                Spacer()
                Text(module.badges.last ?? "").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
            }
            .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 52).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18)).padding(.bottom, 12)
            Button { Haptic.tap(); dismiss(); router.open(.module(module)) } label: {
                HStack(spacing: 12) { Ic("settings", 20); Text("\(module.rawValue) settings").type(15, .semibold, em: -0.03); Spacer(); Ic("navigate_next", 18).opacity(0.5) }
                    .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 52).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(PressBounce(scale: 0.98))
        }
    }
}
