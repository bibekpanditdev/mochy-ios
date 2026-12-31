import SwiftUI

/// Whether a finger holds the page, so that a page bouncing after a quick flick isn't taken for a pull.
/// shortcut: iOS 17 can't tell, so a hard flick opens the card there. Remove with iOS 17.
private struct FingerOnPage: ViewModifier {
    @Binding var held: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollPhaseChange { _, phase in held = phase == .interacting }
        } else { content }
    }
}

/// The fourth tab: the user's card on a dotted page, and a sheet of tiles that slides over it. Source: ProfileScreen.kt.
struct MochyTab: View {
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @State private var fold = Fold()
    @State private var scratching = false
    @State private var held = true
    @State private var editing = false
    @State private var hello = Self.hellos[0]
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.44, dampingFraction: 0.42))) private var tilt = CGSize.zero
    private let prefs = Prefs.shared
    private static let hellos = ["Hello again", "Hey", "Welcome back", "Good to see you"]

    private var name: String { prefs.text(.profileName) }
    private var cardWidth: CGFloat { screen.size.width - 72 }
    private var cardHeight: CGFloat { cardWidth / IdCard.aspect }
    private var headerHeight: CGFloat { screen.top + 34 + cardHeight + 58 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header.id("top")
                        // Stays in place while the sheet slides over it.
                        .visualEffect { content, geo in content.offset(y: max(0, -geo.frame(in: .scrollView).minY)) }
                    sheet.padding(.top, -32).zIndex(1)
                }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { y in
                    fold.amount = ((-y - (headerHeight - screen.top - 64) * 0.42) / ((headerHeight - screen.top - 64) * 0.58)).clamped
                    if y > 92, held, !scratching, router.tab == .settings { open() }
                }
            }
            .modifier(FingerOnPage(held: $held))
            .clearsBars()
            .overlay(alignment: .top) { MochyTopBar(fold: fold, text: "\(hello), \(name.isEmpty ? "there" : name)!") }
            .ignoresSafeArea(edges: .top)
            .background { VStack(spacing: 0) { Color(hex: 0x0A0A0A); Color.black }.ignoresSafeArea() }
            .overlay { if scratching { ScratchCard(name: name, width: cardWidth, top: screen.top + 34) { scratching = false }.ignoresSafeArea() } }
            .onChange(of: router.scrollToTop) {
                if router.tab == .settings { withAnimation(Motion.fade) { proxy.scrollTo("top", anchor: .top) } }
            }
            .onChange(of: phase) { old, _ in if old == .background { hello = Self.hellos.randomElement()! } }
        }
        .sheet(isPresented: $editing) { ProfileSheet() }
    }

    private func open() {
        Haptic.tap()
        scratching = true
    }

    private var header: some View {
        ZStack(alignment: .top) {
            MochyBackdrop()
            TimelineView(.animation(minimumInterval: 1 / 30, paused: still || scratching)) { time in
                let t: Double = still ? 0 : time.date.timeIntervalSinceReferenceDate
                let turn = Double(tilt.width) + sin(t * 0.9) * 3, nod = Double(tilt.height) + cos(t * 0.7) * 2
                let hint = screen.top + 48 + cardHeight + CGFloat(sin(t * 2.4) + 1) * 2
                Button { Haptic.tap(); editing = true } label: { IdCard(name: name) }
                    .buttonStyle(PressBounce(scale: 0.965))
                    .rotation3DEffect(.degrees(turn), axis: (0, 1, 0), perspective: 0.35)
                    .rotation3DEffect(.degrees(nod), axis: (1, 0, 0), perspective: 0.35)
                    .frame(width: cardWidth, height: cardHeight)
                    .padding(.top, screen.top + 34)
                Ic("expand_more", 30).foregroundStyle(.white.opacity(0.35))
                    .offset(y: hint)
            }
            .opacity(scratching ? 0 : 1)
            .accessibilityIdentifier("id-card")
            .accessibilityHint("Changes your name and picture")
            .accessibilityAction(named: "Scratch the card") { open() }
        }
        .frame(height: headerHeight + 32)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 4).updating($tilt) { drag, tilt, _ in
            guard !still else { return }
            tilt = CGSize(width: min(max(drag.translation.width * 0.09, -26), 26), height: min(max(-drag.translation.height * 0.07, -18), 18))
        })
    }

    // MARK: The sheet

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("What you want to do?")
            HStack(spacing: 12) {
                action("settings", "Open settings") { router.open(.settings) }
                action("stats", "Listening stats") { router.open(.setting(.stats)) }
            }
            banner("mochy_box", nil, "Module store") { router.open(.setting(.store)) }
            heading("mochy stuff").padding(.top, 14)
            version
            contributors
            HStack(spacing: 12) {
                art("Support the project", .support) { c, size in
                    c.fill(TileArt.star(CGPoint(x: size.width * 0.94, y: size.height * 0.5), size.height * 0.62, size.height * 0.3, turned: 12), with: .color(Color(hex: 0x3A3522)))
                }
                art("Developer playground", .playground) { c, size in
                    c.fill(TileArt.polygon(CGPoint(x: size.width * 0.88, y: size.height * 0.24), size.height * 0.56, sides: 3, turned: -22), with: .color(Color(hex: 0x282F37)))
                }
            }
            banner("mochy_discord", "Lets have a fun!", "Join mochy bar!") {
                if let link = URL(string: "https://discord.gg/NTmqVphbRY") { UIApplication.shared.open(link) }
            }
            socials
        }
        .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: screen.size.height - 200, alignment: .topLeading)
        .background(.black, in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32))
    }

    private func heading(_ text: String) -> some View {
        Text(text).type(20, .bold, em: -0.025).foregroundStyle(Color(hex: 0xD6D6D6)).padding(.leading, 2).accessibilityAddTraits(.isHeader)
    }

    private func card<Label: View>(_ id: String, _ action: @escaping () -> Void, @ViewBuilder _ label: () -> Label) -> some View {
        Button { Haptic.tap(); action() } label: {
            label().background(Theme.profileCard).clipShape(RoundedRectangle(cornerRadius: 22)).contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressBounce(scale: 0.972))
        .accessibilityIdentifier("tile-" + id)
    }

    private func action(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        card(title, action) {
            VStack(alignment: .leading) {
                Ic(icon, 24).foregroundStyle(Color(hex: 0xD8D8D8))
                Spacer()
                Text(title).type(16, .semibold, em: -0.02).foregroundStyle(Color(hex: 0xEAEAEA)).lineLimit(1)
            }
            .padding(18).frame(maxWidth: .infinity, minHeight: 114, maxHeight: 114, alignment: .leading)
        }
    }

    private func banner(_ picture: String, _ small: String?, _ title: String, _ action: @escaping () -> Void) -> some View {
        card(title, action) {
            HStack(spacing: 14) {
                (picture == "mochy_box" ? Image("mochy/mochy_box") : Image("mochy/mochy_discord")).resizable().scaledToFit().frame(width: 86).padding(.top, 8).frame(maxHeight: .infinity, alignment: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    if let small { Text(small).type(12, .medium, em: -0.017).foregroundStyle(Color(hex: 0x8E8E8E)) }
                    Text(title).type(22, .bold, em: -0.027).foregroundStyle(.white).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 16).padding(.trailing, 20).frame(height: 94)
        }
    }

    private var version: some View {
        card("version", { router.open(.setting(.contributors)) }) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Image("mochyMark").resizable().scaledToFit().frame(width: 16, height: 17.5)
                    Text("version").type(15, .semibold, em: -0.013)
                }
                .foregroundStyle(Color(hex: 0xA0A0A0))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("10 Beta").type(44, .extrabold, em: -0.043).foregroundStyle(.white)
                    Text("/10.6.7").font(.system(size: 12.5, design: .monospaced)).tracking(0.4).foregroundStyle(Color(hex: 0xB0B0B0))
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 22).padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                GeometryReader { geo in
                    Text("10").font(.system(size: 186, weight: .black)).tracking(-10).foregroundStyle(.white.opacity(0.055)).fixedSize()
                        .offset(x: geo.size.width * 0.56, y: geo.size.height * 0.22 - 33)
                }
                .accessibilityHidden(true)
            }
        }
    }

    private var contributors: some View {
        card("contributors", { router.open(.setting(.contributors)) }) {
            HStack(spacing: 14) {
                ZStack(alignment: .leading) {
                    ForEach(Array(["realidkroo", "realkeichi"].enumerated()), id: \.offset) { i, face in
                        CoverImage(.remote(URL(string: "https://github.com/\(face).png?size=160")!)).frame(width: 30, height: 30).clipShape(Circle())
                            .overlay(Circle().strokeBorder(Theme.profileCard, lineWidth: 1.5)).offset(x: CGFloat(i) * 12.6)
                    }
                }
                .frame(width: 42.6, height: 30, alignment: .leading)
                Text("App info & cool contributors").type(15, .bold, em: -0.027).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
        }
    }

    private func art(_ title: String, _ place: Place, _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        card(place.rawValue, { router.open(.setting(place)) }) {
            Text(title).type(16, .bold, em: -0.02).foregroundStyle(Color(hex: 0xEAEAEA)).multilineTextAlignment(.leading).lineLimit(2)
                .padding(.horizontal, 18).padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .bottomLeading)
                .background { Canvas { context, size in draw(&context, size) } }
        }
    }

    private var socials: some View {
        card("socials", { router.open(.setting(.socials)) }) {
            VStack(alignment: .leading, spacing: 2) {
                Text("listen together, playlist sharing").type(12, .medium, em: -0.017).foregroundStyle(Color(hex: 0x9A9A9A))
                Text("Socials").type(24, .bold, em: -0.025).foregroundStyle(.white)
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: 94, maxHeight: 94, alignment: .leading)
            .background { Canvas { c, size in
                let gold = GraphicsContext.Shading.color(Color(hex: 0x3A3522))
                c.fill(TileArt.star(CGPoint(x: size.width * 0.67, y: size.height * 0.14), size.height * 0.56, size.height * 0.27, turned: -18), with: gold)
                c.fill(TileArt.star(CGPoint(x: size.width * 0.9, y: size.height * 0.88), size.height * 0.62, size.height * 0.3, turned: 18), with: gold)
            } }
        }
    }
}

