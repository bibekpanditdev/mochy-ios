import PhotosUI
import SwiftUI

/// Mochy's first start, page by page. Sources: ui/screens/setup/SetupWizardScreen.kt and its onboarding folder.
struct Welcome: View {
    enum Step: Int { case hello, terms, before, back, importing, platforms, profile, card, warning, pack, essentials, tutorial, done }

    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = Step.hello
    @State private var forward = true
    @State private var wipe: CGFloat = 0
    @State private var closing = false
    @State private var frames = FrameProbe()
    private let prefs = Prefs.shared

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            ZStack {
                page.id(step)
                    .transition(.page(forward: forward))
                if wipe > 0 { WipeCurtain(progress: wipe) }
            }
            .frame(width: screen.size.width, height: screen.size.height - screen.top)
            .background(Paper.page)
            .overlay(alignment: .top) { Capsule().fill(Color(white: 0.72)).frame(width: 120, height: 5).padding(.top, 17).accessibilityHidden(true) }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous))
            .padding(.top, screen.top)
        }
        .frame(width: screen.size.width, height: screen.size.height)
        .offset(y: closing ? screen.size.height : 0)
        .foregroundStyle(.white)
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .hello: HelloPage { afterHello() }
        case .terms: TermsPage { go(.before) }
        case .before:
            PaperPage(icon: "person", title: "Before that…") {
                BigChoice(icon: "sparks", title: "I'm new to Mochy", detail: "We'll guide you through setting up and show you the features worth knowing.") { go(.importing) }.padding(.bottom, 4)
                BigChoice(icon: "history", title: "I've used Mochy before", detail: "Bring your data back from a file on this phone.") { go(.back) }
            }
        case .back: ImportPage(title: "Welcome back", subtitle: "Get back in by", services: false, next: { go(.profile) }, back: { go(.before, forward: false) })
        case .importing:
            PaperPage(icon: "download", title: "Importing music", subtitle: "Do you want to import music from other platforms like Spotify, Apple Music, Tidal or SoundCloud, or sync your data with YouTube Music?") {
            } footer: {
                PaperButton("Yes!") { go(.platforms) }
                PaperButton("Skip", dark: true) { go(.profile) }
            }
        case .platforms: ImportPage(title: "Importing music", subtitle: "from other platforms", services: true, next: { go(.profile) }, back: { go(.importing, forward: false) })
        case .profile: ProfilePage { go(.card) }
        case .card: CardPage(frames: frames) { go(frames.slow ? .warning : .pack) }
        case .warning: WarningPage(frames: frames) { go(.pack) }
        case .pack:
            PackPage(next: { prefs.set(.offline, false); go(.essentials) }, skip: { prefs.set(.offline, true); go(.tutorial) })
        case .essentials:
            PaperPage(icon: "puzzle", title: "Essentials", subtitle: "For now, you can only pick one") {
                HStack(spacing: 14) {
                    Image("mochyMark").resizable().scaledToFit().frame(width: 18).frame(width: 40, height: 40).background(Color(hex: 0x1C1C1C), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Mochy Essentials Pack").type(16, .bold, em: -0.03)
                        Text("Preinstalled").type(12).foregroundStyle(Paper.muted)
                        Text("Comes with Mochy. You can turn it off anytime in Settings → Modules.").type(12, .medium, em: -0.02).foregroundStyle(Paper.subtitle)
                    }
                    Spacer(minLength: 0)
                    Ic("check", 14).foregroundStyle(.black).frame(width: 24, height: 24).background(.white, in: Circle())
                }
                .padding(16).background(Paper.card, in: RoundedRectangle(cornerRadius: 24))
                .accessibilityElement(children: .combine)
            } footer: {
                PaperButton("Continue") { go(.tutorial) }
                PaperButton("hell nah, go back", dark: true) { go(.pack, forward: false) }
            }
        case .tutorial: TutorialPage { go(.done) }
        case .done: DonePage { close() }
        }
    }

    private func go(_ new: Step, forward: Bool = true) {
        self.forward = forward
        withAnimation(still ? .easeInOut(duration: 0.2) : Motion.spring(0.9, 200)) { step = new }
    }

    /// The curtain covers the first page, and the next one stands behind it when it leaves.
    private func afterHello() {
        Haptic.tap()
        guard !still, wipe == 0 else { return go(.terms) }
        withAnimation(.timingCurve(0.45, 0, 0.35, 1, duration: 0.78)) { wipe = WipeCurtain.travel } completion: { wipe = 0 }
        Task {
            try? await Task.sleep(for: .seconds(0.36))
            var change = Transaction()
            change.disablesAnimations = true
            withTransaction(change) { step = .terms }
        }
    }

    private func close() {
        prefs.set(.welcomed, true)
        withAnimation(Motion.sheet) { closing = true } completion: { router.welcome = false }
    }
}

