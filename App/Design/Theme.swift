import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    init(_ rgb: SIMD3<Double>) { self.init(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z) }
}

/// Mochy's colours and sizes. Sources are listed in docs/UI_SPEC.md, section 2.
enum Theme {
    static let field = Color(hex: 0x141416)
    static let fieldFocused = Color(hex: 0x1E1E21)
    static let tile = Color(hex: 0x121214)
    static let tileHigh = Color(hex: 0x1C1C1F)
    static let divider = Color(hex: 0x232326)
    static let secondary = Color(hex: 0x9A9AA0)
    static let placeholder = Color(hex: 0x77777D)
    static let bone = Color(hex: 0xD9D9D9, opacity: 0.22)
    static let pill = Color.white.opacity(0.64)
    static let pillContent = Color(hex: 0x2F2F2F)
    static let glass = Color(hex: 0x131313)
    static let chipTrack = Color(hex: 0x161618)
    static let chip = Color(hex: 0x232326)
    static let chipSelected = Color(hex: 0x3D3D41)
    static let settingsCard = Color(hex: 0x171718)
    static let profileCard = Color(hex: 0x131313)
    static let sheet = Color(hex: 0x1A1A1C)
    /// The sheet behind a menu and the cards on it.
    static let menu = Color(hex: 0x0B0B0C)
    static let menuCard = Color(hex: 0x161619)

    static let homeInset: CGFloat = 36
    static let pageInset: CGFloat = 24
    static let cardSpacing: CGFloat = 15
    /// Rounded corners on Customise.
    @MainActor static var cardCorner: CGFloat { CGFloat(Prefs.shared.number(.corners)) }
    /// The same roundness for a small cover, which was drawn for 25.
    @MainActor static func corner(_ size: CGFloat) -> CGFloat { size * cardCorner / 25 }
    static let barHeight: CGFloat = 64
    static let playerInset: CGFloat = 32
    /// What a scrolling page keeps clear at its bottom: the tab bar, the mini player and their gaps.
    static let barsInset: CGFloat = barHeight * 2 + 28
}

enum Motion {
    /// A Compose spring: damping ratio and stiffness.
    static func spring(_ damping: Double, _ stiffness: Double) -> Animation {
        paced(.spring(response: 2 * .pi / stiffness.squareRoot(), dampingFraction: damping))
    }
    /// Fast at first, then a long way to rest.
    static func rise(_ seconds: Double) -> Animation { paced(.timingCurve(0.22, 1, 0.36, 1, duration: seconds)) }
    static var sheet: Animation { curve(.sheets) }
    static var player: Animation { curve(.player) }
    static var bars: Animation { curve(.bars) }
    static var letGo: Animation { MotionGroup.taps.preset == nil ? spring(0.38, 520) : curve(.taps) }
    static var tabs: Animation { curve(.tabs) }
    static var fade: Animation { curve(.fades) }
    static var pageOpen: Animation { curve(.pages) }
    static var pageClose: Animation { MotionGroup.pages.preset == nil ? spring(0.98, 260) : curve(.pages) }

    private static func curve(_ group: MotionGroup) -> Animation { paced((group.preset?.curve ?? group.normal).animation) }

    /// Follows the Animation card on Customise.
    private static func paced(_ animation: Animation) -> Animation {
        guard Pref.animation.on else { return .linear(duration: 0.01) }
        return animation.speed(max(Pref.animationSpeed.number, 0.25))
    }
}

/// How a value gets from 0 to 1.
struct MotionCurve: Equatable {
    var seconds: Double
    /// A spring with this much bounce, or a cubic curve when nil.
    var bounce: Double?
    var points: [Double] = []

    var animation: Animation {
        if let bounce { return .spring(duration: seconds, bounce: bounce) }
        return .timingCurve(points[0], points[1], points[2], points[3], duration: seconds)
    }

    /// The value at a share of the time, for drawing it.
    func value(_ t: Double) -> Double {
        if let bounce { return Spring(duration: seconds, bounce: bounce).value(target: 1, time: t * seconds) }
        return UnitCurve.bezier(startControlPoint: UnitPoint(x: points[0], y: points[1]), endControlPoint: UnitPoint(x: points[2], y: points[3])).value(at: t)
    }
}

/// What the curves on Customize belong to. Sources: MotionGroup in ui/theme, MotionPresets.kt.
enum MotionGroup: String, CaseIterable, Identifiable {
    case sheets = "Sheets", player = "Player", pages = "Pages", bars = "Bars", tabs = "Tabs", taps = "Taps", fades = "Fades"
    var id: String { rawValue }

