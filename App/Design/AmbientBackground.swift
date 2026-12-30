import SwiftUI

struct AmbientBackground: View {
    let colors: CoverColors
    let running: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !running || reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100) / 100 * 2 * .pi
                // Drawn at a quarter of the size and scaled up: it is all soft gradients.
                Rectangle()
                    .frame(width: geo.size.width / 4, height: geo.size.height / 4)
                    .colorEffect(ShaderLibrary.ambient(.boundingRect, .float(t), .colorArray(colors.grid)))
                    .drawingGroup()
                    .scaleEffect(4)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        // A shader's colours can't be animated, so a new cover's background fades in over the old one.
        .id(colors)
        .transition(.opacity)
        .accessibilityHidden(true)
    }
}