/// How one page makes room for the next: sideways, out of focus and out of sight.
private struct PageMove: ViewModifier {
    let away: CGFloat
    func body(content: Content) -> some View {
        content.offset(x: away * 110).blur(radius: abs(away) * 10).opacity(Double(1 - min(abs(away) * 1.6, 1)))
    }
}

extension AnyTransition {
    static func page(forward: Bool) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: PageMove(away: forward ? 1 : -1), identity: PageMove(away: 0)),
                    removal: .modifier(active: PageMove(away: forward ? -0.6 : 0.6), identity: PageMove(away: 0)))
    }
}

// MARK: Building blocks

/// Colours and parts of these pages. Source: onboarding/OnboardingDesign.kt.
enum Paper {
    static let page = Color(hex: 0x1C1C1C), card = Color(hex: 0x2C2C2C), subtitle = Color(hex: 0xBDBDBD), muted = Color(hex: 0x8C8C8C), badge = Color(hex: 0xD9D9D9)
}

struct PaperPage<Content: View, Footer: View>: View {
    /// Nil puts the girl with the box there.
    let icon: String?
    let title: String
    var subtitle: String?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer
    @Environment(\.screen) private var screen

    init(icon: String?, title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.icon = icon; self.title = title; self.subtitle = subtitle; self.content = content(); self.footer = footer()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Group { if let icon { PaperBadge(icon: icon) } else { PoppingGirl(name: "mochy/mochy_box", width: 128).offset(x: -14) } }.padding(.bottom, 22)
                    // Text can't have lines closer than the font's own, so each line is a text.
                    VStack(alignment: .leading, spacing: -3) { ForEach(title.split(separator: "\n"), id: \.self) { Text($0).type(34, .bold, em: -0.04) } }
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    if let subtitle { Text(subtitle).type(18, .bold, em: -0.035).lineSpacing(1.2).foregroundStyle(Paper.subtitle).padding(.top, 10) }
                    VStack(alignment: .leading, spacing: 10) { content }.padding(.top, 22)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28).padding(.top, icon == nil ? 58 : 70).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 10) { footer }.padding(.horizontal, 28).padding(.top, 6).padding(.bottom, screen.foot)
        }
        .foregroundStyle(.white)
    }
}

/// Mochy's girl rising into place, her lower end lost in the page. Source: PoppingMascot in onboarding/TermsPage.kt.
private struct PoppingGirl: View {
    let name: String
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false

    var body: some View {
        Image(name).resizable().scaledToFit().frame(width: width, height: width * 459 / 480)
            .mask { LinearGradient(stops: [.init(color: .black, location: 0.66), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
            .offset(y: up || still ? 0 : 34).opacity(up ? 1 : 0)
            .onAppear { withAnimation(Motion.rise(0.64).delay(0.15)) { up = true } }
            .accessibilityHidden(true)
    }
}

struct PaperBadge: View {
    let icon: String
    var size: CGFloat = 40
    var body: some View { Ic(icon, size * 0.52).foregroundStyle(Paper.page).frame(width: size, height: size).background(Paper.badge, in: Circle()).accessibilityHidden(true) }
}

struct PaperButton: View {
    let title: String
    var dark = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, dark: Bool = false, action: @escaping () -> Void) { self.title = title; self.dark = dark; self.action = action }

    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title).type(15, .bold).foregroundStyle(dark ? Paper.muted : .white)
                .frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: dark ? 0x353535 : 0x5E5E5E), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .opacity(enabled ? 1 : 0.25)
        .accessibilityIdentifier("welcome-" + title)
    }
}