    var normal: MotionCurve {
        switch self {
        case .sheets: MotionCurve(seconds: 0.42, bounce: 0.05)
        case .player: MotionCurve(seconds: 0.46, bounce: 0)
        case .pages: MotionCurve(seconds: 0.41, bounce: 0.08)
        case .bars: MotionCurve(seconds: 0.38, bounce: 0.05)
        case .tabs: MotionCurve(seconds: 0.40, bounce: 0.08)
        case .taps: MotionCurve(seconds: 0.28, bounce: 0.62)
        case .fades: MotionCurve(seconds: 0.35, points: [0.3, 0.7, 0.1, 1])
        }
    }

    static let presets: [(name: String, curve: MotionCurve)] = [
        ("Smooth", .init(seconds: 0.5, bounce: 0)), ("Snappy", .init(seconds: 0.28, bounce: 0.04)), ("Bouncy", .init(seconds: 0.5, bounce: 0.3)), ("Gentle", .init(seconds: 0.75, bounce: 0)),
        ("Ease", .init(seconds: 0.4, points: [0.25, 0.1, 0.25, 1])), ("Sharp", .init(seconds: 0.24, points: [0.2, 0, 0, 1])), ("Overshoot", .init(seconds: 0.45, points: [0.34, 1.4, 0.64, 1])),
    ]

    /// The chosen preset. Nil while the group moves as Mochy meant it.
    var preset: (name: String, curve: MotionCurve)? {
        guard let chosen = Pref.curves.list.first(where: { $0.hasPrefix(rawValue + "=") }) else { return nil }
        return Self.presets.first { chosen == "\(rawValue)=\($0.name)" }
    }

    @MainActor func choose(_ name: String?) {
        Prefs.shared.set(.curves, Pref.curves.list.filter { !$0.hasPrefix(rawValue + "=") } + (name.map { ["\(rawValue)=\($0)"] } ?? []))
    }
}

/// Text in the font its role has on Customise: headings from 26 points, bold text from 16 is a sub heading, the rest is Global.
struct MochyType: ViewModifier {
    let size: CGFloat
    let weight: Inter
    let em: CGFloat
    func body(content: Content) -> some View {
        let shown = size * Self.growth(size)
        // Mochy sets -0.05 almost everywhere. The looser values on small text were guesses, made before it was measured.
        let tight = size < 24 && em <= 0 && em > -0.031 ? -0.05 : em
        content.font(AppFont.font(AppFont.Role(size: size, weight: weight), shown, weight)).tracking(shown * tight)
    }

    /// The recording this app is drawn after has small text 8 % larger than Mochy's code says, and headings as they are: Android's larger font size works that way.
    static func growth(_ size: CGFloat) -> CGFloat { 1 + 0.08 * min(max((24 - size) / 10, 0), 1) }
}

enum Inter: String {
    case light = "Inter24pt-Light"
    case regular = "Inter24pt-Regular"
    case medium = "Inter24pt-Medium"
    case semibold = "Inter24pt-SemiBold"
    case bold = "Inter24pt-Bold"
    case extrabold = "Inter24pt-ExtraBold"
}

extension View {
    /// Mochy's text style: Inter with tight letter spacing, given in em.
    func type(_ size: CGFloat, _ weight: Inter = .semibold, em: CGFloat = -0.05) -> some View {
        modifier(MochyType(size: size, weight: weight, em: em))
    }

    /// Room for the floating bars at the end of a scrolling page.
    func clearsBars() -> some View {
        contentMargins(.bottom, Theme.barsInset, for: .scrollContent)
            .scrollIndicators(.hidden)
    }
}

func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

func smoothstep(_ from: CGFloat, _ to: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = min(max((x - from) / (to - from), 0), 1)
    return t * t * (3 - 2 * t)
}

extension TimeInterval {
    /// 3:07, or 1:02:09 past an hour.
    var clock: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let s = Int(self)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

enum Haptic {
    @MainActor static func tick() {
        guard Pref.haptics.on else { return }
        if Pref.strongHaptics.on { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() } else { UISelectionFeedbackGenerator().selectionChanged() }
    }
    @MainActor static func tap() {
        guard Pref.haptics.on else { return }
        UIImpactFeedbackGenerator(style: Pref.strongHaptics.on ? .heavy : .light).impactOccurred()
    }
}
