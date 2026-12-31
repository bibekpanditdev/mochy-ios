import SwiftUI

/// One of Mochy's own icons, converted by Scripts/icons.py.
struct Ic: View {
    let name: String
    var size: CGFloat = 20
    init(_ name: String, _ size: CGFloat = 20) { self.name = name; self.size = size }
    var body: some View {
        Image("ic/" + name).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Mochy's switch. Source: ui/component/AppSwitch.kt.
struct MochySwitch: View {
    let on: Bool
    var body: some View {
        Capsule().fill(Color(hex: 0x8E8E93, opacity: on ? 1 : 0))
            .overlay(Capsule().strokeBorder(Color(hex: 0x8E8E93, opacity: 0.45), lineWidth: 1))
            .frame(width: 52, height: 32)
            .overlay(alignment: .leading) {
                Circle().fill(on ? .white : Color(hex: 0x8E8E93)).frame(width: 24, height: 24).offset(x: on ? 24 : 4)
            }
            .animation(.timingCurve(0.2, 0, 0, 1, duration: 0.15), value: on)
    }
}

/// One line on a settings page.
struct Row: Identifiable {
    enum Kind {
        case toggle(Pref)
        case link(() -> Void)
        case slider(Pref, ClosedRange<Double>, step: Double, label: (Double) -> String)
        case options(Pref, [String])
        case note
    }
    var id: String { title }
    let title: String
    let icon: String
    let kind: Kind
    var detail: String?
    /// The switch this line belongs to. It shows only while that one is on.
    var under: Pref?
    /// Why an iPhone can't do this. The line is drawn dimmed and says so when tapped.
    var blocked: String?

    static func toggle(_ title: String, _ icon: String, _ pref: Pref, _ detail: String? = nil, under: Pref? = nil) -> Row {
        Row(title: title, icon: icon, kind: .toggle(pref), detail: detail, under: under)
    }
    static func link(_ title: String, _ icon: String, _ detail: String? = nil, under: Pref? = nil, _ action: @escaping () -> Void) -> Row {
        Row(title: title, icon: icon, kind: .link(action), detail: detail, under: under)
    }
    static func slider(_ title: String, _ icon: String, _ pref: Pref, _ range: ClosedRange<Double>, step: Double = 1, under: Pref? = nil,
                       label: @escaping (Double) -> String) -> Row {
        Row(title: title, icon: icon, kind: .slider(pref, range, step: step, label: label), under: under)
    }
    static func options(_ title: String, _ icon: String, _ pref: Pref, _ names: [String], under: Pref? = nil) -> Row {
        Row(title: title, icon: icon, kind: .options(pref, names), under: under)
    }
    static func blocked(_ title: String, _ icon: String, _ why: String, detail: String? = nil) -> Row {
        Row(title: title, icon: icon, kind: .note, detail: detail, blocked: why)
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query) || detail?.localizedStandardContains(query) == true
    }
}

struct RowSection: Identifiable {
    var id: String { title }
    let title: String
    let rows: [Row]
}

/// A titled card of lines. Lines that belong to a switch sit with it in a lighter block.
struct RowGroup: View {
    let section: RowSection
    var query = ""
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    private var blocks: [[Row]] {
        var blocks: [[Row]] = []
        for row in section.rows where row.matches(query) {
            guard let parent = row.under else { blocks.append([row]); continue }
            guard prefs.on(parent) else { continue }
            if query.isEmpty, !blocks.isEmpty { blocks[blocks.count - 1].append(row) } else { blocks.append([row]) }
        }
        return blocks
    }