/// The greeting that comes in once the card is covered.
private struct MochyTopBar: View {
    let fold: Fold
    let text: String
    @Environment(\.screen) private var screen

    var body: some View {
        let p = fold.amount, words = ((p - 0.35) / 0.65).clamped
        HStack(spacing: 9) {
            Image("mochyMark").resizable().scaledToFit().frame(width: 31, height: 34).scaleEffect(1 - p * 0.18, anchor: .leading).opacity(Double((p * 1.8).clamped))
            Text(text).type(18, .bold, em: -0.033).lineLimit(1).opacity(Double(words)).offset(y: (1 - words) * 12)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 36).padding(.top, screen.top + 12)
        .frame(height: screen.top + 74, alignment: .top)
        .background {
            LinearGradient(colors: [.black, .black.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom)
                .background(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .opacity(Double(p))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(p < 0.5)
    }
}

/// Turns the card over in the middle of the screen, to be scratched. A scan then says whether this month's stats are ready.
private struct ScratchCard: View {
    let name: String
    let width: CGFloat
    let top: CGFloat
    let close: () -> Void
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @State private var grown: CGFloat = 0
    @State private var angle = 0.0
    @State private var scratches = Scratches()
    @State private var coating = 1.0
    @State private var scan: CGFloat = 0
    @State private var verdict: IdCardBack.Verdict?
    @State private var pull: CGFloat = 0
    @State private var leaving = false

    private var missing: Int {
        let month = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        return max(10 - library.listens.filter { $0.date >= month }.count, 0)
    }

    var body: some View {
        let height = width / IdCard.aspect, middle = screen.size.height * 0.49
        let below: CGFloat = middle + height / 2 + 34, rise: CGFloat = (1 - grown) * 40
        let words: CGFloat = below + rise + pull * 0.5
        let fade: CGFloat = (grown - 0.75) / 0.25
        let shown = Double(fade.clamped), cardTop: CGFloat = mix(top, middle - height / 2, grown) + pull
        ZStack(alignment: .top) {
            MochyBackdrop().opacity(Double(grown))
            Flip(angle: angle) { IdCard(name: name) } back: { back }
                .frame(width: width, height: height)
                .offset(y: cardTop)
            message
                .foregroundStyle(.white).multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .offset(y: words)
                .opacity(shown)
        }
        .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
        .contentShape(Rectangle())
        .gesture(swipeUp)
        .accessibilityAction(.escape) { leave() }
        .accessibilityElement(children: .contain)
        .onAppear {
            withAnimation(Motion.spring(0.88, 260)) { grown = 1 }
            withAnimation(Motion.spring(0.82, 230).delay(0.11)) { angle = 180 }
        }
    }

    private var swipeUp: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { drag in pull = min(drag.translation.height, 0) * 0.6 }
            .onEnded { drag in if drag.translation.height < -64 { leave() } else { withAnimation(Motion.spring(0.88, 260)) { pull = 0 } } }
    }

    private var back: some View {
        let u = width / 332
        return ScanDriver(scan: scan) { scan in IdCardBack(payload: payload, caption: caption, scan: scan, verdict: verdict) }
            .overlay(alignment: .topLeading) {
                if coating > 0 {
                    ScratchField(scratches: $scratches, done: check)
                        .frame(width: 254 * u, height: 106 * u).offset(x: 18 * u, y: 36 * u)
                        .opacity(coating).scaleEffect(CGFloat(1.06 - 0.06 * coating))
                        .allowsHitTesting(coating == 1)
                }
            }
    }

    private var message: some View {
        VStack(spacing: 6) {
            if verdict == nil || scan < 0.9 {
                Text("scratch!").type(20, .bold, em: -0.03).opacity(coating)
            } else {
                Text(verdict == .valid ? "you're verified" : "come back later").type(20, .bold, em: -0.03)
                Text(verdict == .valid ? "your month is ready" : missing == 1 ? "when you've played 1 more song this month" : "when you've played \(missing) more songs this month")
                    .type(14, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.6))
                if verdict == .valid { LightPill(title: "See your stats", action: { leave(); router.open(.setting(.stats)) }).padding(.top, 10) }
                Text("swipe up to close").font(.system(size: 13, design: .monospaced)).foregroundStyle(.white.opacity(0.35)).padding(.top, 20)
            }
        }
    }

    /// The words under the bars: the message, then the end of the card's number.
    private var caption: String {
        let number = Profile.number
        return "\(payload.map(String.init).joined(separator: " "))  \(number.suffix(8).prefix(4)) \(number.suffix(4))"
    }

    private var payload: String {
        guard missing == 0 else { return "MFY-NOTYET" }
        let parts = Calendar.current.dateComponents([.year, .month], from: Date())
        return String(format: "MFY%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    private func check() {
        guard coating == 1, verdict == nil else { return }
        Haptic.tap()
        withAnimation(.easeInOut(duration: 0.48)) { coating = 0 }
        verdict = missing == 0 ? .valid : .invalid
        withAnimation(.linear(duration: still ? 0.1 : 1.95).delay(0.48)) { scan = 1 } completion: { Haptic.tap() }
    }

    private func leave() {
        guard !leaving else { return }
        leaving = true
        withAnimation(Motion.spring(0.88, 260)) { grown = 0; angle = 0; pull = 0 } completion: { close() }
    }
}

/// Hands every step of the scanner's way to the drawing.
private struct ScanDriver<Content: View>: View, Animatable {
    var scan: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content
    var animatableData: CGFloat {
        get { scan }
        set { scan = newValue }
    }
    var body: some View { content(scan) }
}

/// Two sides of a card that turns around its upright axis.
struct Flip<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }
    var body: some View {
        ZStack {
            if angle < 90 { front } else { back.rotation3DEffect(.degrees(180), axis: (0, 1, 0)) }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.35)
    }
}
