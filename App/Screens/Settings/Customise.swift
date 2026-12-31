import SwiftUI
import UniformTypeIdentifiers

private enum Kit {
    static let card = Color(hex: 0x1C1C1E), row = Color(hex: 0x26262A), frame = Color(hex: 0x2B2B2D)
    static let art = LinearGradient(colors: [Color(hex: 0x636365), Color(hex: 0x3F3F41)], startPoint: .top, endPoint: .bottom)
    static let ink = Color.white.opacity(0.92), bone = Color.white.opacity(0.2), dim = Color.white.opacity(0.1)
    static let height: CGFloat = 187, width: CGFloat = 133
}

/// How Mochy looks and answers. Source: ui/screens/gesture/GestureScreen.kt and the files next to it.
struct CustomiseView: View {
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router
    @Environment(PlayerModel.self) private var player
    @State private var query = ""
    @FocusState private var typing: Bool
    private let prefs = Prefs.shared

    private enum Part: String, CaseIterable {
        case icons = "icons app launcher home screen mochy outline anime white black"
        case font = "font typeface ttf otf import system heading sub heading global bold italic light customizer"
        case corners = "rounded corners cover rounding radius square"
        case playlist = "playlist styles flow classic minimal header"
        case player = "player styles flagship poster timeline lyrics turntable ipod editor"
        case home = "home styles mochyy listen now hop in hero"
        case blur = "blur glass frosted progressive blur quality low high blur strength px"
        case element = "element blur lyrics cover zoom titles menus page swipes"
        case animation = "animation speed motion off faster slower curves spring bounce"
        case swipePage = "swipe a page to close back follow finger"
        case lyrics = "lyrics animation style 1 2 boring plain romanisation translation floating hangul"
        case topBar = "top bar on player hide top bar status clock battery"
        case bottomBar = "bottom bar on player hide bottom bar home indicator"
        case gesture = "gesture swipe left right songs buttons player close down open with your finger"

        /// Mochy's names of the settings in this part, for jumping here from elsewhere.
        func holds(_ row: String) -> Bool { rawValue.localizedStandardContains(row) }
        func matches(_ query: String) -> Bool { query.split(separator: " ").allSatisfy { rawValue.localizedStandardContains($0) } }
    }