    var body: some View {
        let blocks = blocks
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !section.title.isEmpty {
                    Text(section.title).type(15, .bold).foregroundStyle(.white).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                }
                VStack(spacing: 0) {
                    ForEach(blocks, id: \.first!.id) { block in
                        VStack(spacing: 0) {
                            ForEach(block) { RowView(row: $0).id($0.title) }
                        }
                        .padding(.vertical, block.count > 1 ? 2 : 0)
                        .background {
                            if block.count > 1 { RoundedRectangle(cornerRadius: 22).fill(Color(hex: 0x282830)).padding(.horizontal, 6) }
                        }
                        .padding(.vertical, block.count > 1 ? 3 : 0)
                    }
                }
                .padding(.vertical, 6)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 28))
                .clipShape(RoundedRectangle(cornerRadius: 28))
            }
            .padding(.bottom, 18)
            .animation(.easeInOut(duration: 0.3), value: blocks.map(\.count))
        }
    }
}

struct RowView: View {
    let row: Row
    @Environment(Router.self) private var router
    @State private var flash = false
    private let prefs = Prefs.shared

    var body: some View {
        content
            .background(Color.white.opacity(flash ? 0.22 : 0))
            .opacity(row.blocked == nil ? 1 : 0.38)
            .task {
                guard router.highlight == row.title else { return }
                router.highlight = nil
                withAnimation(.easeInOut(duration: 0.45)) { flash = true }
                try? await Task.sleep(for: .seconds(2.4))
                withAnimation(.easeInOut(duration: 0.45)) { flash = false }
            }
    }

    @ViewBuilder private var content: some View {
        if let why = row.blocked {
            Button { Haptic.tap(); router.say(why) } label: { line { EmptyView() } }
                .buttonStyle(RowPress()).accessibilityHint(why)
        } else {
            switch row.kind {
            case .toggle(let pref):
                Button { Haptic.tick(); prefs.set(pref, !pref.on) } label: { line { MochySwitch(on: prefs.on(pref)) } }
                    .buttonStyle(RowPress())
                    .accessibilityAddTraits(.isToggle)
                    .accessibilityValue(prefs.on(pref) ? "On" : "Off")
                    .accessibilityIdentifier("switch-" + pref.rawValue)
            case .link(let action):
                Button { Haptic.tap(); action() } label: { line { Ic("navigate_next", 20).foregroundStyle(.white.opacity(0.5)) } }
                    .buttonStyle(RowPress())
                    .accessibilityIdentifier("row-" + row.title)
            case .slider(let pref, let range, let step, let label):
                let value = Binding(get: { prefs.number(pref) }, set: { prefs.set(pref, $0) })
                VStack(spacing: 6) {
                    line { Text(label(value.wrappedValue)).type(13, .bold).foregroundStyle(.white.opacity(0.7)) }
                    MochySlider(value: value, range: range, step: step)
                        .padding(.leading, 68).padding(.trailing, 20).padding(.bottom, 14)
                        .accessibilityLabel(row.title).accessibilityValue(label(value.wrappedValue))
                }
            case .options(let pref, let names):
                VStack(spacing: 0) {
                    line { EmptyView() }
                    Segments(names: names, selected: prefs.text(pref)) { prefs.set(pref, $0) }
                        .padding(.leading, 68).padding(.trailing, 20).padding(.bottom, 14)
                }
            case .note:
                line { EmptyView() }
            }
        }
    }

    private func line<End: View>(@ViewBuilder _ end: () -> End) -> some View {
        HStack(spacing: 16) {
            Circle().fill(Color(hex: 0xE5E5EA)).frame(width: 32, height: 32)
                .overlay { if !row.icon.isEmpty { Ic(row.icon, 16).foregroundStyle(Color(hex: 0x1C1C1E)) } }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).type(14.5, .semibold, em: -0.035).foregroundStyle(.white).multilineTextAlignment(.leading)
                if let detail = row.detail {
                    Text(detail).type(12, .medium, em: -0.03).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            end()
        }
        .padding(.horizontal, 20).padding(.vertical, 13)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

/// Mochy's slider: a thick bar that fills behind the finger.
struct MochySlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    var height: CGFloat = 8
    /// The finger has let go.
    var ended: () -> Void = {}
    @State private var held = false

    private var share: CGFloat { CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                Capsule().fill(.white).frame(width: max(height, geo.size.width * share))
            }
            .frame(height: held ? height + 6 : height)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4).onChanged { drag in
                held = true
                set(range.lowerBound + Double((drag.location.x / geo.size.width).clamped) * (range.upperBound - range.lowerBound))
            }.onEnded { _ in held = false; ended() })
            .animation(Motion.spring(0.8, 400), value: held)
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityAdjustableAction { direction in
            set(value + (direction == .increment ? 1 : -1) * max(step, (range.upperBound - range.lowerBound) / 20))
            ended()
        }
    }

    private func set(_ new: Double) {
        let stepped = step > 0 ? (new / step).rounded() * step : new
        let next = min(max(stepped, range.lowerBound), range.upperBound)
        if next != value { value = next; if step > 0 { Haptic.tick() } }
    }
}

