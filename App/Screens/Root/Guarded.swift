import LocalAuthentication
import SwiftUI

/// Passcode lock and Hide from screenshots, both on Security & privacy.
struct Guarded<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var locked = Pref.passcodeLock.on
    @State private var asking = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.isSceneCaptured) private var recorded
    private let prefs = Prefs.shared

    var body: some View {
        let hidden = prefs.on(.hideFromScreenshots) && (recorded || phase != .active)
        content
            .accessibilityHidden(locked)
            .overlay {
                if locked || hidden {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 26) {
                            Image("mochyMark").resizable().scaledToFit().frame(width: 72, height: 72).foregroundStyle(.white)
                            if locked { LightPill(title: "Unlock", icon: "lock.fill", action: unlock).disabled(asking) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .task { if locked { unlock() } }
    }

    private func unlock() {
        let context = LAContext()
        // Without a passcode on the iPhone there is nothing to ask for.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { locked = false; return }
        asking = true
        Task {
            let passed = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Opens Mochy")) ?? false
            asking = false
            if passed { withAnimation(Motion.fade) { locked = false } }
        }
    }
}