    var body: some View {
        let shown = Part.allCases.filter { $0.matches(query) }
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back").padding(.bottom, 14)
                    Text("Customize").type(34, .bold, em: -0.04).foregroundStyle(.white).accessibilityAddTraits(.isHeader).padding(.bottom, 16)
                    TextField("Search settings", text: $query, prompt: Text("Search settings").foregroundStyle(.white.opacity(0.5)))
                        .type(16, .medium, em: -0.03).foregroundStyle(.white).focused($typing).autocorrectionDisabled().submitLabel(.search)
                        .padding(.horizontal, 20).frame(height: 52).background(Kit.card, in: Capsule()).padding(.bottom, 18)
                    if shown.isEmpty {
                        Text("Nothing here matches “\(query)”. Try another word.").type(15, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6))
                    }
                    ForEach(shown, id: \.self) { part in
                        if part != shown.first { Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.top, 18).padding(.bottom, 20) }
                        section(part).modifier(Highlight(holds: part.holds)).id(part)
                    }
                }
                .padding(.horizontal, 20).padding(.top, screen.top + 12)
            }
            .clearsBars()
            .scrollDismissesKeyboard(.immediately)
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) { TopFade() }
            .background(.black)
            .task {
                guard let row = router.highlight, let part = Part.allCases.first(where: { $0.holds(row) }) else { return }
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Motion.fade) { proxy.scrollTo(part, anchor: .center) }
            }
        }
    }

    @ViewBuilder private func section(_ part: Part) -> some View {
        switch part {
        case .icons: IconsCard()
        case .font: FontCard()
        case .corners: corners
        case .playlist:
            StylePager(title: "Playlist styles", names: ["Flow", "Classic", "Minimal"], pref: .playlistStyle) { PlaylistPreview(style: $0) }
        case .player: playerStyles
        case .home:
            StylePager(title: "Home styles", names: ["Mochyy", "Listen now", "Hop in"], pref: .homeStyle) { HomePreview(style: $0) }
        case .blur: blur
        case .element:
            EffectCard(title: "Element blur", pref: .elementBlur) { ElementPreview() } more: { Caption("Lyrics, cover zoom, titles, menus and page swipes") }
        case .animation: animation
        case .swipePage: EffectCard(title: "Swipe a page to close", pref: .swipeToClose, floating: true) { PagePreview() } more: { EmptyView() }
        case .lyrics: lyrics
        case .topBar:
            EffectCard(title: "Top Bar on player", pref: .hideTopBar, inverted: true) { TopBarPreview() } more: {
                Caption("The clock and icons over the open player. Off, every player style runs to the top of the screen")
            }
        case .bottomBar:
            EffectCard(title: "Bottom Bar on player", pref: .hideBottomBar, inverted: true, floating: true) { BottomBarPreview() } more: {
                Caption("The iPhone's home bar under the open player. Off, it fades away until you touch the screen")
            }
        case .gesture: gestures
        }
    }

    // MARK: Parts

    private var corners: some View {
        let radius = prefs.number(.corners)
        return VStack(spacing: 11) {
            ZStack(alignment: .topLeading) {
                Swatch(radius: CGFloat(radius))
                CardTitle(title: "Rounded\ncorners", changed: abs(radius - 25) >= 0.5) { prefs.reset(.corners) }
                Text("\(Int(radius.rounded()))px").type(32, .bold, em: -0.045).foregroundStyle(.white)
                    .padding(.leading, 22).padding(.bottom, 24).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 186).frame(maxWidth: .infinity, alignment: .leading)
            .background(Kit.card).clipShape(RoundedRectangle(cornerRadius: 22))
            SliderCard(title: "customize it", low: "square", high: "more rounded", pref: .corners, range: 0...45)
        }
    }

    private var playerStyles: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Haptic.tap()
                if player.current == nil { router.say("Play a song first to open player customisation") } else { player.expanded = true; router.styles = true }
            } label: {
                StyleCard(title: "Player styles", name: prefs.text(.playerStyle).isEmpty ? PlayerStyle.poster.rawValue : prefs.text(.playerStyle), chosen: false) {
                    PlayerPreview(style: prefs.text(.playerStyle))
                }
            }
            .buttonStyle(PressBounce(scale: 0.97)).accessibilityIdentifier("open-styles")
            Caption("tap to go into customisation", 0.45)
        }
    }

    private var blur: some View {
        let on = prefs.on(.blur)
        return VStack(spacing: 11) {
            EffectCard(title: "Blur", pref: .blur, width: 104, reset: [.blur, .progressiveBlur, .blurStrength]) { BlurPreview() } more: {
                VStack(spacing: 8) {
                    Button { Haptic.tick(); prefs.set(.progressiveBlur, !Pref.progressiveBlur.on) } label: {
                        HStack {
                            Text("Progressive blur").type(11, .semibold, em: -0.02)
                            Spacer()
                            MochySwitch(on: prefs.on(.progressiveBlur)).scaleEffect(0.72).frame(width: 38, height: 24)
                        }
                        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
                        .background(Kit.row, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain).accessibilityValue(prefs.on(.progressiveBlur) ? "On" : "Off").accessibilityIdentifier("switch-progressiveBlur")
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Blur quality").type(11, .semibold, em: -0.02)
                        MiniSegments(names: ["Low", "Medium", "High"], selected: "High") { _ in router.say("iPhone always blurs in full quality.") }
                    }
                    .opacity(0.45)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Kit.row, in: RoundedRectangle(cornerRadius: 14))
                }
                .foregroundStyle(.white).opacity(on ? 1 : 0.45).disabled(!on)
            }
            SliderCard(title: "Blur strength", low: "10px", high: "50px", pref: .blurStrength, range: 10...50, step: 1) { "\(Int($0))px" }
                .opacity(on ? 1 : 0.45).disabled(!on)
        }
    }

    private var animation: some View {
        let on = prefs.on(.animation), speed = prefs.number(.animationSpeed), stops = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
        let place = Binding(get: { Double(stops.firstIndex { $0 >= speed - 0.01 } ?? 2) }, set: { prefs.set(.animationSpeed, stops[Int($0)]) })
        return VStack(spacing: 11) {
            EffectCard(title: "Animation", pref: .animation, value: on ? speed.formatted() + "x" : "Off") { SlidePreview() } more: {
                Caption(speed == 1 ? "Follows your phone's animation speed" : "On top of your phone's animation speed")
            }
            SliderBox(title: "Animation speed", value: speed.formatted() + "x", low: "slower", high: "faster") { ThinSlider(value: place, range: 0...6, step: 1) }
                .opacity(on ? 1 : 0.45).disabled(!on)
            CurvesCard()
        }
    }

    private var lyrics: some View {
        VStack(alignment: .leading, spacing: 11) {
            StylePager(title: "Lyrics\nAnimation", names: ["Style 1", "Style 2", "Boring", "Plain"], pref: .lyricsStyle) { LyricsPreview(style: $0) }
            VStack(spacing: 0) {
                LabLine(title: "Romanisation", pref: .romanize)
                LabLine(title: "Romanisation as the main line", pref: .romanizeMain, enabled: prefs.on(.romanize))
                LabLine(title: "Readings in Hangul (Japanese, Chinese)", why: "iPhone can spell songs in Latin letters, but not in Hangul.")
                LabLine(title: "Translation", why: "Mochy translates lyrics through servers that need an account, so this app leaves it out.")
                LabLine(title: "Floating lyrics", why: "iPhone doesn't let an app draw over other apps.")
            }
            .padding(20).background(Kit.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var gestures: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gesture").type(24, .bold).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            card("Swipe right") {
                SwipePreview(actions: [SwipeAction(.swipeRight), SwipeAction(.swipeRightFar)], right: true)
                ActionPicker(label: "Full swipe", pref: .swipeRight, other: .swipeRightFar)
                ActionPicker(label: "Second button", pref: .swipeRightFar, other: .swipeRight)
            }
            card("Swipe left") {
                SwipePreview(actions: [SwipeAction(.swipeLeft)], right: false)
                ActionPicker(label: "Full swipe", pref: .swipeLeft)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Player").type(20, .bold, em: -0.02).foregroundStyle(.white)
                Text("How the open player answers your swipes").type(13, .medium, em: 0).foregroundStyle(Theme.secondary).padding(.top, 2).padding(.bottom, 14)
                LabLine(title: "Swipe down anywhere to close", pref: .swipeDown)
                LabLine(title: "Open with your finger", pref: .followFinger)
            }
            .padding(20).background(Kit.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).type(20, .bold, em: -0.02).foregroundStyle(.white)
            content()
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

// MARK: Shared pieces

/// Draws a ring around the part another page sent the user to.
private struct Highlight: ViewModifier {
    let holds: (String) -> Bool
    @Environment(Router.self) private var router
    @State private var lit = false
    func body(content: Content) -> some View {
        content
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(lit ? 0.9 : 0), lineWidth: 2).allowsHitTesting(false) }
            .task {
                guard let row = router.highlight, holds(row) else { return }
                try? await Task.sleep(for: .seconds(0.7))
                router.highlight = nil
                withAnimation(.easeOut(duration: 0.22)) { lit = true }
                try? await Task.sleep(for: .seconds(0.4))
                withAnimation(.easeOut(duration: 0.9)) { lit = false }
            }
    }
}

private struct Caption: View {
    let text: String
    let shade: Double
    init(_ text: String, _ shade: Double = 0.5) { self.text = text; self.shade = shade }
    var body: some View { Text(text).type(10, .medium, em: -0.01).foregroundStyle(.white.opacity(shade)).fixedSize(horizontal: false, vertical: true) }
}

private struct CardTitle: View {
    let title: String
    var changed = false
    var reset: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            Text(title).type(15, .semibold, em: -0.03).lineSpacing(-3).foregroundStyle(.white.opacity(0.9))
            if let reset {
                Button { Haptic.tap(); reset() } label: { Ic("refresh", 18).foregroundStyle(.white.opacity(changed ? 0.8 : 0.25)).frame(width: 34, height: 34).contentShape(Rectangle()) }
                    .buttonStyle(PressBounce()).disabled(!changed).offset(y: -9).accessibilityLabel("Reset to default")
            }
        }
        .padding(.leading, 22).padding(.top, 22)
    }
}

/// A 3 point line that fills behind the finger.
struct ThinSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 0.0

    var body: some View {
        GeometryReader { geo in
            let share = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)).clamped
            Capsule().fill(.white.opacity(0.2)).frame(height: 3)
                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(3, geo.size.width * share), height: 3) }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4).onChanged { set(range.lowerBound + Double(($0.location.x / geo.size.width).clamped) * (range.upperBound - range.lowerBound)) })
                .simultaneousGesture(SpatialTapGesture().onEnded { set(range.lowerBound + Double(($0.location.x / geo.size.width).clamped) * (range.upperBound - range.lowerBound)) })
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityValue(value.formatted(.number.precision(.fractionLength(0...1))))
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 1 : -1) * max(step, (range.upperBound - range.lowerBound) / 20)) }
    }

    private func set(_ new: Double) {
        let next = min(max(step > 0 ? (new / step).rounded() * step : new, range.lowerBound), range.upperBound)
        guard next != value else { return }
        let notch = step >= 1 && range.upperBound < 10 ? 1.0 : 5
        if (next / notch).rounded() != (value / notch).rounded() { Haptic.tick() }
        value = next
    }
}