extension CGFloat {
    var clamped: CGFloat { Swift.min(Swift.max(self, 0), 1) }
}

/// A capsule with two or more choices and a thumb that slides between them.
struct Segments: View {
    let names: [String]
    let selected: String
    let pick: (String) -> Void
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(names, id: \.self) { name in
                Button { Haptic.tick(); pick(name) } label: {
                    Text(name).type(13, .semibold, em: -0.03).foregroundStyle(.white.opacity(name == selected ? 1 : 0.55)).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background { if name == selected { Capsule().fill(Color(hex: 0x3E3E42)).matchedGeometryEffect(id: "thumb", in: space) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(name == selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color(hex: 0x232325), in: Capsule())
        .animation(Motion.spring(1, 400), value: selected)
    }
}

// MARK: Pages

@Observable
final class Fold { var amount: CGFloat = 0 }

/// The frame of every settings page: the title shrinks beside the round back button and the search bar folds into a round one.
/// Source: ui/component/SubSettingsScaffold.kt.
struct SettingsPage<Content: View>: View {
    let title: String
    /// The page that the back button leads to, where Mochy names it.
    var back: String?
    var searchable = false
    @ViewBuilder let content: (String) -> Content
    @State private var fold = Fold()
    @State private var query = ""
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content(query.trimmingCharacters(in: .whitespaces)) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, screen.top + 118 + (searchable ? 66 : 0))
                    .onGeometryChange(for: CGFloat.self) { (-$0.frame(in: .scrollView).minY / 90).clamped } action: { fold.amount = $0 }
            }
            .clearsBars()
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .top) { SettingsHeader(title: title, back: back, searchable: searchable, fold: fold, query: $query) }
            .ignoresSafeArea(edges: .top)
            .background(.black)
            .task {
                guard let wanted = router.highlight else { return }
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Motion.fade) { proxy.scrollTo(wanted, anchor: .center) }
            }
        }
    }
}

struct RoundIcon: View {
    let icon: String
    let label: String
    var size: CGFloat = 18
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Ic(icon, size).foregroundStyle(.white).frame(width: 40, height: 40).background(Color(hex: 0x2C2C2E), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(PressBounce())
        .accessibilityLabel(label)
    }
}