private struct BigChoice: View {
    let icon: String, title: String, detail: String
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            VStack(alignment: .leading, spacing: 4) {
                PaperBadge(icon: icon, size: 44).padding(.bottom, 30)
                Text(title).type(20, .bold, em: -0.04)
                Text(detail).type(12).lineSpacing(1.6).foregroundStyle(Paper.subtitle).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 22).background(Paper.card, in: RoundedRectangle(cornerRadius: 26))
        }
        .buttonStyle(PressBounce(scale: 0.985))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-" + title)
    }
}

// MARK: Pages

private struct HelloPage: View {
    let next: () -> Void
    @Environment(\.screen) private var screen

    var body: some View {
        let w = screen.size.width, h = screen.size.height
        ZStack(alignment: .topLeading) {
            Canvas { c, size in
                for x in stride(from: CGFloat(11), to: size.width, by: 22) {
                    for y in stride(from: CGFloat(11), to: size.height, by: 22) { c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(Color(hex: 0x2F2F2F))) }
                }
            }
            .accessibilityHidden(true)
            WelcomeWords(size: w * 0.2).frame(height: h * 0.7).offset(y: h * 0.23)
            WelcomeGirl(width: w * 0.98).offset(x: -w * 0.045, y: h * 0.3 - screen.top)
            LinearGradient(stops: [.init(color: Paper.page.opacity(0), location: 0), .init(color: Paper.page, location: 0.62)], startPoint: .top, endPoint: .bottom)
                .frame(height: h * 0.32).frame(maxHeight: .infinity, alignment: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                Text("Welcome to").type(26, .semibold, em: -0.04).foregroundStyle(Paper.subtitle)
                Text("Mochy").type(60, .bold, em: -0.05)
                Spacer()
                Text("Let's start listening!").type(23, .bold, em: -0.04).foregroundStyle(Color(hex: 0xD0D0D0))
                Text("Tap anywhere to continue").type(14).foregroundStyle(Paper.muted)
            }
            .padding(.leading, 36).padding(.top, 74).padding(.bottom, 30)
        }
        .frame(width: w, height: h - screen.top, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture(perform: next)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { next() }
        .accessibilityIdentifier("welcome-hello")
    }
}

private struct TermsPage: View {
    let next: () -> Void
    @Environment(\.screen) private var screen
    @State private var read = false
    @State private var agreed = false
    private static let text = "Mochy is a free, open-source app made by the community, so anyone can read its code, check how it works and suggest changes. It's a third-party app, which means it isn't made by, affiliated with or endorsed by any music service, record label or artist whose content you may see in it. Mochy doesn't host, store or own any music, videos, lyrics or artwork. Everything you play comes from outside services, and their owners keep all rights to it. You're responsible for how you use Mochy, so please follow the laws where you live and the rules of any service you connect to. Modules come from other people, not from us, so only add ones you trust, since they can change what the app does. Mochy is given to you as it is, with no promises. Things can break, services can change, and we can't be held responsible for any loss or trouble that comes from using it. Your library, settings and history stay on your phone, and we don't sell your data or track what you listen to. These terms can change as Mochy grows, and if they do, we'll show them to you again. By using Mochy, you agree to all of this."