private struct SliderBox<Slider: View>: View {
    let title: String
    var value: String?
    let low: String
    let high: String
    @ViewBuilder let slider: Slider
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).type(13, .bold, em: -0.03).foregroundStyle(.white)
                Spacer()
                if let value { Text(value).type(13, .bold, em: -0.03).foregroundStyle(.white.opacity(0.7)) }
            }
            slider.accessibilityLabel(title)
            HStack { Text(low); Spacer(); Text(high) }.type(9, .medium, em: -0.01).foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 12)
        .background(Kit.card, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct SliderCard: View {
    let title: String
    let low: String
    let high: String
    let pref: Pref
    let range: ClosedRange<Double>
    var step = 0.0
    var label: ((Double) -> String)?
    private let prefs = Prefs.shared
    var body: some View {
        SliderBox(title: title, value: label?(prefs.number(pref)), low: low, high: high) {
            ThinSlider(value: Binding(get: { prefs.number(pref) }, set: { prefs.set(pref, $0) }), range: range, step: step)
        }
    }
}

private struct MiniSegments: View {
    let names: [String]
    let selected: String
    let pick: (String) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 0) {
            ForEach(names, id: \.self) { name in
                Button { Haptic.tick(); pick(name) } label: {
                    Text(name).type(11, .semibold, em: -0.02).foregroundStyle(name == selected ? .black : .white).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 20)
                        .background { if name == selected { Capsule().fill(.white).matchedGeometryEffect(id: "thumb", in: space) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(name == selected ? .isSelected : [])
            }
        }
        .padding(2).background(Kit.card, in: Capsule())
        .animation(Motion.spring(0.82, 520), value: selected)
    }
}

/// The dark window at the right of a card that shows what a setting does.
private struct Window<Content: View>: View {
    var width = Kit.width
    var floating = false
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(width: width).frame(maxHeight: .infinity, alignment: .topLeading)
            .background(Kit.frame)
            .overlay {
                if !floating { LinearGradient(stops: [.init(color: .clear, location: 0.72), .init(color: Kit.card, location: 1)], startPoint: .top, endPoint: .bottom) }
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, bottomLeadingRadius: floating ? 15 : 0, bottomTrailingRadius: floating ? 15 : 0, topTrailingRadius: 15))
            .padding(.trailing, 18).padding(.bottom, floating ? 18 : 0)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct StyleCard<Preview: View>: View {
    let title: String
    let name: String
    let chosen: Bool
    @ViewBuilder let preview: Preview
    var body: some View {
        ZStack(alignment: .topLeading) {
            Window { preview }.padding(.top, 23).frame(maxWidth: .infinity, alignment: .trailing)
            CardTitle(title: title)
            Text(name).type(32, .bold, em: -0.045).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.leading, 22).padding(.bottom, 24).padding(.trailing, Kit.width + 28)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: Kit.height)
        .background(Kit.card).clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(chosen ? 0.9 : 0), lineWidth: 2) }
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .animation(.easeInOut(duration: 0.22), value: chosen)
    }
}

/// Cards to swipe through. The one with the ring is in use.
private struct StylePager<Preview: View>: View {
    let title: String
    let names: [String]
    let pref: Pref
    @ViewBuilder let preview: (String) -> Preview
    @State private var page: String?
    private let prefs = Prefs.shared

    var body: some View {
        let chosen = prefs.text(pref)
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 16) {
                    ForEach(names, id: \.self) { name in
                        Button {
                            if name != chosen { Haptic.tick(); prefs.set(pref, name) }
                            withAnimation(Motion.fade) { page = name }
                        } label: { StyleCard(title: title, name: name, chosen: name == chosen) { preview(name) } }
                            .buttonStyle(PressBounce(scale: 0.97))
                            .containerRelativeFrame(.horizontal) { width, _ in width - 44 }
                            .accessibilityLabel(name).accessibilityAddTraits(name == chosen ? .isSelected : []).accessibilityIdentifier("style-" + name)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .padding(.horizontal, -20)
            Caption("swipe, then tap one to use it", 0.45)
        }
        .onAppear { page = chosen }
    }
}

private struct EffectCard<Preview: View, More: View>: View {
    let title: String
    let pref: Pref
    /// The switch shows the opposite of what is stored.
    var inverted = false
    var value: String?
    var width = Kit.width
    var floating = false
    var reset: [Pref] = []
    @ViewBuilder let preview: Preview
    @ViewBuilder let more: More
    private let prefs = Prefs.shared

