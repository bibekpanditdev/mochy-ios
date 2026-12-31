import SwiftUI

/// Mochy's girl with her phone: she breathes, blinks, and her hair and hood move. Drawn by Mochy's authors, see About. Source: welcome/WelcomeGirl.kt.
struct WelcomeGirl: View {
    let width: CGFloat
    static let aspect: CGFloat = 1858 / 1149
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()
    @State private var shown = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { now in
            drawing(GirlPose(at: still ? 0 : now.date.timeIntervalSince(start)))
        }
        .frame(width: width, height: width * Self.aspect, alignment: .topLeading)
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 40)
        .onAppear { withAnimation(Motion.spring(0.9, 90)) { shown = true } }
        .accessibilityHidden(true)
    }

    private func drawing(_ pose: GirlPose) -> some View {
        let s: CGFloat = width / 1149
        let neck = UnitPoint(x: (725 - 225) / 1149, y: (812 - 178) / 1858), wrist = UnitPoint(x: (1125 - 225) / 1149, y: (1120 - 178) / 1858)
        return ZStack(alignment: .topLeading) {
            layer("mochy/onboarding_girl_base", CGRect(x: 255, y: 208, width: 1079, height: 1828), s) {
                $0.distortionEffect(ShaderLibrary.girlBase(.float(s), .float(pose.turn), .float(pose.head), .float(pose.phone), .float2(pose.moveX, pose.moveY)), maxSampleOffset: CGSize(width: 12, height: 12))
            }
            ZStack(alignment: .topLeading) {
                eye("mochy/onboarding_girl_eye_l", "mochy/onboarding_girl_eye_l_closed", CGRect(x: 563, y: 507, width: 127, height: 70), CGRect(x: 562, y: 528, width: 122, height: 37), s, pose.eyes)
                eye("mochy/onboarding_girl_eye_r", "mochy/onboarding_girl_eye_r_closed", CGRect(x: 769, y: 543, width: 126, height: 73), CGRect(x: 778, y: 571, width: 125, height: 32), s, pose.eyes)
                layer("mochy/onboarding_girl_mouth", CGRect(x: 663, y: 636, width: 98, height: 107), s) {
                    $0.scaleEffect(x: 1 + 0.05 * (1 - pose.mouth), y: pose.mouth, anchor: UnitPoint(x: 0.5, y: 0.09))
                }
                layer("mochy/onboarding_girl_hair", CGRect(x: 421, y: 210, width: 631, height: 637), s) {
                    $0.distortionEffect(ShaderLibrary.girlHair(.float(s), .float(pose.turn)), maxSampleOffset: CGSize(width: 8, height: 4))
                }
            }
            .frame(width: width, height: width * Self.aspect, alignment: .topLeading)
            .rotationEffect(.degrees(pose.head), anchor: neck)
            ZStack(alignment: .topLeading) {
                phone(s)
                layer("mochy/onboarding_girl_phone_hand", CGRect(x: 978, y: 762, width: 356, height: 282), s) { $0 }
            }
            .frame(width: width, height: width * Self.aspect, alignment: .topLeading)
            .rotationEffect(.degrees(pose.phone), anchor: wrist)
            .offset(x: pose.moveX * s, y: pose.moveY * s)
            layer("mochy/onboarding_girl_motion", CGRect(x: 938, y: 763, width: 79, height: 217), s) { $0 }
                .offset(x: pose.moveX * s / 2, y: pose.moveY * s / 2)
        }
        .frame(width: width, height: width * Self.aspect, alignment: .topLeading)
        .scaleEffect(x: 1 + 0.0012 * pose.breath, y: 1 + 0.0045 * pose.breath, anchor: .bottom)
    }

    private func layer(_ name: String, _ rect: CGRect, _ s: CGFloat, _ change: (AnyView) -> some View) -> some View {
        change(AnyView(Image(name).resizable().frame(width: rect.width * s, height: rect.height * s)))
            .offset(x: (rect.minX - 225) * s, y: (rect.minY - 178) * s)
    }

    private func eye(_ name: String, _ closed: String, _ open: CGRect, _ shut: CGRect, _ s: CGFloat, _ amount: CGFloat) -> some View {
        let seen: CGFloat = smoothstep(0.12, 0.45, amount)
        // The lid comes down to where the closed eye lies.
        let lid = UnitPoint(x: 0.5, y: (shut.minY + shut.height * 0.8 - open.minY) / open.height)
        return ZStack(alignment: .topLeading) {
            layer(name, open, s) { $0.scaleEffect(x: 1, y: 0.15 + 0.85 * amount, anchor: lid) }.opacity(Double(seen))
            layer(closed, shut, s) { $0 }.opacity(Double(1 - seen))
        }
    }

    private func phone(_ s: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 23 * s)
            .fill(LinearGradient(colors: [Color(hex: 0x5C5C5C), Color(hex: 0x3B3B3B)], startPoint: .top, endPoint: .bottom))
            .overlay { Image("mochyMark").resizable().scaledToFit().frame(width: 104 * s).foregroundStyle(.white.opacity(0.92)) }
            .padding(3.4 * s).background(.black, in: RoundedRectangle(cornerRadius: 24 * s))
            .padding(2.6 * s).background(.white, in: RoundedRectangle(cornerRadius: 26 * s))
            .frame(width: 249.7 * s, height: 537.8 * s)
            .rotationEffect(.degrees(6.31))
            .offset(x: (1141.9 - 225 - 124.85) * s, y: (845.4 - 178 - 268.9) * s)
    }
}

