import SwiftUI

/// Shrinks under the finger and springs back, like Mochy's pressBounce.
struct PressBounce: ButtonStyle {
    var scale: CGFloat = 0.92
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? Motion.spring(1, 1600) : Motion.letGo,
                       value: configuration.isPressed)
    }
}

/// Lights a rounded highlight behind a pressed row.
struct RowPress: ButtonStyle {
    var corner: CGFloat = 18
    var spill: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: corner)
                    .fill(.white.opacity(configuration.isPressed ? 0.08 : 0))
                    .padding(-spill)
            }
            .animation(Motion.fade, value: configuration.isPressed)
    }
}

/// The dark glass behind the tab bar and the mini player.
struct Glass<S: InsettableShape>: View {
    let shape: S
    var body: some View {
        let blur = Prefs.shared.on(.blur), strength = Prefs.shared.number(.blurStrength)
        shape
            .fill(blur ? AnyShapeStyle(Material.ultraThinMaterial) : AnyShapeStyle(Theme.glass))
            // Stronger blur lets less of the page through.
            .overlay(shape.fill(Theme.glass.opacity(blur ? 0.60 + strength / 140 : 1)))
            .overlay(shape.strokeBorder(.white.opacity(0.05), lineWidth: 0.67))
            .shadow(color: .black.opacity(0.12), radius: 6.3)
    }
}

extension View {
    /// A blur that the Element blur switch turns off.
    @MainActor func softBlur(_ radius: CGFloat) -> some View { blur(radius: Prefs.shared.on(.elementBlur) ? radius : 0) }
}

/// The light 33pt pill: Play on the hero and on playlist pages.
struct LightPill: View {
    let title: String
    var icon: String?
    var glyph: String?
    var arrow = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: arrow ? 5 : 9) {
                if let glyph {
                    Image(glyph).resizable().scaledToFit().frame(width: 14, height: 14)
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 14, weight: .bold))
                }
                Text(title).type(16, .bold, em: -0.06).lineLimit(1).fixedSize()
                if arrow { Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)) }
            }
            .foregroundStyle(Theme.pillContent)
            .padding(.leading, 18).padding(.trailing, 17)
            .frame(height: 33)
            .background(Theme.pill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressBounce())
    }
}

/// Play or Pause for a list, depending on whether it is the one playing.
struct PlayPill: View {
    let playing: Bool
    let action: () -> Void
    var body: some View {
        LightPill(title: playing ? "Pause" : "Play",
                  icon: playing ? "pause.fill" : nil,
                  glyph: playing ? nil : "playGlyph",
                  action: action)
            .animation(Motion.spring(0.75, 520), value: playing)
    }
}

struct CircleAction: View {
    let icon: String
    let label: String
    var spins = false
    let action: () -> Void
    @State private var turns = 0.0

    var body: some View {
        Button {
            if spins { withAnimation(.easeInOut(duration: 0.52)) { turns += 1 } }
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.pillContent)
                .rotationEffect(.degrees(turns * 360))
                .frame(width: 33, height: 33)
                .background(Theme.pill, in: Circle())
        }
        .buttonStyle(PressBounce())
        .accessibilityLabel(label)
    }
}

/// A section title with its chevron. Without an action it is plain text.
struct SectionTitle: View {
    let title: String
    /// A line over the title, as in "Try something new".
    var small: String?
    var action: (() -> Void)?

    var body: some View {
        Button { action?() } label: {
            HStack(spacing: small == nil ? 6 : 14) {
                VStack(alignment: .leading, spacing: 1) {
                    if let small { Text(small).type(13, .medium, em: -0.04).foregroundStyle(.white.opacity(0.5)) }
                    Text(title).type(16, .bold, em: -0.06).foregroundStyle(.white.opacity(0.69))
                }
                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        }
        .buttonStyle(RowPress(corner: 14, spill: 6))
        .disabled(action == nil)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, Theme.homeInset)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    var message: String?
    var button: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 44, weight: .medium)).foregroundStyle(Theme.secondary)
            Text(title).type(16, .bold)
            if let message {
                Text(message).type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            if let button, let action {
                LightPill(title: button, action: action).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.homeInset)
        .padding(.vertical, 56)
    }
}

/// Moving bars over the cover of the song that is playing.
struct PlayingBars: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().frame(width: 3, height: playing ? height(i, t) : 4)
                }
            }
            .frame(height: 16, alignment: .bottom)
            .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.4))
        .accessibilityHidden(true)
    }

    private func height(_ bar: Int, _ t: TimeInterval) -> CGFloat {
        let n = Double(bar)
        return CGFloat(6 + 9 * abs(sin(t * (2.6 + n * 0.7) + n)))
    }
}

/// Content fading in and sliding up 20, one row after the other.
struct Reveal: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 20)
            .onAppear {
                guard !shown else { return }
                withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.52).delay(0.06 * Double(min(order, 6)))) {
                    shown = true
                }
            }
    }
}

extension View {
    func reveal(_ order: Int) -> some View { modifier(Reveal(order: order)) }
}

/// Fades a page out under the clock, so scrolled text doesn't run into it.
struct TopFade: View {
    var color = Color.black
    @Environment(\.screen) private var screen

    var body: some View {
        LinearGradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.85), location: 0.6), .init(color: color.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .background {
                if Prefs.shared.on(.blur), Prefs.shared.on(.progressiveBlur) {
                    Rectangle().fill(.ultraThinMaterial).mask(LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                }
            }
            .frame(height: screen.top + 44)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