    var body: some View {
        let on = prefs.on(pref) != inverted
        ZStack(alignment: .topLeading) {
            Window(width: width, floating: floating) { preview }.padding(.top, 58).frame(maxWidth: .infinity, alignment: .trailing)
            CardTitle(title: title, changed: reset.contains(where: prefs.differs),
                      reset: reset.isEmpty ? nil : { reset.forEach { prefs.reset($0) } })
            Button { Haptic.tick(); prefs.set(pref, !pref.on) } label: { MochySwitch(on: on) }
                .buttonStyle(.plain).padding(.top, 16).padding(.trailing, 18).frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(title).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle).accessibilityIdentifier("switch-" + pref.rawValue)
            more.padding(.leading, 22).padding(.top, 52).padding(.trailing, width + 30)
            if let value {
                Text(value).type(32, .bold, em: -0.045).foregroundStyle(.white).padding(.leading, 22).padding(.bottom, 24).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(height: Kit.height)
        .background(Kit.card).clipShape(RoundedRectangle(cornerRadius: 22))
    }
}

/// One switch in a card of several.
private struct LabLine: View {
    let title: String
    var pref: Pref?
    var enabled = true
    var why: String?
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    var body: some View {
        let on = pref.map(prefs.on) ?? false
        Button {
            if let why { Haptic.tap(); router.say(why) } else if let pref { Haptic.tick(); prefs.set(pref, !pref.on) }
        } label: {
            HStack(spacing: 12) {
                Text(title).type(15, .semibold, em: -0.03).foregroundStyle(.white).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                MochySwitch(on: on)
            }
            .padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled && why == nil ? 1 : 0.38)
        .accessibilityAddTraits(.isToggle).accessibilityValue(on ? "On" : "Off").accessibilityHint(why ?? "")
        .accessibilityIdentifier("switch-" + (pref?.rawValue ?? title))
    }
}

// MARK: Icons

/// The app icons Mochy comes with. Source: utils/AppIcons.kt.
private struct IconsCard: View {
    private static let colors: [(String, UInt32)] = [("Red", 0xE5484D), ("Orange", 0xF76B15), ("Yellow", 0xFFC53D), ("Green", 0x46A758), ("Teal", 0x12A594), ("Sky", 0x68DDFD),
                                                     ("Blue", 0x0090FF), ("Indigo", 0x3E63DD), ("Purple", 0x8E4EC6), ("Pink", 0xE93D82), ("Graphite", 0x2E3135), ("Cream", 0xF1E7D0)]
    private static let families: [(id: String, title: String, icons: [(String, String)])] = [
        ("Mark", "Mochy", [("MarkDefault", "Default"), ("MarkWhite", "White"), ("MarkBlack", "Black"), ("MarkMaterial", "Material u")]),
        ("Outline", "Mochy outline", [("OutlineDefault", "Outline"), ("OutlineWhite", "White"), ("OutlineBlack", "Black"), ("OutlineMaterial", "Material u")]),
        ("Anime", "Anime Mochy", [("AnimeWhite", "Mochy white"), ("AnimeBlack", "Mochy dark"), ("AnimeMaterial", "Mochy material u")]),
    ]
    @State private var icon = UIApplication.shared.alternateIconName ?? "MarkDefault"
    @State private var open = false
    @State private var customizing: String?
    @State private var custom: [String: String] = [:]
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { Haptic.tap(); withAnimation(Motion.fade) { open.toggle() } } label: {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Icons").type(15, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.9))
                    HStack(spacing: 16) {
                        art(icon, chosen: true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name(icon)).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                            Caption(Self.families.first { icon.hasPrefix($0.id) }?.title ?? "Mochy")
                        }
                        Spacer(minLength: 0)
                        Ic("expand_more", 22).foregroundStyle(.white.opacity(0.8)).rotationEffect(.degrees(open ? 180 : 0)).frame(width: 34, height: 34).background(.white.opacity(0.08), in: Circle())
                    }
                }
                .padding(.horizontal, 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? "Show fewer icons" : "Show all icons").accessibilityIdentifier("icons")
            if open {
                ForEach(Self.families, id: \.id) { row($0) }
                Caption("Your home screen can take a few seconds to show the new icon.", 0.45).padding(.horizontal, 22).padding(.top, 16)
            }
        }
        .padding(.top, 22).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Kit.card).clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func row(_ family: (id: String, title: String, icons: [(String, String)])) -> some View {
        let color = custom[family.id] ?? Self.colors.first { icon == family.id + $0.0 }?.0 ?? "Red"
        return VStack(alignment: .leading, spacing: 10) {
            Caption(family.title).padding(.horizontal, 22).padding(.top, 18)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(family.icons, id: \.0) { id, title in
                        tile(id) { Text(title).type(10, .medium, em: -0.01).foregroundStyle(.white.opacity(icon == id ? 0.95 : 0.6)).lineLimit(1) }
                    }
                    tile(family.id + color) {
                        let on = customizing == family.id
                        Button { Haptic.tap(); withAnimation(Motion.fade) { customizing = on ? nil : family.id } } label: {
                            Text("Customize").type(10, .medium, em: -0.01).foregroundStyle(on ? .black : .white.opacity(0.85)).fixedSize()
                                .padding(.horizontal, 9).padding(.vertical, 4).background(.white.opacity(on ? 0.9 : 0.1), in: Capsule())
                        }
                        .buttonStyle(PressBounce())
                    }
                }
                .padding(.horizontal, 22)
            }
            .scrollIndicators(.hidden)
            if customizing == family.id {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(Self.colors, id: \.0) { name, hex in
                        Button { custom[family.id] = name; choose(family.id + name) } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 30, height: 30)
                                .overlay { Circle().strokeBorder(.white.opacity(name == color ? 0.9 : 0.12), lineWidth: name == color ? 2 : 1) }
                        }
                        .buttonStyle(PressBounce(scale: 0.9)).accessibilityLabel(name)
                    }
                }
                .padding(.horizontal, 22).padding(.top, 6)
            }
        }
    }

    private func tile<Label: View>(_ id: String, @ViewBuilder _ label: () -> Label) -> some View {
        VStack(spacing: 8) {
            Button { choose(id) } label: { art(id, chosen: icon == id) }.buttonStyle(PressBounce(scale: 0.94)).accessibilityLabel(name(id) + " icon")
            label()
        }
        .frame(width: 76)
    }

    private func art(_ id: String, chosen: Bool) -> some View {
        Image("mochy/icon" + id).resizable().frame(width: 66, height: 66).clipShape(RoundedRectangle(cornerRadius: 17.8))
            .overlay { RoundedRectangle(cornerRadius: 17.8).strokeBorder(.white.opacity(chosen ? 0.9 : 0.12), lineWidth: chosen ? 2 : 1) }
    }

    private func name(_ id: String) -> String {
        for family in Self.families {
            if let found = family.icons.first(where: { $0.0 == id }) { return found.1 }
            if id.hasPrefix(family.id) { return String(id.dropFirst(family.id.count)) }
        }
        return "Default"
    }

    private func choose(_ id: String) {
        guard id != icon else { return }
        Haptic.tick()
        let before = icon
        icon = id
        UIApplication.shared.setAlternateIconName(id == "MarkDefault" ? nil : id) { error in
            Task { @MainActor in if error != nil { icon = before; router.say("iPhone refused the new icon") } }
        }
    }
}

// MARK: Font

private struct FontCard: View {
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var still
    private let prefs = Prefs.shared
    private static let looks: [(String, Inter)] = [("Inter", .bold), ("New York", .bold), ("Inter", .light), ("SF Rounded", .bold), ("SF Mono", .medium)]

    var body: some View {
        Button { Haptic.tap(); router.sheet = .font } label: {
            HStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 1.6)) { time in
                    let look = Self.looks[still ? 0 : Int(time.date.timeIntervalSinceReferenceDate / 1.6) % Self.looks.count]
                    Text("Aa").font(AppFont.named(look.0, 46, look.1)).tracking(-2).foregroundStyle(.white).id(look.0 + look.1.rawValue).transition(.blurReplace)
                        .animation(.easeInOut(duration: 0.4), value: look.0 + look.1.rawValue)
                }
                .frame(width: 104, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Open font\ncustomizer").type(15, .semibold, em: -0.03).foregroundStyle(.white)
                    Caption(AppFont.name(.global))
                }
                .padding(.leading, 12)
                Spacer(minLength: 0)
                Ic("navigate_next", 20).foregroundStyle(.white.opacity(0.8)).frame(width: 34, height: 34).background(.white.opacity(0.08), in: Circle())
            }
            .padding(.horizontal, 22).frame(height: 104).background(Kit.card, in: RoundedRectangle(cornerRadius: 22)).contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.98))
        .accessibilityLabel("Open font customizer").accessibilityIdentifier("open-fonts")
    }
}

