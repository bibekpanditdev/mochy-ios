import SwiftUI

/// How one song becomes the next, and what Pause and Play sound like. Source: ui/screens/settings/CrossmixSettingsScreen.kt.
struct TransitionView: View {
    @Environment(Router.self) private var router
    /// CrossMix was opened to look at. It can't be chosen.
    @State private var peek = false
    private let prefs = Prefs.shared
    private static let why = "CrossMix lines songs up on their beat with Mochy's own engine, which isn't built for iPhone. Auto and Manual Crossfade do work."

    var body: some View {
        let mode = prefs.text(.transition), wide = peek || mode == "Off" ? 2 : mode == "Auto" ? 0 : 1
        SettingsPage(title: "Transition", back: "Audio Lab") { _ in
            heading("Music transitions")
            LabCard(padding: 10) {
                LabToggle("Gapless playback without crossfade", on: mode == "Off", id: "switch-gapless") { choose(mode == "Off" ? "Auto" : "Off") }
            }
            .padding(.bottom, 10)
            CardGrid(wide: wide) {
                card("Auto Crossfade", .auto, overlap: 0.3, open: mode == "Auto" && !peek, chosen: mode == "Auto") { choose("Auto") } options: { EmptyView() }
                card("Manual Crossfade", .manual, overlap: 0.08 + 0.42 * (prefs.number(.crossSeconds) - 1) / 19, open: mode == "Manual" && !peek, chosen: mode == "Manual") { choose("Manual") } options: {
                    VStack(spacing: 0) {
                        LabSlider("Length", .crossSeconds, 1...20, step: 1) { "\(Int($0))s" }
                        ends("1s", "20s")
                    }
                    .padding(.horizontal, 6).padding(.top, 10)
                }
                card("CrossMix", .crossMix, overlap: 0.42, open: peek, chosen: false) {
                    withAnimation(Motion.spring(0.86, 360)) { peek = true }
                    router.say(Self.why)
                } options: { crossMix }
            }
            .padding(.bottom, 12)
            if mode != "Off" { LabCard(padding: 10) { LabToggle("Keep gapless albums intact", .gaplessAlbums) }.transition(.opacity) }
            heading("Pause, play, forward and backward transitions").padding(.top, 28)
            fades
            LabNote("Works for your own files and songs from Audius. YouTube's own player can't fade.").padding(.horizontal, 6).padding(.top, 12)
        }
        .animation(.easeInOut(duration: 0.3), value: mode == "Off")
    }

    private func choose(_ mode: String) { withAnimation(Motion.spring(0.86, 360)) { peek = false; prefs.set(.transition, mode) } }

