import AVFoundation
import SwiftUI
import UIKit

/// Displays a seamlessly looping, muted animated cover over `CoverImage` when enabled and available.
/// Ported from `IosAnimatedCoverPlayer.kt` (`AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer`).
struct MovingCoverView: View {
    let track: Track
    let playing: Bool
    let active: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var videoURL: URL?
    @State private var ready = false
    @State private var failed = false
    private let prefs = Prefs.shared

    var body: some View {
        let enabled = prefs.on(.animatedCanvas) && !reduceMotion
        ZStack {
            CoverImage(track.cover, large: true)
            if enabled, let videoURL, !failed {
                LoopingCoverLayer(url: videoURL, playing: playing && active, ready: $ready, failed: $failed)
                    .opacity(ready ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: ready)
                    .allowsHitTesting(false)
            }
        }
        .task(id: "\(track.id)|\(enabled)|\(prefs.on(.canvasSharpest))") {
            ready = false
            failed = false
            videoURL = nil
            guard enabled else { return }
            let resolved = await MovingCovers.shared.resolve(for: track)
            guard !Task.isCancelled else { return }
            videoURL = resolved
        }
    }
}

private struct LoopingCoverLayer: UIViewRepresentable {
    let url: URL
    let playing: Bool
    @Binding var ready: Bool
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(ready: $ready, failed: $failed) }

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        context.coordinator.attach(to: view.playerLayer, url: url, playing: playing)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        context.coordinator.update(url: url, playing: playing, layer: uiView.playerLayer)
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: Coordinator) {
        coordinator.teardown(layer: uiView.playerLayer)
    }

    final class PlayerLayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator: NSObject {
        private var player: AVPlayer?
        private var currentURL: URL?
        private var isPlaying = false
        private var readyObs: NSKeyValueObservation?
        private var itemObs: NSKeyValueObservation?
        private var endObs: NSObjectProtocol?
        private var readyBinding: Binding<Bool>
        private var failedBinding: Binding<Bool>

        init(ready: Binding<Bool>, failed: Binding<Bool>) {
            self.readyBinding = ready
            self.failedBinding = failed
        }

        func attach(to layer: AVPlayerLayer, url: URL, playing: Bool) {
            teardown(layer: layer)
            currentURL = url
            isPlaying = playing
            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = 2
            let p = AVPlayer(playerItem: item)
            p.isMuted = true
            p.actionAtItemEnd = .none
            p.preventsDisplaySleepDuringVideoPlayback = false
            layer.videoGravity = .resizeAspectFill
            layer.player = p
            player = p

            readyObs = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] l, _ in
                guard l.isReadyForDisplay else { return }
                DispatchQueue.main.async { self?.readyBinding.wrappedValue = true }
            }
            itemObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
                if it.status == .failed {
                    DispatchQueue.main.async { self?.failedBinding.wrappedValue = true }
                }
            }
            // Standard AVPlayer + seek-to-zero loop works reliably for both Apple Music HLS (.m3u8) and cached .mp4 files.
            endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                guard let self, let p = self.player else { return }
                p.seek(to: .zero) { [weak self] _ in
                    DispatchQueue.main.async {
                        if self?.isPlaying == true { self?.player?.play() }
                    }
                }
            }
            if playing { p.play() }
        }

        func update(url: URL, playing: Bool, layer: AVPlayerLayer) {
            if url != currentURL {
                attach(to: layer, url: url, playing: playing)
                return
            }
            isPlaying = playing
            if playing { player?.play() } else { player?.pause() }
        }

        func teardown(layer: AVPlayerLayer) {
            readyObs?.invalidate(); readyObs = nil
            itemObs?.invalidate(); itemObs = nil
            if let endObs { NotificationCenter.default.removeObserver(endObs); self.endObs = nil }
            player?.pause()
            layer.player = nil
            player?.replaceCurrentItem(with: nil)
            player = nil
            currentURL = nil
        }
    }
}