/// Source: FontCustomizerSheet.kt.
struct FontSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @State private var choosing: AppFont.Role?
    @State private var importing: AppFont.Role?
    @State private var pickingFile = false
    @State private var problem: String?
    private let prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preview.padding(.horizontal, 20).padding(.top, 32).padding(.bottom, 16)
            ScrollView {
                VStack(spacing: 12) {
                    if let problem { Text(problem).type(12, .medium, em: 0).foregroundStyle(Color(hex: 0xFF6961)).frame(maxWidth: .infinity, alignment: .leading) }
                    ForEach(AppFont.Role.allCases, content: card)
                }
                .padding(.horizontal, 20).padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            Button { Haptic.tap(); dismiss() } label: {
                Text("Done").type(15, .semibold, em: -0.03).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: 0x4A4A4C), in: Capsule())
            }
            .buttonStyle(PressBounce(scale: 0.97)).padding(.horizontal, 20).padding(.vertical, 8).accessibilityIdentifier("font-done")
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).presentationCornerRadius(34).presentationBackground(Color(hex: 0x0E0E10))
        .preferredColorScheme(.dark)
        .sheet(item: $choosing) { picker($0) }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.font]) { result in
            guard let role = importing else { return }
            do { prefs.set(role.font, try AppFont.add(result.get())); problem = nil } catch { problem = error.localizedDescription }
        }
    }

    private var preview: some View {
        let songs = Array((library.recent.isEmpty ? library.tracks : library.recent).prefix(4))
        return VStack(alignment: .leading, spacing: 2) {
            Text("Hello").type(32, .bold, em: -0.04).foregroundStyle(.white)
            Text("Recently played").type(19, .bold, em: -0.03).foregroundStyle(.white.opacity(0.78)).padding(.bottom, 12)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    if songs.isEmpty { sample(nil, "Midnight Echoes", "Mochy Mix"); sample(nil, "Velvet Horizon", "Night Drive"); sample(nil, "Soft Static", "Lo-Fi Sessions") }
                    ForEach(songs) { sample($0.cover, $0.title, $0.artist) }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -20)
        }
    }

    private func sample(_ cover: Cover?, _ title: String, _ artist: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Group {
                if let cover { CoverImage(cover) } else { Color(hex: 0xD9D9D9).overlay { Ic("music_note", 34).foregroundStyle(.black.opacity(0.25)) } }
            }
            .frame(width: 102, height: 102).clipShape(RoundedRectangle(cornerRadius: min(max(Theme.cardCorner, 10), 20))).padding(.bottom, 4)
            Text(title).type(13, .semibold, em: -0.02).foregroundStyle(.white)
            Text(artist).type(11, .medium, em: -0.01).foregroundStyle(.white.opacity(0.56))
        }
        .lineLimit(1).frame(width: 102, alignment: .leading)
    }

    private func card(_ role: AppFont.Role) -> some View {
        let own = prefs.text(role.font), name = AppFont.name(role), styles = [role.bold, role.light, role.italic]
        let changed = own != (role == .global ? "Inter" : AppFont.follow) || styles.contains { prefs.on($0) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(role.rawValue).font(AppFont.font(role, role == .heading ? 24 : role == .sub ? 17 : 13, .bold)).tracking(-0.5).foregroundStyle(.white)
                Spacer()
                Button { Haptic.tap(); prefs.reset(role.font, role.bold, role.light, role.italic) } label: {
                    Ic("refresh", 14).foregroundStyle(changed ? Color(hex: 0x0B0B0C) : .white.opacity(0.35)).frame(width: 26, height: 26)
                        .background(changed ? Color(hex: 0xD9D9D9) : .white.opacity(0.16), in: Circle())
                }
                .disabled(!changed).accessibilityLabel("Reset \(role.rawValue) font")
            }
            .padding(.bottom, 12)
            Button { Haptic.tap(); choosing = role } label: {
                HStack {
                    Text(own == AppFont.follow ? "\(name) · Global" : name).font(AppFont.named(name, 13, .medium)).foregroundStyle(.white)
                    Spacer()
                    Ic("expand_more", 18).foregroundStyle(.white.opacity(0.65))
                }
                .padding(.horizontal, 12).frame(minHeight: 38)
                .background(Color(hex: 0x232327), in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.07), lineWidth: 1) }
            }
            .buttonStyle(PressBounce(scale: 0.99)).accessibilityIdentifier("font-" + role.rawValue)
            HStack(spacing: 8) {
                chip("B", "Bold", .custom(Inter.bold.rawValue, size: 14), role.bold)
                // Mochy's Inter has no italic.
                if name != "Inter" { chip("i", "Italic", .system(size: 15, weight: .medium, design: .serif).italic(), role.italic) }
                chip("L", "Light", .custom(Inter.light.rawValue, size: 14), role.light)
            }
            .padding(.top, 10)
        }
        .padding(16)
        .background(Color(hex: 0x161618), in: RoundedRectangle(cornerRadius: 20)).overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.05), lineWidth: 1) }
    }

    private func chip(_ glyph: String, _ label: String, _ font: Font, _ pref: Pref) -> some View {
        let on = prefs.on(pref)
        return Button { Haptic.tick(); prefs.set(pref, !on) } label: {
            Text(glyph).font(font).foregroundStyle(on ? Color(hex: 0x0B0B0C) : .white.opacity(0.72)).frame(width: 32, height: 32)
                .background(Color(hex: on ? 0xE6E6E8 : 0x232327), in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(on ? 0 : 0.07), lineWidth: 1) }
        }
        .buttonStyle(PressBounce()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func picker(_ role: AppFont.Role) -> some View {
        SheetFrame(title: role.rawValue + " font") {
            ChoiceRow(title: "Import font", detail: "Choose a .ttf or .otf file up to 32 MB.", chosen: false) {
                importing = role
                choosing = nil
                // The file picker can only open once this sheet has left.
                Task { try? await Task.sleep(for: .milliseconds(600)); pickingFile = true }
            }
            if role != .global { option(role, AppFont.follow, "Same as Global", prefs.text(.fontGlobal)) }
            ForEach(AppFont.builtIn, id: \.self) { option(role, $0, $0, "Built-in") }
            ForEach(AppFont.imported, id: \.self) { name in
                HStack {
                    option(role, name, name, "Custom")
                    Button { Haptic.tap(); AppFont.remove(name); choosing = nil } label: { Ic("delete", 18).foregroundStyle(.white.opacity(0.65)).frame(width: 40, height: 40) }.accessibilityLabel("Delete \(name)")
                }
            }
        }
    }

    private func option(_ role: AppFont.Role, _ id: String, _ title: String, _ detail: String) -> some View {
        let on = prefs.text(role.font) == id
        return Button { Haptic.tick(); prefs.set(role.font, id); choosing = nil } label: {
            HStack(spacing: 12) {
                Text("Aa").font(AppFont.named(id == AppFont.follow ? prefs.text(.fontGlobal) : id, 16, .bold)).frame(width: 36, height: 36).background(Color(hex: 0x232327), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(AppFont.named(id == AppFont.follow ? prefs.text(.fontGlobal) : id, 15, .semibold))
                    Text(detail).type(12, .medium, em: -0.01).foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                if on { Ic("check", 18) }
            }
            .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        }
        .buttonStyle(RowPress()).padding(.bottom, 8).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Curves

private struct CurveShape: Shape {
    let curve: MotionCurve
    func path(in r: CGRect) -> Path {
        var path = Path()
        for i in 0...32 {
            let t = Double(i) / 32, point = CGPoint(x: r.minX + r.width * CGFloat(t), y: r.maxY - r.height * CGFloat(curve.value(t)))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

private struct CurvesCard: View {
    @State private var open: MotionGroup?
    private let prefs = Prefs.shared

    var body: some View {
        let _ = prefs.list(.curves)
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("Animation curves").type(15, .semibold, em: -0.03).foregroundStyle(.white); Spacer(); Ic("navigate_next", 18).foregroundStyle(.white.opacity(0.6)) }
            HStack(spacing: 0) {
                ForEach(MotionGroup.allCases) { group in
                    Button { Haptic.tap(); open = group } label: {
                        VStack(spacing: 8) {
                            CurveShape(curve: group.preset?.curve ?? group.normal).stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 28, height: 19)
                            Text(group.rawValue).type(9, .medium, em: -0.01).foregroundStyle(.white.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(PressBounce()).accessibilityLabel("\(group.rawValue): \(group.preset?.name ?? "Default")").accessibilityIdentifier("curve-" + group.rawValue)
                }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .background(Kit.card, in: RoundedRectangle(cornerRadius: 20))
        .sheet(item: $open) { CurveSheet(group: $0) }
    }
}

private struct CurveSheet: View {
    let group: MotionGroup
    @State private var moved = false
    private let prefs = Prefs.shared

    var body: some View {
        let _ = prefs.list(.curves)
        let now = group.preset?.name
        SheetFrame(title: group.rawValue) {
            Capsule().fill(Kit.dim).frame(height: 2)
                .overlay(alignment: moved ? .trailing : .leading) { Circle().fill(.white).frame(width: 26, height: 26) }
                .frame(height: 60).padding(.horizontal, 12)
                .background(Kit.frame, in: RoundedRectangle(cornerRadius: 18)).padding(.bottom, 14).accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                option("Default", group.normal, now == nil) { group.choose(nil) }
                ForEach(MotionGroup.presets, id: \.name) { preset in option(preset.name, preset.curve, now == preset.name) { group.choose(preset.name) } }
            }
        }
    }

    private func option(_ name: String, _ curve: MotionCurve, _ on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); pick(); withAnimation(curve.animation) { moved.toggle() } } label: {
            VStack(spacing: 12) {
                CurveShape(curve: curve).stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 34, height: 24)
                Text(name).type(11, .semibold, em: -0.02).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, 8).frame(maxWidth: .infinity, minHeight: 82).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(on ? 0.9 : 0), lineWidth: 2) }
        }
        .buttonStyle(PressBounce(scale: 0.96)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: Swiping songs

private struct ActionPicker: View {
    let label: String
    let pref: Pref
    /// The setting that must not hold the same action.
    var other: Pref?
    @Environment(Router.self) private var router
    private let prefs = Prefs.shared

    var body: some View {
        let _ = prefs.text(pref)
        let action = SwipeAction(pref)
        VStack(alignment: .leading, spacing: 8) {
            Text(label).type(14, .semibold, em: 0).foregroundStyle(Theme.secondary).padding(.leading, 2)
            HStack(spacing: 10) {
                Ic(action.icon, 22).foregroundStyle(.white).frame(width: 55, height: 44).background(action.color, in: Capsule())
                Menu {
                    ForEach(SwipeAction.allCases) { choice in
                        Button {
                            if let other, SwipeAction(other) == choice { prefs.set(other, action.rawValue) }
                            prefs.set(pref, choice.rawValue)
                        } label: { if choice == action { Label(choice.rawValue, systemImage: "checkmark") } else { Text(choice.rawValue) } }
                    }
                    Button("Download") { router.say("This app doesn't download songs. Import your own files instead.") }
                } label: {
                    HStack {
                        Text(action.rawValue).type(15, .semibold, em: -0.03).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Ic("expand_more", 18).opacity(0.65)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 48).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel("\(label): \(action.rawValue)").accessibilityIdentifier("pick-" + pref.rawValue)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: action)
    }
}

/// A row that swipes itself, again and again.
private struct SwipePreview: View {
    let actions: [SwipeAction]
    let right: Bool
    private enum Step: CaseIterable { case rest, open, full, back }
    var body: some View {
        PhaseAnimator(Step.allCases) { step in
            let pulled: CGFloat = switch step { case .rest, .back: 0; case .open: CGFloat(actions.count) * 63 + 8; case .full: 212 }
            row.offset(x: right ? pulled : -pulled)
                .background(alignment: right ? .leading : .trailing) {
                    HStack(spacing: 8) {
                        ForEach(right ? actions : actions.reversed()) { action in
                            let first = action == actions.first
                            let width = step == .full ? (first ? pulled - 10 : 0) : pulled == 0 ? 0 : 55
                            Ic(action.icon, 22).foregroundStyle(.white).frame(width: width, height: 44).background(action.color, in: Capsule()).clipped().opacity(width == 0 ? 0 : 1)
                        }
                    }
                    .padding(.horizontal, 6)
                }
        } animation: { step in
            switch step { case .rest: .easeInOut(duration: 1.1); case .open: Motion.spring(0.82, 380).delay(0.2); case .full: .easeInOut(duration: 0.56).delay(1.1); case .back: Motion.spring(0.86, 380).delay(0.6) }
        }
        .frame(height: 60).frame(maxWidth: .infinity).clipped().padding(.horizontal, -20)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private var row: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 11).fill(.white.opacity(0.14)).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(.white.opacity(0.22)).frame(width: 130, height: 8)
                Capsule().fill(.white.opacity(0.13)).frame(width: 76, height: 8)
            }
            Spacer()
            Circle().fill(.white.opacity(0.5)).frame(width: 26, height: 26)
        }
        .padding(.horizontal, 10).frame(height: 60).background(Color(hex: 0x2C2C2F), in: RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 8)
    }
}

// MARK: Previews. Sources: CustomisationPreviews.kt, CustomisationLivePreviews.kt

private struct Bar: View {
    let width: CGFloat
    let height: CGFloat
    var color = Kit.ink
    init(_ width: CGFloat, _ height: CGFloat, _ color: Color = Kit.ink) { self.width = width; self.height = height; self.color = color }
    var body: some View { Capsule().fill(color).frame(width: width, height: height) }
}

private struct TitleBars: View { var body: some View { VStack(alignment: .leading, spacing: 4) { Bar(42, 4.5); Bar(30, 4.5) } } }

private struct Swatch: View {
    let radius: CGFloat
    var body: some View {
        Canvas { c, size in
            let left = size.width - 146, bottom: CGFloat = 135, r = min(max(radius, 0), 45)
            c.fill(Path(roundedRect: CGRect(x: left, y: -r - 1, width: 146 + r + 1, height: bottom + r + 1), cornerRadius: r), with: .color(Color(hex: 0xD9D9D9)))
            let x = left - 19, y = bottom + 19, arc = r + 19
            var line = Path()
            line.move(to: CGPoint(x: x, y: y - arc - 12))
            line.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + arc, y: y), radius: arc)
            line.addLine(to: CGPoint(x: x + arc + 12, y: y))
            c.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct PlaylistPreview: View {
    let style: String
    var body: some View {
        switch style {
        case "Classic":
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: min(Theme.cardCorner * 0.28, 14)).fill(Color(hex: 0x7C7C7E)).frame(width: 78, height: 78).frame(maxWidth: .infinity)
                TitleBars().padding(.leading, 12)
            }
            .padding(.top, 14).frame(maxHeight: .infinity, alignment: .top)
            .background(LinearGradient(colors: [Color(hex: 0x545456), Kit.frame], startPoint: .top, endPoint: .bottom))
        case "Minimal":
            VStack(alignment: .leading, spacing: 7) {
                Bar(56, 7); Bar(26, 8).padding(.bottom, 5)
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: min(Theme.cardCorner * 0.12, 8)).fill(Kit.bone).frame(width: 16, height: 16)
                        VStack(alignment: .leading, spacing: 3) { Bar(48, 4); Bar(30, 3, Kit.dim) }
                    }
                }
            }
            .padding(.leading, 12).padding(.top, 16)
        default: Kit.art.overlay(alignment: .bottomLeading) { TitleBars().padding(.leading, 12).padding(.bottom, 38) }
        }
    }
}