/// Where everything is at one moment. One round takes eight seconds.
private struct GirlPose {
    let turn, head, phone, moveX, moveY, breath: Double
    let eyes, mouth: CGFloat

    init(at t: Double) {
        turn = 2 * .pi * t / 8
        breath = sin(turn * 2)
        head = 0.75 * sin(turn) + 0.2 * sin(turn * 2 + 0.8)
        phone = 0.5 * sin(turn + 1.9)
        moveX = sin(turn + 2.4)
        moveY = 1.4 * sin(turn * 2 + 0.5)
        mouth = CGFloat(1 - 0.07 * (0.5 - 0.5 * cos(turn * 2)))
        eyes = Self.lids(t)
    }

    /// Blinks come every two to six seconds, now and then two in a row.
    private static func lids(_ t: Double) -> CGFloat {
        var at = 1.6, twice = false, n = 0.0
        while t > at + 1 {
            n += 1
            at += 2.4 + 3.4 * noise(n)
            twice = noise(n + 0.5) < 0.22
        }
        let first = blink(t - at)
        return twice ? min(first, blink(t - at - 0.42)) : first
    }

    private static func noise(_ n: Double) -> Double {
        let s = sin(n * 12.9898) * 43758.5453
        return s - s.rounded(.down)
    }

    private static func blink(_ s: Double) -> CGFloat {
        s < 0 || s > 0.4 ? 1 : s < 0.12 ? 1 - smoothstep(0, 0.12, CGFloat(s)) : smoothstep(0.18, 0.4, CGFloat(s))
    }
}

/// "Welcome" in many languages, in thin lines, drifting left and right. Source: welcome/WelcomeBackdrop.kt.
struct WelcomeWords: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var words: [UIImage] = []

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || words.isEmpty)) { now in
            Canvas { c, area in
                guard !words.isEmpty else { return }
                let t = now.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                let gap = size * 0.45, length = words.reduce(0) { $0 + $1.size.width + gap }
                for row in 0..<Int((area.height / (size * 0.92)).rounded(.up)) {
                    let way: CGFloat = CGFloat(t) * size * 0.18 * (row.isMultiple(of: 2) ? 1 : -1)
                    let shift: CGFloat = (way + CGFloat(row) * length * 0.37).truncatingRemainder(dividingBy: length)
                    var x: CGFloat = -(shift < 0 ? shift + length : shift)
                    var i = row * 7
                    while x < area.width {
                        let word = words[i % words.count]
                        if x + word.size.width > 0 { c.draw(Image(uiImage: word), at: CGPoint(x: x, y: CGFloat(row) * size * 0.92), anchor: .topLeading) }
                        x += word.size.width + gap
                        i += 1
                    }
                }
            }
        }
        .opacity(words.isEmpty ? 0 : 1)
        .animation(.easeOut(duration: 0.7), value: words.isEmpty)
        .task {
            words = ["WELCOME", "SELAMAT DATANG", "ようこそ", "欢迎", "환영합니다", "BIENVENIDO", "BIENVENUE", "WILLKOMMEN", "BENVENUTO", "BEM-VINDO", "ДОБРО ПОЖАЛОВАТЬ", "أهلاً وسهلاً",
                     "स्वागत है", "ยินดีต้อนรับ", "CHÀO MỪNG", "HOŞ GELDİNİZ", "WELKOM", "SUGENG RAWUH", "MABUHAY", "ΚΑΛΩΣ ΗΡΘΑΤΕ"].map { outlined($0, size: size, color: UIColor(white: 0.2, alpha: 1), line: 1) }
        }
        .accessibilityHidden(true)
    }
}

/// Text as thin lines around its letters, which SwiftUI's own text can't draw.
@MainActor func outlined(_ text: String, size: CGFloat, color: UIColor, line: CGFloat) -> UIImage {
    let font = UIFont(name: Inter.bold.rawValue, size: size) ?? .boldSystemFont(ofSize: size)
    let words = NSAttributedString(string: text, attributes: [.font: font, .strokeColor: color, .strokeWidth: line / size * 100, .kern: size * -0.02])
    let format = UIGraphicsImageRendererFormat()
    format.scale = 2
    let room = words.size()
    return UIGraphicsImageRenderer(size: CGSize(width: ceil(room.width) + 4, height: ceil(room.height)), format: format).image { _ in words.draw(at: CGPoint(x: 2, y: 0)) }
}

/// The light curtain that sweeps from left to right after the first page. Source: onboarding/WelcomeWipe.kt.
struct WipeCurtain: View, Animatable {
    static let travel: CGFloat = 2.45
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    @State private var word: UIImage?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, right = w * progress
            Color(hex: 0xD9D9D9)
                .overlay(alignment: .bottomTrailing) {
                    if let word {
                        Image(uiImage: word).rotationEffect(.degrees(-90)).frame(width: word.size.height, height: word.size.width)
                            .offset(x: -w * 0.02, y: word.size.width * 0.04 - progress / Self.travel * h * 0.12)
                    }
                }
                .frame(width: w * 1.45, height: h)
                .clipped()
                .offset(x: right - w * 1.45)
                .onAppear { word = outlined("MOCHYMOCHYMOCHY", size: w * 0.44, color: UIColor(white: 0.7, alpha: 1), line: 1.6) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
