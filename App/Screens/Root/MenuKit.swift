import AVFoundation
import MediaPlayer
import SwiftUI

/// The dark sheet behind every menu. Source: ui/player/menu/MenuSheet.kt.
struct MenuSheet<Header: View, Content: View>: View {
    /// Stays low, so a YouTube video above it is never covered.
    var low = false
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                header.padding(.bottom, 10)
                content
            }
            .padding(.horizontal, 20).padding(.top, 38).padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { if let text = router.message { Note(text: text).padding(.bottom, 12) } }
        .mochySheet(low ? [.fraction(0.56)] : [.fraction(0.56), .fraction(0.94)])
    }
}

extension View {
    /// Mochy's sheet: nearly black, with a long white bar to pull it by. The page fades out below the bar unless a picture reaches up to it.
    /// Source: ui/component/PopupSheet.kt and SheetHandle.kt.
    func mochySheet(_ heights: Set<PresentationDetent> = [.fraction(0.86)], ground: Color = Theme.menu, fades: Bool = true) -> some View {
        overlay(alignment: .top) {
            Capsule().fill(.white.opacity(0.7)).frame(width: 120, height: 5).padding(.top, 13.5)
                .frame(maxWidth: .infinity).frame(height: 38, alignment: .top)
                .background(LinearGradient(colors: [ground, ground.opacity(0)], startPoint: .top, endPoint: .bottom).opacity(fades ? 1 : 0))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .presentationDetents(heights)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(30)
        .presentationBackground(ground)
        .preferredColorScheme(.dark)
    }
}

/// A short message on glass.
struct Note: View {
    let text: String
    var body: some View {
        Text(text)
            .type(14, .semibold, em: -0.03)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background { Glass(shape: Capsule()) }
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

struct MenuHeader<End: View>: View {
    let cover: Cover
    let title: String
    let detail: String
    var size: CGFloat = 52
    @ViewBuilder let end: End

    var body: some View {
        HStack(spacing: 14) {
            CoverImage(cover).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).type(16, .bold).foregroundStyle(.white).lineLimit(1)
                Text(detail).type(12, .medium, em: -0.02).foregroundStyle(Color(hex: 0xB3B3B3)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            end
        }
    }
}

/// The heart at the end of a menu's header.
struct MenuHeart: View {
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(on ? "heartFill" : "heart").resizable().scaledToFit().frame(width: 21, height: 21)
                .foregroundStyle(on ? Color(hex: 0xFF5D73) : .white)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.84))
        .accessibilityLabel(on ? "Unlike" : "Like")
    }
}

/// The drawing of one line, for menus that put it in a button or a link of their own.
struct MenuRow: View {
    let icon: String
    let title: String
    var detail: String?
    var red = false
    var on: Bool?

    var body: some View {
        HStack(spacing: 14) {
            Ic(icon, 20)
            Text(title).type(14, .semibold, em: -0.02).lineLimit(1)
            Spacer(minLength: 8)
            if let detail { Text(detail).type(12, .medium, em: -0.02).monospacedDigit().foregroundStyle(Theme.secondary) }
            if let on { MochySwitch(on: on) }
        }
        .foregroundStyle(red ? Color(hex: 0xFF6B6B) : .white)
        .padding(.horizontal, 14)
        .frame(minHeight: on == nil ? 54 : 60)
        .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }
}

struct MenuButton: View {
    let icon: String
    let title: String
    var detail: String?
    var red = false
    var on: Bool?
    /// Why this can't be done here. The line is dimmed and says so when tapped.
    var why: String?
    let action: () -> Void
    @Environment(Router.self) private var router

    init(_ icon: String, _ title: String, detail: String? = nil, red: Bool = false, on: Bool? = nil, why: String? = nil, action: @escaping () -> Void = {}) {
        self.icon = icon; self.title = title; self.detail = detail; self.red = red; self.on = on; self.why = why; self.action = action
    }