private struct HomePreview: View {
    let style: String
    private var corner: CGFloat { min(Theme.cardCorner * 0.2, 14) }
    private var shelf: some View { HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: corner).fill(Kit.bone).frame(width: 34, height: 34) } } }

    var body: some View {
        switch style {
        case "Listen now":
            VStack(alignment: .leading, spacing: 7) {
                Bar(62, 6).padding(.bottom, 2)
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: corner).fill(Kit.bone).frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 3) { Bar(52, 4); Bar(24, 3, Kit.dim) }
                        Spacer(minLength: 0)
                        Circle().fill(Kit.bone).frame(width: 7, height: 7)
                    }
                }
                Bar(44, 5).padding(.top, 4)
                shelf
            }
            .padding(.leading, 12).padding(.trailing, 10).padding(.top, 16)
        case "Hop in":
            VStack(alignment: .leading, spacing: 5) {
                Bar(34, 6).padding(.bottom, 4)
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 5) {
                        ForEach(0..<2, id: \.self) { _ in
                            HStack(spacing: 4) {
                                Kit.bone.frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) { Bar(18, 3.5); Bar(12, 3, Kit.dim) }
                                Spacer(minLength: 0)
                            }
                            .frame(height: 24).background(Kit.dim).clipShape(RoundedRectangle(cornerRadius: corner))
                        }
                    }
                }
                Bar(44, 5).padding(.top, 6)
                shelf
            }
            .padding(.horizontal, 10).padding(.top, 16)
        default:
            VStack(alignment: .leading, spacing: 10) {
                Kit.art.frame(height: 108).overlay(alignment: .bottomLeading) { TitleBars().padding(12) }
                shelf.padding(.leading, 12)
            }
        }
    }
}