private struct SettingsHeader: View {
    let title: String
    let back: String?
    let searchable: Bool
    let fold: Fold
    @Binding var query: String
    /// The search bar has been pulled down over the folded header.
    @State private var dropped = false
    @FocusState private var typing: Bool
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let raw = dropped || typing ? 0 : fold.amount
        let t = raw * raw * (3 - 2 * raw)
        let dropBar = dropped && fold.amount > 0.5
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(0.95), location: 0), .init(color: .black.opacity(0.8), location: 0.55), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: screen.top + 92).opacity(Double(max(fold.amount, dropBar ? 1 : 0))).allowsHitTesting(false)
            RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }
                .accessibilityIdentifier("back")
                .opacity(dropBar ? 0 : 1)
                .offset(x: 20, y: screen.top + 12)
            if let back {
                Text(back).type(14, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.85)).frame(height: 40)
                    .offset(x: 72, y: screen.top + 12).opacity(Double(1 - t * 2.5)).accessibilityHidden(true)
            }
            Text(title).type(28, .bold).foregroundStyle(.white).lineLimit(1)
                .frame(height: 40, alignment: .leading)
                .scaleEffect(mix(1, 0.64, t), anchor: .leading)
                .softBlur(still ? 0 : sin(raw * .pi) * 7)
                .offset(x: mix(20, 74, t), y: screen.top + mix(64, 12, t))
                .opacity(dropBar ? 0 : 1)
                .accessibilityAddTraits(.isHeader)
            if searchable { search(t, dropBar) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.26), value: dropped)
        .onChange(of: typing) { _, now in if !now, query.isEmpty { dropped = false } }
    }

    private func search(_ t: CGFloat, _ dropBar: Bool) -> some View {
        let open = dropBar ? 0 : t
        let width = mix(screen.size.width - 40, 40, open)
        return HStack(spacing: 10) {
            Ic("searcb", 17).foregroundStyle(.white.opacity(0.9)).frame(width: 20)
            if open < 0.5 {
                TextField("Search settings", text: $query, prompt: Text("Search settings").foregroundStyle(.white.opacity(0.5)))
                    .type(16, .medium, em: -0.03).foregroundStyle(.white).focused($typing).autocorrectionDisabled().submitLabel(.search)
                    .opacity(Double(1 - open * 2.4))
                if !query.isEmpty {
                    Button { query = ""; if dropped { typing = false; dropped = false } } label: { Ic("close", 18).foregroundStyle(.white.opacity(0.6)).frame(width: 36, height: 44) }
                        .accessibilityLabel("Clear search")
                }
            }
        }
        .padding(.leading, mix(16, 10, open))
        .frame(width: width, height: mix(52, 40, open), alignment: .leading)
        .background(Color(hex: open > 0.5 ? 0x2C2C2E : 0x1C1C1E), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { if open > 0.5 { dropped = true }; typing = true }
        .offset(x: mix(20, screen.size.width - 60, open), y: screen.top + (dropBar ? 6 : mix(118, 12, open)))
        .accessibilityElement(children: open > 0.5 ? .ignore : .contain)
        .accessibilityLabel(open > 0.5 ? "Search" : "")
        .accessibilityAddTraits(open > 0.5 ? .isButton : [])
    }
}

/// A page made only of titled cards.
struct RowsPage: View {
    let title: String
    let sections: [RowSection]
    var body: some View {
        SettingsPage(title: title, searchable: true) { query in
            let shown = sections.filter { $0.rows.contains { $0.matches(query) } }
            if shown.isEmpty { NothingMatches(query: query) }
            ForEach(shown) { RowGroup(section: $0, query: query) }
        }
    }
}

struct NothingMatches: View {
    let query: String
    var body: some View {
        Text("Nothing matches “\(query)”.").type(15, .medium, em: -0.03).foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity).padding(.top, 40)
    }
}

// MARK: Sheets

/// The look of everything that slides up from below.
struct SheetFrame<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let title {
                    Text(title).type(20, .bold).foregroundStyle(.white).padding(.bottom, 14).accessibilityAddTraits(.isHeader)
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22).padding(.top, 30).padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .presentationDetents([.height(height), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Theme.sheet)
        .preferredColorScheme(.dark)
    }
}

/// One choice in a sheet, with a tick when it is the chosen one.
struct ChoiceRow: View {
    let title: String
    var detail: String?
    let chosen: Bool
    let action: () -> Void
    var body: some View {
        Button { Haptic.tick(); action() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).type(16, .semibold, em: -0.03).foregroundStyle(.white)
                    if let detail {
                        Text(detail).type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if chosen { Ic("check", 20).foregroundStyle(.white) }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(.white.opacity(chosen ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPress())
        .padding(.bottom, 8)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The dotted ground behind cards and drawings.
struct DotGrid: View {
    var step: CGFloat = 16
    var dot: CGFloat = 1.6
    var light = 0.09
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                for y in stride(from: step / 2, to: size.height, by: step) { dots.addEllipse(in: CGRect(x: x, y: y, width: dot, height: dot)) }
            }
            context.fill(dots, with: .color(.white.opacity(light)))
        }
        .accessibilityHidden(true)
    }
}