    private func heading(_ text: String) -> some View {
        Text(text).type(17, .semibold, em: -0.012).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 4).padding(.trailing, 16).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
    }
    private func ends(_ low: String, _ high: String) -> some View {
        HStack { Text(low); Spacer(); Text(high) }.type(11, .regular, em: 0).foregroundStyle(Lab.soft).accessibilityHidden(true)
    }

    // MARK: Between songs

    private func card<Options: View>(_ title: String, _ style: CrossArt.Style, overlap: Double, open: Bool, chosen: Bool, pick: @escaping () -> Void, @ViewBuilder options: () -> Options) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { Haptic.tick(); pick() } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(title).type(15, .semibold, em: -0.02).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if open, chosen { Text("SELECTED").type(10, .semibold, em: 0.08).foregroundStyle(Lab.soft).transition(.opacity) }
                    }
                    .frame(height: 18).padding(.horizontal, 2)
                    CrossArt(style: style, overlap: overlap, on: chosen, height: open ? 156 : 80)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(open)
            .accessibilityLabel(title).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier("mode-" + title)
            if open { options().transition(.opacity) }
        }
        .padding(14).background(Lab.card, in: RoundedRectangle(cornerRadius: 26)).clipShape(RoundedRectangle(cornerRadius: 26)).id(title)
    }

    private var crossMix: some View {
        Button { Haptic.tap(); router.say(Self.why) } label: {
            VStack(alignment: .leading, spacing: 0) {
                control("Transition", "Let Mochy pick the one that fits each pair, or hear the same one every time")
                HStack { Text("Let Mochy choose").type(15, .semibold, em: -0.02).foregroundStyle(.white); Spacer(); Ic("expand_more", 22).foregroundStyle(Lab.soft) }
                    .padding(.leading, 16).padding(.trailing, 12).frame(height: 50).background(Color(hex: 0x141416), in: RoundedRectangle(cornerRadius: 16)).padding(.bottom, 18)
                control("Length", "How long the two songs play together. Long blends need two songs that lock on the beat.")
                LabSegments(names: ["Short", "Medium", "Long"], selected: "Medium") { _ in }.padding(.horizontal, 6).padding(.bottom, 18)
                control("Tempo match", "How far the slower song may be sped up so its beat lands on the other's. Off only locks songs already at one tempo.")
                LabSegments(names: ["Off", "Gentle", "Full"], selected: "Full") { _ in }.padding(.horizontal, 6).padding(.bottom, 10)
                ForEach(["Always mix", "Stunts"], id: \.self) { name in
                    HStack { Text(name).type(15, .semibold, em: -0.02).foregroundStyle(.white); Spacer(); MochySwitch(on: true) }.padding(.horizontal, 6).padding(.vertical, 8)
                }
            }
            .allowsHitTesting(false).padding(.top, 16).opacity(0.4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel("CrossMix options, not on iPhone").accessibilityHint(Self.why)
    }

    private func control(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).type(15, .semibold, em: -0.02).foregroundStyle(.white)
            Text(detail).type(12, .regular, em: -0.01).foregroundStyle(Lab.soft)
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.bottom, 12)
    }

    // MARK: Pause, play and skips

    private var fades: some View {
        let on = prefs.on(.fade), blends = prefs.on(.fadeSkips), saving = Connection.shared.saving
        return LabCard {
            FadeArt(on: on, seconds: prefs.number(.fadeSeconds), effect: FadeEffect(rawValue: prefs.text(.fadeEffect)) ?? .none).padding(.bottom, 10)
            LabToggle("Enable fade", .fade)
            LabToggle("Blend skips", .fadeSkips)
            if blends {
                VStack(alignment: .leading, spacing: 4) {
                    LabSlider("Songs loaded ahead", .fadeAhead, 1...4, step: 1, on: !saving) { "\(Int($0)) song\(Int($0) == 1 ? "" : "s")" }
                    LabNote(saving ? "Data saver is on, so only the next song loads ahead." : "More songs ahead keeps the fade smooth when you skip a few in a row. It uses a little more data.")
                }
                .padding(.horizontal, 6).padding(.bottom, 6).transition(.opacity)
            }
            if on || blends {
                VStack(spacing: 0) {
                    LabSlider("Length", .fadeSeconds, 0.5...10, step: 0.5) { "\($0.formatted(.number.precision(.fractionLength(0...1))))s" }
                    ends("0.5s", "10s")
                }
                .padding(.horizontal, 6).id("Fade length").transition(.opacity)
            }
            if on {
                VStack(alignment: .leading, spacing: 0) {
                    control("Layered effect", "A CrossMix effect over the fade, like an echo trail or the record spinning back")
                    LabSelect(names: FadeEffect.allCases.map(\.rawValue), selected: prefs.text(.fadeEffect), label: "Layered effect") { prefs.set(.fadeEffect, $0) }
                }
                .padding(.top, 14).padding(.bottom, 4).id("Layered effect").transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: on).animation(.easeInOut(duration: 0.3), value: blends)
    }
}

/// Two small cards side by side and the wide one below. A new choice grows down while the old one climbs back.
/// Source: ui/screens/settings/TransitionModeCards.kt.
private struct CardGrid: Layout {
    /// How far each card is the wide one, 0 to 1.
    private var share: AnimatablePair<Double, AnimatablePair<Double, Double>>
    init(wide: Int) { share = .init(wide == 0 ? 1 : 0, .init(wide == 1 ? 1 : 0, wide == 2 ? 1 : 0)) }
    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> { get { share } set { share = newValue } }