struct PlayerPreview: View {
    let style: String
    var body: some View {
        switch style {
        case "Lyrics":
            VStack(alignment: .leading, spacing: 7) { Bar(70, 7, Kit.dim); Bar(100, 9); Bar(86, 9); Bar(64, 7, Kit.dim); Bar(92, 7, Kit.dim) }.padding(.leading, 12).padding(.top, 18)
        case "iPod":
            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.85)).frame(height: 58)
                Circle().fill(Kit.bone).frame(width: 70, height: 70).overlay { Circle().fill(Kit.frame).frame(width: 24, height: 24) }
            }
            .padding(12)
        case "Bedside":
            VStack(spacing: 8) {
                Bar(46, 5, Kit.dim)
                HStack(spacing: 6) { Bar(40, 26, Kit.bone); Bar(5, 5, Kit.bone); Bar(40, 26, Kit.bone) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
        default:
            VStack(alignment: .leading, spacing: 10) {
                if style == "Turntable" {
                    Circle().fill(Kit.bone).frame(width: 80, height: 80).overlay { Circle().fill(Color(hex: 0x7C7C7E)).frame(width: 26, height: 26) }.frame(maxWidth: .infinity, minHeight: 96)
                } else { Kit.art.frame(height: 96) }
                VStack(alignment: .leading, spacing: 8) {
                    TitleBars()
                    Capsule().fill(Kit.bone).frame(height: 2.5)
                    HStack { Spacer(); Circle().fill(Kit.bone).frame(width: 9, height: 9); Spacer(); Circle().fill(Kit.ink).frame(width: 14, height: 14); Spacer(); Circle().fill(Kit.bone).frame(width: 9, height: 9); Spacer() }
                }
                .padding(.horizontal, 12)
            }
        }
    }
}