    var body: some View {
        VStack(spacing: 0) {
            PoppingGirl(name: "mochy/mochy_reading", width: 124).padding(.top, 56)
            Text("Terms of Use").type(32, .bold, em: -0.04).padding(.top, 8).accessibilityAddTraits(.isHeader)
            GeometryReader { box in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Updated Nov 27, 2026").type(13, .bold)
                        Text(Self.text).type(14, .regular).lineSpacing(5.4).foregroundStyle(Paper.subtitle.opacity(0.78))
                    }
                    .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 150 + screen.foot)
                    .background { GeometryReader { text in Color.clear.preference(key: BottomKey.self, value: text.frame(in: .named("terms")).maxY) } }
                }
                .coordinateSpace(name: "terms")
                .scrollIndicators(.hidden)
                .onPreferenceChange(BottomKey.self) { bottom in if bottom < box.size.height + 30 { read = true } }
                .accessibilityIdentifier("terms")
            }
            .background(Paper.card)
            .overlay(alignment: .bottom) {
                LinearGradient(stops: [.init(color: Paper.page.opacity(0), location: 0), .init(color: Paper.page.opacity(0.92), location: 0.45), .init(color: Paper.page, location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 190 + screen.foot).allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) { agreement }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34))
            .padding(.top, 28)
        }
        .padding(.horizontal, 28)
        .animation(.easeOut(duration: 0.32), value: read)
    }

    private var agreement: some View {
        VStack(spacing: 10) {
            if read {
                Button { Haptic.tick(); withAnimation(Motion.spring(0.5, 520)) { agreed.toggle() } } label: {
                    HStack(spacing: 12) {
                        Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.6).background(Circle().fill(.white.opacity(agreed ? 1 : 0)))
                            .overlay { Ic("check", 16).foregroundStyle(.black).scaleEffect(agreed ? 1 : 0.4).opacity(agreed ? 1 : 0) }.frame(width: 24, height: 24)
                        Text("I've read all of this and I agree").type(14)
                        Spacer(minLength: 0)
                    }
                    .padding(8).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(agreed ? .isSelected : []).accessibilityIdentifier("terms-agree")
                .transition(.opacity)
            }
            PaperButton(read ? "Continue" : "Read to the end first", action: next).disabled(!agreed)
        }
        .padding(.horizontal, 14).padding(.bottom, screen.foot)
    }
}

private struct BottomKey: PreferenceKey {
    static let defaultValue = CGFloat.infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

/// Playlists from other apps and backups. Signing in to those services isn't possible here, a .csv from them is.
private struct ImportPage: View {
    let title: String, subtitle: String
    let services: Bool
    let next: () -> Void
    let back: () -> Void
    @State private var file: MusicFile?

    var body: some View {
        PaperPage(icon: services ? "library_music" : "history", title: title, subtitle: subtitle) {
            if services {
                ForEach([0, 2, 1, 3], id: \.self) { i in
                    let service = MusicService.all[i]
                    row(service.name == "YouTube" ? "YouTube Music" : service.name, service.detail, service.icon, Color(hex: service.color)) { file = .service(service.name) }
                }
                HStack(spacing: 14) { Paper.card.frame(height: 1); Text("or").type(13).foregroundStyle(Paper.muted); Paper.card.frame(height: 1) }.padding(.vertical, 8)
            } else {
                row("Import from local", "A Mochy backup from this app", "backup", Color(hex: 0x4B4B4B)) { file = .backup }
            }
            row("Import from .csv", services ? nil : "A playlist file from TuneMyMusic, Exportify or Mochy", "link", Color(hex: 0x6C5CF0)) { file = .csv(from: MusicService.other.name) }
        } footer: {
            PaperButton("hell nah, go back", dark: true, action: back)
        }
        .readsMusicFile($file, done: next)
    }