    private func frames(_ total: CGFloat, _ cards: Subviews) -> [CGRect] {
        let shares = [share.first, share.second.first, share.second.second].map { CGFloat($0) }
        // Where a card starts when another one is wide: the first of the two small ones is on the left.
        let starts: [[CGFloat]] = [[0, 0, 0.5], [0, 0, 0.5], [0, 0.5, 0]]
        return cards.indices.map { i in
            var x: CGFloat = 0
            for wide in 0..<3 { x += shares[wide] * starts[wide][i] }
            let width = max((0.5 + 0.5 * shares[i]) * (total + 10) - 10, 1)
            let height = cards[i].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            return CGRect(x: x * (total + 10), y: shares[i] * 146, width: width, height: height)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340
        return CGSize(width: width, height: frames(width, subviews).map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (card, frame) in zip(subviews, frames(bounds.width, subviews)) {
            card.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

/// The end of one song and the start of the next, crossing. Source: ui/screens/settings/TransitionPicture.kt.
private struct CrossArt: View {
    enum Style { case auto, manual, crossMix }
    let style: Style
    let overlap: Double
    let on: Bool
    let height: CGFloat

    var body: some View {
        LabPicture(height: height, moves: on) { c, size, t, beat in
            let span = beat.ease("span", overlap, speed: 7), lit = beat.ease("on", on ? 1 : 0, speed: 6)
            let left = min(max(size.width * 0.06, 10), 22), right = size.width - left, wide = right - left
            let middle = CGPoint(x: size.width / 2, y: size.height / 2), half = size.height * 0.3
            let fade = max(wide * span, 1), start = left + (wide - fade) / 2
            func opening(_ x: CGFloat) -> CGFloat {
                let p = ((x - start) / fade).clamped, soft = p * p * (3 - 2 * p)
                let eased = style == .manual ? 0.35 * p + 0.65 * soft : p * p * p * (p * (p * 6 - 15) + 10)
                return 1 - 2 * eased
            }

            let light = left + (CGFloat((t * 0.16).truncatingRemainder(dividingBy: 1)) * 1.3 - 0.15) * wide
            let breath = 0.94 + 0.1 * CGFloat(beat.level) * lit
            let count = Int((wide - 4.5) / 4.5), first = left + (wide - CGFloat(count) * 4.5) / 2
            for i in 0...max(count, 0) {
                let x = first + CGFloat(i) * 4.5, u = (x - left) / wide, open = abs(opening(x))
                let away = (x - light) / (wide * 0.08), near = exp(-away * away) * lit
                let edge = smoothstep(0, 0.08, u) * smoothstep(0, 0.08, 1 - u)
                let loud = Self.loudness(i, x < middle.x ? 0 : 2.9)
                let reach = max(half * open * loud * (breath + 0.14 * near), 0.8)
                let glow = min((0.22 + 0.5 * open) * edge + 0.35 * near, 1)
                c.line(CGPoint(x: x, y: middle.y - reach), CGPoint(x: x, y: middle.y + reach), .white.opacity(glow), 1.8)
            }

            if style == .crossMix {
                let radius = max(fade * 0.5, size.height * 0.45), strong = 0.07 + 0.08 * lit + 0.16 * CGFloat(beat.punch) * lit
                let halo = Gradient(stops: [.init(color: .white.opacity(strong), location: 0), .init(color: .white.opacity(strong * 0.35), location: 0.45), .init(color: .clear, location: 1)])
                c.fill(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)), with: .radialGradient(halo, center: middle, startRadius: 0, endRadius: radius))
                let reach = fade * 0.55 + 8
                for k in 0..<3 {
                    let phase = CGFloat(k) * 2.0944 + CGFloat((t * 1.4).truncatingRemainder(dividingBy: 2 * .pi))
                    func strand(_ x: CGFloat) -> CGFloat {
                        let d = (x - middle.x) / reach, bell = (1 - d * d) * (1 - d * d)
                        return middle.y + half * 0.5 * bell * sin(d * 7.5 + phase)
                    }
                    c.curve(middle.x - reach, middle.x + reach, .white.opacity(0.05 + 0.04 * lit), 6, y: strand)
                    c.curve(middle.x - reach, middle.x + reach, .white.opacity(0.14 + 0.16 * lit), 1.1, y: strand)
                }
            }

            let line = 0.5 + 0.3 * lit
            for sign: CGFloat in [1, -1] {
                c.curve(left, right, .white.opacity(line * 0.1), 5) { middle.y - sign * half * opening($0) }
                c.curve(left, right, .white.opacity(line), 1.6) { middle.y - sign * half * opening($0) }
            }
        }
    }

    /// A made-up song: it swells, ripples and has some grain, always the same.
    private static func loudness(_ i: Int, _ seed: CGFloat) -> CGFloat {
        let n = CGFloat(i), swell = 0.5 + 0.5 * sin(n * 0.31 + seed), ripple = 0.5 + 0.5 * sin(n * 0.83 + seed * 1.7)
        var mixed = Int32(truncatingIfNeeded: i + Int(seed * 100)) &* 374_761_393 &+ 668_265_263
        mixed = (mixed ^ Int32(bitPattern: UInt32(bitPattern: mixed) >> 13)) &* 1_274_126_177
        let grain = CGFloat((mixed ^ Int32(bitPattern: UInt32(bitPattern: mixed) >> 16)) & 0xFFFF) / 65535
        return 0.38 + 0.36 * swell + 0.16 * ripple + 0.1 * grain
    }
}

/// How the sound goes down after Pause, with the chosen effect in red. Source: ui/screens/settings/TransportFadeSection.kt.
private struct FadeArt: View {
    let on: Bool
    let seconds: Double
    let effect: FadeEffect

    var body: some View {
        LabPicture(height: 150, moves: on) { c, size, t, beat in
            let soft = beat.ease("on", on ? 1 : 0), red = beat.ease("red", on && effect != .none ? 1 : 0)
            let span = beat.ease("span", 0.12 + 0.5 * (seconds - 0.5) / 9.5)
            let left: CGFloat = 24, width = size.width - 48, top = size.height * 0.27, tall = size.height * 0.45
            let fade = width * span, start = left + (width - fade) * 0.48
            func white(_ x: CGFloat) -> CGFloat {
                let u = (x - start) / fade
                return soft * smoothstep(0, 1, u) + (1 - soft) * (u >= 0.5 ? 1 : 0)
            }
            func colored(_ x: CGFloat) -> CGFloat { top + tall * Self.shape(effect, (x - start) / fade, white(x)) }
            var nudged = c
            nudged.translateBy(x: 7 * red, y: -10 * red)
            if red > 0.01 { nudged.curve(left, left + width, Lab.red.opacity(red), 1.6, y: colored) }
            c.curve(left, left + width, .white, 1.6) { top + tall * white($0) }
            guard on else { return }
            let loop = 1.4 + min(seconds, 4) * 0.35, x = left + width * CGFloat(t.truncatingRemainder(dividingBy: loop) / loop)
            c.line(CGPoint(x: x, y: top - 14), CGPoint(x: x, y: top + tall + 14), .white.opacity(0.14))
            c.dot(CGPoint(x: x, y: top + tall * white(x)), 3, .white)
            if red > 0.01 { nudged.dot(CGPoint(x: x, y: colored(x)), 2.5, Lab.red.opacity(red)) }
        }
    }

    private static func shape(_ effect: FadeEffect, _ u: CGFloat, _ plain: CGFloat) -> CGFloat {
        func bump(_ at: CGFloat, _ width: CGFloat) -> CGFloat { let d = (u - at) / width; return exp(-d * d) }
        let t = u.clamped
        switch effect {
        case .none: return plain
        case .echo:
            guard u > 0.55 else { return plain }
            let after = u - 0.55
            return plain - 0.22 * exp(-3.2 * after) * abs(sin(after * 9 * .pi))
        case .rewind: return plain - 0.2 * bump(0.42, 0.16)
        case .tape: return t * t * t
        case .far: return 0.35 * smoothstep(0, 1, u * 2.2) + 0.65 * smoothstep(0, 1, (u - 0.2) / 1.1)
        case .wash: return plain * 0.8 + 0.2 * smoothstep(0, 1, (u - 0.3) / 1.2)
        case .sweep: return plain - 0.16 * bump(0.36, 0.1)
        }
    }
}