private struct BlurPreview: View {
    private let prefs = Prefs.shared
    private static let art = LinearGradient(colors: [Color(hex: 0xF28BA8), Color(hex: 0x8C9EF2), Color(hex: 0xF2A46B)], startPoint: .topLeading, endPoint: .bottomTrailing)
    private var page: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 8).fill(Self.art).frame(height: 64)
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3).fill(Kit.bone).frame(width: 14, height: 14)
                    VStack(alignment: .leading, spacing: 2) { Bar(38, 4, Kit.ink.opacity(0.6)); Bar(24, 3, Kit.dim) }
                }
            }
        }
        .padding(.horizontal, 9).padding(.top, 6).frame(maxHeight: .infinity, alignment: .top)
    }
    var body: some View {
        let on = prefs.on(.blur), radius = on ? CGFloat(prefs.number(.blurStrength)) / 3 : 0
        page
            .overlay(alignment: .top) {
                if on {
                    page.frame(height: 140, alignment: .top).blur(radius: radius).frame(height: 40, alignment: .top).clipped()
                        .mask(LinearGradient(colors: [.black, prefs.on(.progressiveBlur) ? .clear : .black], startPoint: .top, endPoint: .bottom))
                } else {
                    LinearGradient(colors: [Kit.frame, .clear], startPoint: .top, endPoint: .bottom).frame(height: 34)
                }
            }
            .overlay(alignment: .top) { HStack { Circle().fill(Kit.ink.opacity(0.7)).frame(width: 13, height: 13); Spacer(); Bar(16, 4, Kit.ink.opacity(0.7)) }.padding(.horizontal, 9).padding(.top, 13) }
            .animation(Motion.fade, value: radius)
    }
}

private struct ElementPreview: View {
    var body: some View {
        PhaseAnimator([false, true]) { sharp in
            Circle().fill(.white).frame(width: 26, height: 26).blur(radius: sharp ? 0 : 7).scaleEffect(sharp ? 1 : 0.62).opacity(sharp ? 1 : 0.35)
        } animation: { sharp in .easeInOut(duration: 0.7).delay(sharp ? 0.5 : 0.9) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).offset(y: -14)
    }
}

private struct SlidePreview: View {
    var body: some View {
        Capsule().fill(Kit.dim).frame(height: 2).padding(.horizontal, 6)
            .overlay {
                PhaseAnimator([false, true]) { far in
                    Circle().fill(.white).frame(width: 26, height: 26).frame(maxWidth: .infinity, alignment: far ? .trailing : .leading)
                } animation: { _ in Motion.spring(0.62, 200).delay(0.65) }
            }
            .padding(.horizontal, 10).frame(maxHeight: .infinity).offset(y: -14)
    }
}

/// A page that opens out of its card, gets pulled away and shrinks back.
private struct PagePreview: View {
    private enum Step: CaseIterable { case card, open, pulled }
    var body: some View {
        PhaseAnimator(Step.allCases) { step in
            let size: CGSize = switch step { case .card: CGSize(width: 53, height: 53); case .open: CGSize(width: 133, height: 111); case .pulled: CGSize(width: 104, height: 87) }
            let place: CGPoint = switch step { case .card: CGPoint(x: 9, y: 9); case .open: .zero; case .pulled: CGPoint(x: 52, y: 26) }
            ZStack(alignment: .topLeading) {
                VStack(spacing: 9) { ForEach(0..<2, id: \.self) { _ in HStack(spacing: 9) { ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: 7).fill(Kit.bone).frame(width: 53, height: 53) } } } }
                    .padding(9).opacity(step == .open ? 0.55 : 1)
                VStack(spacing: 5) {
                    LinearGradient(colors: [Color(hex: 0x8A8A8E), Color(hex: 0x4A4A4D)], startPoint: .top, endPoint: .bottom)
                        .overlay { Circle().fill(Color(hex: 0xD2D2D6)).frame(width: size.width * 0.3).offset(x: size.width * 0.16, y: -size.height * 0.08) }
                    if step != .card { VStack(alignment: .leading, spacing: 5) { Bar(size.width * 0.7, 4, Kit.bone); Bar(size.width * 0.5, 4, Kit.bone) }.padding(.bottom, 8) }
                }
                .frame(width: size.width, height: size.height).background(Color(hex: 0x1C1C1E)).clipShape(RoundedRectangle(cornerRadius: step == .card ? 7 : 15)).offset(x: place.x, y: place.y)
                if step == .pulled { Circle().fill(.white.opacity(0.55)).frame(width: 14, height: 14).offset(x: 88, y: 54) }
            }
        } animation: { step in
            switch step { case .card: Motion.spring(0.98, 260).delay(0.3); case .open: .easeInOut(duration: 0.6).delay(0.9); case .pulled: .easeInOut(duration: 1).delay(0.6) }
        }
    }
}

private struct TopBarPreview: View {
    private let prefs = Prefs.shared
    var body: some View {
        let shown = !prefs.on(.hideTopBar)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2.5) { Bar(18, 5); Spacer(); ForEach(0..<3, id: \.self) { _ in Circle().fill(Kit.ink).frame(width: 4, height: 4) } }
                .padding(.horizontal, 10).frame(height: 22).opacity(shown ? 1 : 0).offset(y: shown ? 0 : -8).padding(.bottom, -10)
            RoundedRectangle(cornerRadius: 8).fill(Kit.art).frame(height: 72).padding(.horizontal, 10)
            TitleBars().padding(.leading, 10)
        }
        .animation(.easeInOut(duration: 0.26), value: shown)
    }
}

private struct BottomBarPreview: View {
    private let prefs = Prefs.shared
    var body: some View {
        let shown = !prefs.on(.hideBottomBar)
        Color(hex: 0x545456).overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 46, height: 3.5).padding(.bottom, 7).opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8) }
            .animation(.easeInOut(duration: 0.26), value: shown)
    }
}

private struct LyricsPreview: View {
    let style: String
    private static let lines: [(String, Double, Double)] = [("if i am a stone", 0, 1.6), ("would you still love me?", 1.7, 3.7), ("of course, what do you mean my love", 3.9, 6.4)]
    @Environment(\.accessibilityReduceMotion) private var still
    private let prefs = Prefs.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            let t = still ? 2.6 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 7.4)
            let now = Self.lines.lastIndex { $0.1 <= t } ?? 0
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { i, line in
                    let share = i < now ? 1 : i > now ? 0 : ((t - line.1) / (line.2 - line.1))
                    let words = line.0.split(separator: " "), sung = share * Double(words.count)
                    words.enumerated().reduce(Text("")) { text, word in
                        let lit = i < now ? 0.4 : 0.35 + 0.65 * min(max(sung - Double(word.offset), 0), 1)
                        return text + Text(word.offset == 0 ? "" : " ") + Text(String(word.element)).foregroundStyle(.white.opacity(lit)).baselineOffset(LyricStyle(rawValue: style)?.rises == true ? CGFloat(lit - 1) * 2 : 0)
                    }
                    .type(12, .bold, em: -0.03).multilineTextAlignment(i == 2 ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: i == 2 ? .trailing : .leading)
                    .softBlur(LyricStyle(rawValue: style)?.shaded == true ? CGFloat(min(abs(i - now), 2)) * 1.1 : 0)
                    .scaleEffect(style == "Style 1" && i == now ? 1.04 : 1, anchor: i == 2 ? .trailing : .leading)
                }
            }
            .animation(Motion.spring(1, 200), value: now)
            .padding(12).offset(y: CGFloat(now) * -22 + 14)
        }
    }
}
