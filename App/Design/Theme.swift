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

    static let homeInset: CGFloat = 36
    static let pageInset: CGFloat = 24
    static let cardSpacing: CGFloat = 15
    static let cardCorner: CGFloat = 25
    static let barHeight: CGFloat = 64
    static let playerInset: CGFloat = 32
    /// What a scrolling page keeps clear at its bottom: the tab bar, the mini player and their gaps.
    static let barsInset: CGFloat = barHeight * 2 + 28
}

enum Motion {
    /// A Compose spring: damping ratio and stiffness.
    static func spring(_ damping: Double, _ stiffness: Double) -> Animation {
        .spring(response: 2 * .pi / stiffness.squareRoot(), dampingFraction: damping)
    }
    static let sheet = Animation.spring(duration: 0.42, bounce: 0.05)
    static let player = Animation.spring(duration: 0.46, bounce: 0)
    static let bars = Animation.spring(duration: 0.38, bounce: 0.05)
    static let tabs = Animation.spring(duration: 0.40, bounce: 0.08)
    static let fade = Animation.timingCurve(0.3, 0.7, 0.1, 1, duration: 0.35)
    static let pageOpen = spring(0.92, 230)
    static let pageClose = spring(0.98, 260)
}

enum Inter: String {
    case regular = "Inter24pt-Regular"
    case medium = "Inter24pt-Medium"
    case semibold = "Inter24pt-SemiBold"
    case bold = "Inter24pt-Bold"
    case extrabold = "Inter24pt-ExtraBold"
}

extension View {
    /// Mochy's text style: Inter with tight letter spacing, given in em.
    func type(_ size: CGFloat, _ weight: Inter = .semibold, em: CGFloat = -0.05) -> some View {
        font(.custom(weight.rawValue, size: size)).tracking(size * em)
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
    @MainActor static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}