    private func row(_ name: String, _ detail: String?, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 14) {
                Ic(icon, 20).frame(width: 40, height: 40).background(color, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 7) {
                    Text(name).type(16, .bold)
                    if let detail { Text(detail).type(12).foregroundStyle(Paper.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: detail == nil ? 64 : 76).background(Paper.card, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(PressBounce(scale: 0.985))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-" + name)
    }
}

private struct ProfilePage: View {
    let next: () -> Void
    @State private var name = Pref.profileName.text
    @State private var pick: PhotosPickerItem?
    @State private var adjusting: Picked?
    @FocusState private var typing: Bool
    private let profile = Profile.shared

    private struct Picked: Identifiable { let id = UUID(); let image: UIImage }
    private var clean: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }

    var body: some View {
        PaperPage(icon: "person", title: "Let's create your\nprofile!") {
            Text("what's your username?").type(18, .bold).foregroundStyle(Paper.muted)
            TextField("username", text: $name, prompt: Text("username").foregroundStyle(Color(hex: 0x6A6A6A)))
                .type(16).autocorrectionDisabled().submitLabel(.done).focused($typing)
                .padding(.horizontal, 20).frame(minHeight: 50).background(Paper.card, in: Capsule())
                .accessibilityIdentifier("profile-name")
            Text("Set a profile picture here!").type(18, .bold).foregroundStyle(Paper.muted).padding(.top, 14)
            PhotosPicker(selection: $pick, matching: .images) {
                IdCard(name: clean).overlay {
                    GeometryReader { geo in
                        // The plus lies on the card's empty picture.
                        let u: CGFloat = geo.size.width / 332
                        if profile.photo == nil {
                            Image(systemName: "plus").font(.system(size: 22 * u, weight: .medium)).foregroundStyle(Color(hex: 0x8C8C8C))
                                .frame(width: 84 * u, height: 84 * u).background(Paper.badge, in: Circle())
                                .position(x: 62 * u, y: geo.size.height / 2)
                        }
                    }
                }
            }
            .buttonStyle(PressBounce(scale: 0.985))
            .accessibilityLabel(profile.photo == nil ? "Add a profile picture" : "Profile picture")
        } footer: {
            if !typing { Text("Mochy will never store your data online!").type(12, .bold).foregroundStyle(Color(hex: 0x6A6A6A)).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4) }
            PaperButton("Next") {
                Prefs.shared.set(.profileName, clean)
                typing = false
                next()
            }
            .disabled(clean.isEmpty)
        }
        .onChange(of: pick) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) { adjusting = Picked(image: image) }
                pick = nil
            }
        }
        .sheet(item: $adjusting) { picked in PhotoAdjuster(image: picked.image) { profile.setPhoto($0) } }
    }
}

/// Moves and zooms a picture under a round window.
struct PhotoAdjuster: View {
    @State var image: UIImage
    let done: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pick: PhotosPickerItem?
    @State private var zoom: CGFloat = 1
    @State private var zoomed: CGFloat = 1
    @State private var place = CGSize.zero
    @State private var placed = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let side: CGFloat = geo.size.width - 40
            VStack(spacing: 0) {
                Capsule().fill(Color(white: 0.72)).frame(width: 120, height: 5).padding(.top, 14)
                Text("Adjust your photo profile").type(17, .bold, em: -0.03).padding(.top, 20)
                Spacer()
                ZStack {
                    picture(side).opacity(0.45)
                    picture(side).clipShape(Circle())
                    Circle().strokeBorder(.white, lineWidth: 1.6)
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 32))
                .contentShape(Rectangle())
                .gesture(DragGesture().onChanged { place = held(CGSize(width: placed.width + $0.translation.width, height: placed.height + $0.translation.height), side) }.onEnded { _ in placed = place }
                    .simultaneously(with: MagnifyGesture().onChanged { zoom = min(max(zoomed * $0.magnification, 1), 5); place = held(place, side) }.onEnded { _ in zoomed = zoom; placed = place }))
                .accessibilityLabel("Your picture")
                Spacer()
                PhotosPicker(selection: $pick, matching: .images) { label("Select new image") }.buttonStyle(PressBounce(scale: 0.97)).padding(.bottom, 10)
                Button { Haptic.tap(); done(cut(side)); dismiss() } label: { label("Done") }.buttonStyle(PressBounce(scale: 0.97)).padding(.bottom, 24)
            }
            .padding(.horizontal, 20)
            .frame(width: geo.size.width)
        }
        .foregroundStyle(.white)
        .presentationDetents([.large]).presentationCornerRadius(36).presentationBackground(.black)
        .onChange(of: pick) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self), let new = UIImage(data: data) else { return }
                image = new; zoom = 1; zoomed = 1; place = .zero; placed = .zero
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).type(15, .bold, em: -0.02).frame(maxWidth: .infinity, minHeight: 48).background(Paper.card, in: Capsule())
    }

    /// The picture's size when it just fills the window.
    private func filled(_ side: CGFloat) -> CGSize {
        let scale = side / max(min(image.size.width, image.size.height), 1) * zoom
        return CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }

    private func picture(_ side: CGFloat) -> some View {
        let size = filled(side)
        return Image(uiImage: image).resizable().frame(width: size.width, height: size.height).offset(place).frame(width: side, height: side).clipped()
    }

    /// No edge of the picture may come into the window.
    private func held(_ place: CGSize, _ side: CGFloat) -> CGSize {
        let size = filled(side), x = (size.width - side) / 2, y = (size.height - side) / 2
        return CGSize(width: min(max(place.width, -x), x), height: min(max(place.height, -y), y))
    }

    private func cut(_ side: CGFloat) -> UIImage {
        let size = filled(side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 600 / side
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2 + place.width, y: (side - size.height) / 2 + place.height, width: size.width, height: size.height))
        }
    }
}