    var body: some View {
        Button { Haptic.tap(); if let why { router.say(why) } else { action() } } label: { MenuRow(icon: icon, title: title, detail: detail, red: red, on: on) }
            .buttonStyle(PressBounce(scale: 0.98))
            .opacity(why == nil ? 1 : 0.35)
            .accessibilityHint(why ?? "")
            .accessibilityAddTraits(on == nil ? [] : .isToggle)
            .accessibilityValue(on.map { $0 ? "On" : "Off" } ?? "")
            .accessibilityIdentifier("menu-" + title)
    }
}

/// The tall cards that stand in pairs above the lines.
struct MenuCardFace: View {
    let icon: String
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Ic(icon, 20)
            Spacer(minLength: 0)
            Text(title).type(14, .semibold, em: -0.02).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .leading)
        .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(Rectangle())
    }
}

struct MenuCard: View {
    let icon: String
    let title: String
    var why: String?
    let action: () -> Void
    @Environment(Router.self) private var router

    init(_ icon: String, _ title: String, why: String? = nil, action: @escaping () -> Void = {}) {
        self.icon = icon; self.title = title; self.why = why; self.action = action
    }

    var body: some View {
        Button { Haptic.tap(); if let why { router.say(why) } else { action() } } label: { MenuCardFace(icon: icon, title: title) }
            .buttonStyle(PressBounce(scale: 0.97))
            .opacity(why == nil ? 1 : 0.35)
            .accessibilityHint(why ?? "")
            .accessibilityIdentifier("menu-" + title)
    }
}

/// Shares a web page or a file. Dimmed until there is something to share.
struct ShareCard: View {
    let item: URL?
    var card = true
    @Environment(Router.self) private var router

    var body: some View {
        if let item {
            ShareLink(item: item) { face }.buttonStyle(PressBounce(scale: 0.97))
        } else {
            Button { router.say("There is no link for this one.") } label: { face }.opacity(0.35)
        }
    }

    @ViewBuilder private var face: some View {
        if card { MenuCardFace(icon: "share", title: "Share") } else { MenuRow(icon: "share", title: "Share") }
    }
}

/// Two cards side by side.
struct MenuPair<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { HStack(spacing: 10) { content }.padding(.bottom, 2) }
}

/// The phone's own volume, under the name of what is playing it. Source: ui/player/menu/DeviceMenuRows.kt.
struct VolumeCard: View {
    @State private var volume = Double(AVAudioSession.sharedInstance().outputVolume)
    @State private var control = PhoneVolume()
    @State private var route = AudioRoute.now()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Ic("volume_up", 20)
                Text(route.name).type(14, .semibold, em: -0.02).lineLimit(1)
            }
            HStack(spacing: 14) {
                Ic("volume_down", 16)
                MochySlider(value: Binding(get: { volume }, set: { volume = $0; control.set($0) }), range: 0...1, height: 6).accessibilityLabel("Volume")
                Ic("volume_up", 16)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 14)
        .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 16))
        .background { SystemVolume(control: control).frame(width: 1, height: 1).opacity(0.011).allowsHitTesting(false).accessibilityHidden(true) }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume).receive(on: RunLoop.main)) { volume = Double($0) }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in route = AudioRoute.now() }
    }
}

/// iOS lets an app move the volume only through this slider of its own, so it has to stand somewhere on the screen.
@MainActor
final class PhoneVolume {
    let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 80, height: 20))
    var now: Double { Double(AVAudioSession.sharedInstance().outputVolume) }

    func set(_ new: Double) {
        let slider = view.subviews.compactMap { $0 as? UISlider }.first
        slider?.setValue(Float(new), animated: false)
        slider?.sendActions(for: .valueChanged)
    }
}

struct SystemVolume: UIViewRepresentable {
    let control: PhoneVolume
    func makeUIView(context: Context) -> MPVolumeView { control.view }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
