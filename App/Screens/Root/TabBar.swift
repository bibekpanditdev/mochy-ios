import SwiftUI

struct TabBar: View {
    @Environment(Router.self) private var router
    /// The two ends of the lit pill, which move on different springs so it stretches as it travels.
    @State private var left: CGFloat = 0
    @State private var right: CGFloat = 1
    @State private var lifted = false
    @State private var hovered: AppTab?
    @State private var lastTap = Date.distantPast

    var body: some View {
        GeometryReader { geo in
            let cell = (geo.size.width - 16 - 12) / 4
            let step = cell + 4
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(lifted ? 0.17 : 0.10))
                    .frame(width: (right - left) * step - 4 + (lifted ? 6 : 0), height: lifted ? 54 : 48)
                    .offset(x: 8 + left * step - (lifted ? 3 : 0))
                HStack(spacing: 4) {
                    ForEach(AppTab.allCases) { tab in item(tab, width: cell) }
                }
                .padding(.horizontal, 8)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Capsule())
            .simultaneousGesture(drag(step))
        }
        .frame(height: Theme.barHeight)
        .background { Glass(shape: Capsule()) }
        .padding(.horizontal, 24)
        .onAppear { left = CGFloat(router.tab.rawValue); right = left + 1 }
        .onChange(of: router.tab) { _, tab in move(to: CGFloat(tab.rawValue)) }
    }

    private func item(_ tab: AppTab, width: CGFloat) -> some View {
        let lit = (hovered ?? router.tab) == tab
        return Button { tap(tab) } label: {
            ZStack {
                Image(tab.icon).resizable().scaledToFit().opacity(lit ? 0 : 0.7)
                Image(tab.litIcon).resizable().scaledToFit().opacity(lit ? 1 : 0)
            }
            .foregroundStyle(.white)
            .frame(width: tab.iconSize, height: tab.iconSize)
            .frame(width: width, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.85))
        .animation(.easeOut(duration: 0.2), value: lit)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(tab == router.tab ? .isSelected : [])
        .accessibilityIdentifier("tab-\(tab.label)")
    }

    private func tap(_ tab: AppTab) {
        // One tap on the current tab goes to the top. For Search, only a double tap opens the keyboard.
        let double = Date().timeIntervalSince(lastTap) < 0.35
        lastTap = Date()
        router.select(tab, double: double)
    }

    private func move(to place: CGFloat) {
        let quick = Motion.spring(0.93, 560), slow = Motion.spring(0.95, 270)
        let forward = place > left
        withAnimation(forward ? slow : quick) { left = place }
        withAnimation(forward ? quick : slow) { right = place + 1 }
    }

    private func drag(_ step: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if !lifted { withAnimation(Motion.spring(0.74, 420)) { lifted = true } }
                let place = min(max((value.location.x - 8) / step - 0.5, 0), 3)
                left = place
                right = place + 1
                let tab = AppTab(rawValue: Int(place.rounded()))
                if tab != hovered { hovered = tab; Haptic.tick() }
            }
            .onEnded { _ in
                withAnimation(Motion.spring(0.88, 260)) { lifted = false }
                if let hovered {
                    move(to: CGFloat(hovered.rawValue))
                    if hovered != router.tab { router.tab = hovered }
                }
                hovered = nil
            }
    }
}