/// Counts the frames that came late while the card moves, to see whether this phone keeps up.
@MainActor @Observable
final class FrameProbe: NSObject {
    private(set) var share = 0
    private(set) var rate = 60
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var late = 0
    @ObservationIgnored private var all = 0
    var slow: Bool { share >= 30 || ProcessInfo.processInfo.arguments.contains("-slowPhone") }

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        share = all > 20 ? late * 100 / all : 0
    }

    @objc private func frame(_ link: CADisplayLink) {
        if last > 0 {
            all += 1
            rate = Int((1 / max(link.duration, 0.001)).rounded())
            if link.timestamp - last > link.duration * 1.6 { late += 1 }
        }
        last = link.timestamp
    }
}

private func eased(_ t: Double) -> Double { 1 - pow(1 - min(max(t, 0), 1), 3) }
/// Goes a little too far and comes back.
private func thrown(_ t: Double) -> Double {
    let x = min(max(t, 0), 1) - 1
    return 1 + 2.4 * x * x * x + 1.4 * x * x
}

/// The finished card flies in as metal, in a burst of paper. Source: onboarding/CardMoments.kt.
private struct CardPage: View {
    let frames: FrameProbe
    let next: () -> Void
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()
    @State private var tilt = CGSize.zero

    var body: some View {
        TimelineView(.animation) { now in
            let t = still ? 2 : now.date.timeIntervalSince(start)
            scene(t)
        }
        .frame(width: screen.size.width, height: screen.size.height - screen.top)
        .contentShape(Rectangle())
        .gesture(DragGesture().onChanged { tilt = CGSize(width: min(max($0.translation.width * 0.12, -35), 35), height: min(max($0.translation.height * 0.12, -35), 35)) }
            .onEnded { _ in withAnimation(Motion.spring(0.45, 200)) { tilt = .zero } })
        .task {
            start = Date()
            frames.start()
            try? await Task.sleep(for: .seconds(3))
            frames.stop()
            if !Task.isCancelled { next() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-card")
    }

    private func scene(_ t: Double) -> some View {
        let w = screen.size.width, h = screen.size.height - screen.top
        let middle = CGPoint(x: w / 2, y: h * 0.42), card: CGFloat = min(w * 0.86, 420)
        let enter = thrown(t / 0.75), sway = cos(t * 1.4) * 7
        let words = eased((t - 0.35) / 0.6)
        return ZStack(alignment: .topLeading) {
            RadialGradient(colors: [Color(hex: 0x2A2A2A), Color(hex: 0x0E0E0E)], center: .center, startRadius: 0, endRadius: h * 0.6)
            Canvas { c, _ in glow(c, t, middle, w) }.blur(radius: 48).opacity(min(t / 0.5, 1))
            Canvas { c, _ in burst(c, t, middle, w, h) }
            IdCard(name: Pref.profileName.text, silver: true, sheen: CGFloat(0.5 + (Double(tilt.width) + sway) / 45))
                .frame(width: card)
                .rotationEffect(.degrees(-8 * enter))
                .rotation3DEffect(.degrees((1 - enter) * -55 + Double(tilt.width) + sway), axis: (0, 1, 0), perspective: 0.4)
                .rotation3DEffect(.degrees(Double(-tilt.height) + sin(t * 1.1) * 4), axis: (1, 0, 0), perspective: 0.4)
                .scaleEffect(CGFloat(0.6 + 0.4 * enter))
                .opacity(min(t / 0.25, 1))
                .position(middle)
            VStack(alignment: .leading, spacing: 4) {
                Text("Hello!").type(64, .bold, em: -0.03)
                Text("welcome to mochy!").type(15, .bold)
            }
            .opacity(words).offset(y: CGFloat(1 - words) * 40)
            .padding(.leading, 28).padding(.bottom, 40)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func glow(_ c: GraphicsContext, _ t: Double, _ middle: CGPoint, _ w: CGFloat) {
        for i in 0..<4 {
            let n = Double(i), a = t * (0.6 + n * 0.17) + n * 1.7
            let r = w * CGFloat(0.28 + 0.05 * n), x = middle.x + CGFloat(cos(a)) * w * 0.12, y = middle.y + CGFloat(sin(a * 1.3)) * w * 0.1
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(hex: 0xD7D9DE).opacity(0.22 - n * 0.04)))
        }
    }

    private func burst(_ c: GraphicsContext, _ t: Double, _ middle: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        let far = hypot(w, h), ring = eased((t - 0.12) / 1.1)
        if ring > 0, ring < 1 {
            let r = far * 0.75 * CGFloat(ring)
            c.stroke(Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.35 * (1 - ring))), lineWidth: 3 * CGFloat(1 - ring) + 1)
        }
        let time = t - 0.15, unit = w / 400, fade = min(max(1 - (time - 1.9) / 0.9, 0), 1)
        guard time > 0, fade > 0 else { return }
        for piece in Self.pieces {
            let x = middle.x + unit * CGFloat(piece.x * time + sin(time * piece.flutter) * 10)
            let y = middle.y + unit * CGFloat(piece.y * time + 450 * time * time)
            guard y < h + 20 else { continue }
            var c = c
            c.translateBy(x: x, y: y)
            c.rotate(by: .degrees(piece.spin * time))
            let wide = piece.size * unit, high = piece.high * unit * CGFloat(0.35 + 0.65 * abs(cos(time * piece.flutter)))
            let rect = CGRect(x: -wide / 2, y: -high / 2, width: wide, height: high)
            c.fill(piece.round ? Path(ellipseIn: CGRect(x: -wide / 2, y: -wide / 2, width: wide, height: wide)) : Path(rect), with: .color(piece.color.opacity(fade)))
        }
    }

    private struct Piece { let x, y, spin, flutter: Double; let size, high: CGFloat; let round: Bool; let color: Color }
    private static let pieces: [Piece] = {
        let colors: [UInt32] = [0xFFFFFF, 0xE9EAEE, 0xC4C6CC, 0x9EA1A8, 0xF5F5F7, 0x7D8088]
        return (0..<90).map { _ in
            let angle = -Double.pi / 2 + Double.random(in: -0.5...0.5) * Double.pi * 1.25, speed = Double.random(in: 260...680)
            return Piece(x: cos(angle) * speed, y: sin(angle) * speed, spin: .random(in: -360...360), flutter: .random(in: 4...12), size: .random(in: 5...11), high: .random(in: 3...9),
                         round: Bool.random(), color: Color(hex: colors.randomElement() ?? 0xFFFFFF))
        }
    }()
}

/// Shown only to phones that could not keep up a moment ago. Source: onboarding/BlurCapability.kt.
private struct WarningPage: View {
    let frames: FrameProbe
    let next: () -> Void
    @State private var disabled = !Pref.blur.on

    var body: some View {
        PaperPage(icon: "warning", title: "Warning", subtitle: "Your phone may be too weak to run blurs. Do you want to disable blur? You can always change this in Settings.") {
            Button { Haptic.tick(); disabled.toggle(); Prefs.shared.set(.blur, !disabled) } label: {
                HStack(spacing: 14) {
                    Circle().fill(Paper.badge).frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Disable Blur").type(15, .bold)
                        Text("Measured: \(UIDevice.current.model) · \(frames.share)% slow frames at \(frames.rate) Hz").type(11).foregroundStyle(Paper.muted).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    MochySwitch(on: disabled)
                }
                .padding(18).background(Paper.card, in: RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(PressBounce(scale: 0.985)).accessibilityAddTraits(.isToggle).accessibilityValue(disabled ? "On" : "Off")
            PhoneInside().frame(height: 330, alignment: .top).clipped()
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        } footer: {
            PaperButton(disabled ? "continue" : "no, continue", action: next)
        }
    }
}

/// An opened phone, its processor marked in red.
private struct PhoneInside: View {
    var body: some View {
        Canvas { c, size in
            let w = size.width - 16
            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ corner: CGFloat, _ grey: UInt32) {
                c.fill(Path(roundedRect: CGRect(x: 8 + x * w, y: y * w, width: width * w, height: height * w), cornerRadius: corner), with: .color(Color(hex: grey)))
            }
            box(0, 0, 1, 2, 46, 0x111111)
            box(0.04, 0.04, 0.92, 2, 36, 0x3A3A3A)
            box(0.07, 0.07, 0.37, 0.36, 18, 0x1B1B1B)
            for (x, y) in [(0.16, 0.16), (0.16, 0.33), (0.34, 0.16)] as [(CGFloat, CGFloat)] {
                let r = 0.065 * w, m = CGPoint(x: 8 + x * w, y: y * w)
                c.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)), with: .color(.black))
                c.stroke(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)), with: .color(Color(hex: 0x2C2C2C)), lineWidth: 4)
            }
            box(0.31, 0.3, 0.06, 0.06, 20, 0xD9D9D9)
            box(0.46, 0.07, 0.12, 0.3, 8, 0x262626)
            box(0.6, 0.08, 0.32, 0.24, 14, 0x3A1216)
            c.draw(Text("!").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(hex: 0xFF8A80)), at: CGPoint(x: 8 + 0.76 * w, y: 0.2 * w))
            box(0.68, 0.32, 0.11, 2, 0, 0x8A8A8A)
            box(0.81, 0.29, 0.07, 2, 0, 0x6A6A6A)
            box(0.58, 0.37, 0.02, 0.4, 0, 0x5A5A5A)
            box(0.07, 0.46, 0.48, 0.16, 8, 0x2A2A2A)
            c.stroke(Path(ellipseIn: CGRect(x: 8 + 0.24 * w, y: 0.72 * w, width: 0.52 * w, height: 0.52 * w)), with: .color(Color(hex: 0x565656)), lineWidth: 0.07 * w)
        }
        .accessibilityHidden(true)
    }
}

private struct PackPage: View {
    let next: () -> Void
    let skip: () -> Void
    var body: some View {
        PaperPage(icon: nil, title: "Let's pick an essential\nmodulepack") {
            Text("Say you want to stream online. A modulepack can bring its own streaming backend, its search, and a bunch of features. Next, we'll only show you modulepacks that are essential for streaming online. You can skip this and install one anytime from the module store. Until an essential modulepack is installed, Mochy still works fully as an offline, local-only player.")
                .type(15, em: -0.035).lineSpacing(3).foregroundStyle(Paper.subtitle)
        } footer: {
            Text("Modulepacks come from third parties, so removal requests go to their owners. Mochy only gives modulepacks a place to run.")
                .type(11).italic().foregroundStyle(Color(hex: 0x6A6A6A)).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4).padding(.bottom, 4)
            PaperButton("Continue", action: next)
            PaperButton("nah, skip. I'll stay offline", dark: true, action: skip)
        }
    }
}

private struct DonePage: View {
    let next: () -> Void
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { now in
            let t = still ? 2 : now.date.timeIntervalSince(start)
            let come = thrown((t - 0.15) / 0.8)
            VStack(spacing: 0) {
                PaperBadge(icon: "check", size: 68).scaleEffect(CGFloat(max(thrown(t / 0.5), 0.01)))
                Text("You're good to go").type(20, .bold).foregroundStyle(Paper.subtitle).opacity(min(max((t - 0.2) / 0.4, 0), 1)).padding(.top, 18)
                IdCard(name: Pref.profileName.text, silver: true, sheen: CGFloat(0.3 + t / 3))
                    .frame(width: min(screen.size.width * 0.86, 420))
                    .rotation3DEffect(.degrees(sin(t * 1.2) * 6), axis: (0, 1, 0), perspective: 0.4)
                    .rotationEffect(.degrees(-6 + (1 - come) * 10))
                    .offset(y: CGFloat(1 - come) * 260)
                    .opacity(min(max((t - 0.15) / 0.3, 0), 1))
                    .padding(.top, 36)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            start = Date()
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { next() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-done")
    }
}
