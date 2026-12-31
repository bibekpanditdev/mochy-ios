import AVFoundation
import AVKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Observation
import SwiftUI
import UIKit

/// Floating synced lyrics over other apps using iOS Picture-in-Picture (`AVPictureInPictureController` + `AVSampleBufferDisplayLayer`).
/// iOS does not provide Android's `SYSTEM_ALERT_WINDOW`; PiP is Apple's native system floating window.
@MainActor @Observable
final class FloatingLyrics: NSObject {
    static let shared = FloatingLyrics()

    private(set) var isActive = false
    private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    private(set) var lastProblem: String?

    private final class PlaybackFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var playing = false
        func set(_ value: Bool) { lock.lock(); playing = value; lock.unlock() }
        func isPlaying() -> Bool { lock.lock(); defer { lock.unlock() }; return playing }
    }

    @ObservationIgnored private weak var boundPlayer: PlayerModel?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var displayLayer: AVSampleBufferDisplayLayer?
    @ObservationIgnored private var possibleObs: NSKeyValueObservation?
    @ObservationIgnored private var pendingStart = false
    @ObservationIgnored private var lastKey = ""
    @ObservationIgnored private var lastPush = Date.distantPast
    @ObservationIgnored private var coverCache: (trackID: String, image: UIImage?)?
    @ObservationIgnored private nonisolated let playbackFlag = PlaybackFlag()

    private static let frameSize = CGSize(width: 960, height: 320)

    private override init() {
        super.init()
    }

    func bind(player: PlayerModel) {
        boundPlayer = player
    }

    func attach(layer: AVSampleBufferDisplayLayer) {
        guard displayLayer !== layer else { return }
        displayLayer = layer
        layer.videoGravity = .resizeAspect
        var tb: CMTimebase?
        if CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &tb) == noErr, let tb {
            CMTimebaseSetTime(tb, time: CMClockGetTime(CMClockGetHostTimeClock()))
            CMTimebaseSetRate(tb, rate: 1.0)
            layer.controlTimebase = tb
        }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isSupported = false
            return
        }
        isSupported = true
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = Pref.floatingLyrics.on
        pipController = controller
        possibleObs = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] pip, _ in
            guard pip.isPictureInPicturePossible else { return }
            Task { @MainActor [weak self] in
                guard let self, self.pendingStart, let current = self.pipController, current.isPictureInPicturePossible, !current.isPictureInPictureActive else { return }
                self.pendingStart = false
                current.startPictureInPicture()
            }
        }
        renderPlaceholderOrCurrent(force: true)
    }

    func start() {
        guard isSupported else {
            lastProblem = "Picture-in-Picture is not supported on this device."
            return
        }
        guard pipController != nil else {
            lastProblem = "Picture-in-Picture layer is not ready yet."
            return
        }
        if !Pref.floatingLyrics.on { Prefs.shared.set(.floatingLyrics, true) }
        startInternal()
    }

    func stop() {
        if Pref.floatingLyrics.on { Prefs.shared.set(.floatingLyrics, false) }
        stopInternal()
    }

    func toggle() {
        if isActive || Pref.floatingLyrics.on { stop() } else { start() }
    }

    func preferenceChanged() {
        if Pref.floatingLyrics.on {
            startInternal()
        } else {
            stopInternal()
        }
    }

    private func startInternal() {
        guard isSupported else {
            lastProblem = "Picture-in-Picture is not supported on this device."
            return
        }
        guard let pip = pipController else {
            lastProblem = "Picture-in-Picture layer is not ready yet."
            return
        }
        lastProblem = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: Pref.mixWithOthers.on ? .mixWithOthers : [])
        try? AVAudioSession.sharedInstance().setActive(true)
        pip.canStartPictureInPictureAutomaticallyFromInline = true
        renderPlaceholderOrCurrent(force: true)
        if !pip.isPictureInPictureActive {
            if pip.isPictureInPicturePossible {
                pendingStart = false
                pip.startPictureInPicture()
            } else {
                pendingStart = true
            }
        }
    }

    private func stopInternal() {
        pendingStart = false
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        isActive = false
    }

    private func renderPlaceholderOrCurrent(force: Bool) {
        if let player = boundPlayer, player.current != nil {
            render(player: player, force: force)
            return
        }
        guard let layer = displayLayer,
              let sample = Self.makeSampleBuffer(
                size: Self.frameSize,
                title: "Mochy",
                artist: "Floating Lyrics",
                currentLine: "Play a song to see live synced lyrics",
                nextLine: "",
                playing: false,
                cover: nil,
                timebase: layer.controlTimebase
              ) else { return }
        if layer.sampleBufferRenderer.status == .failed { layer.sampleBufferRenderer.flush() }
        layer.sampleBufferRenderer.enqueue(sample)
    }

    func update(_ player: PlayerModel) {
        boundPlayer = player
        playbackFlag.set(player.isPlaying)
        guard Pref.floatingLyrics.on || isActive else { return }
        pipController?.invalidatePlaybackState()
        render(player: player, force: false)
    }

    private func render(player: PlayerModel, force: Bool) {
        guard let layer = displayLayer, let track = player.current else { return }
        if coverCache?.trackID != track.id {
            coverCache = (track.id, nil)
            Task { [weak self, weak player] in
                let img = await Artwork.load(track.cover, large: false)
                guard let self, let player, self.coverCache?.trackID == track.id else { return }
                self.coverCache = (track.id, img)
                self.render(player: player, force: true)
            }
        }

        let currentLine: String
        let nextLine: String
        switch player.lyrics.state {
        case .synced(let lines):
            let idx = LRC.index(at: player.now, in: lines)
            currentLine = idx.map { lines[$0].text }.flatMap { $0.isEmpty ? nil : $0 } ?? track.title
            if let idx, idx + 1 < lines.count {
                nextLine = lines[(idx + 1)...].first(where: { !$0.text.isEmpty })?.text ?? ""
            } else {
                nextLine = ""
            }
        case .plain(let text):
            let firstLines = text.split(whereSeparator: \.isNewline).map(String.init)
            currentLine = firstLines.first ?? track.title
            nextLine = firstLines.dropFirst().first ?? ""
        default:
            currentLine = track.title
            nextLine = track.artist
        }

        let key = "\(track.id)|\(player.isPlaying)|\(currentLine)|\(nextLine)|\(coverCache?.image != nil)"
        if !force, key == lastKey { return }
        if !force, lastPush.timeIntervalSinceNow > -0.18 { return }
        lastKey = key
        lastPush = Date()

        guard let sample = Self.makeSampleBuffer(
            size: Self.frameSize,
            title: track.title,
            artist: track.artist,
            currentLine: currentLine,
            nextLine: nextLine,
            playing: player.isPlaying,
            cover: coverCache?.image,
            timebase: layer.controlTimebase
        ) else { return }

        if layer.sampleBufferRenderer.status == .failed {
            layer.sampleBufferRenderer.flush()
        }
        layer.sampleBufferRenderer.enqueue(sample)
    }

    // MARK: CoreGraphics Frame Renderer -> CMSampleBuffer

    private static func makeSampleBuffer(
        size: CGSize, title: String, artist: String, currentLine: String, nextLine: String, playing: Bool, cover: UIImage?, timebase: CMTimebase?
    ) -> CMSampleBuffer? {
        let w = Int(size.width), h = Int(size.height)
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        ]
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pb = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: colorSpace, bitmapInfo: bitmapInfo
        ) else { return nil }

        // Flip to UIKit top-left coordinates for NSAttributedString drawing.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        // Background gradient
        let rect = CGRect(origin: .zero, size: size)
        UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1).setFill()
        UIRectFill(rect)

        let cardRect = rect.insetBy(dx: 16, dy: 16)
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 34)
        UIColor(white: 1, alpha: 0.07).setFill()
        cardPath.fill()
        UIColor(white: 1, alpha: 0.14).setStroke()
        cardPath.lineWidth = 2
        cardPath.stroke()

        // Album cover thumbnail
        let coverRect = CGRect(x: 42, y: 44, width: 120, height: 120)
        ctx.saveGState()
        UIBezierPath(roundedRect: coverRect, cornerRadius: 22).addClip()
        if let cover {
            cover.draw(in: coverRect)
        } else {
            UIColor(white: 1, alpha: 0.15).setFill()
            UIRectFill(coverRect)
        }
        ctx.restoreGState()

        // Song header (title & artist)
        let metaX: CGFloat = 186
        let metaW = size.width - metaX - 44
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.92),
            .paragraphStyle: para,
        ]
        let artistAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .medium),
            .foregroundColor: UIColor.white.withAlphaComponent(0.58),
            .paragraphStyle: para,
        ]
        let statusPrefix = playing ? "● " : "❚❚ "
        NSString(string: statusPrefix + title).draw(in: CGRect(x: metaX, y: 56, width: metaW, height: 36), withAttributes: titleAttrs)
        NSString(string: artist).draw(in: CGRect(x: metaX, y: 98, width: metaW, height: 30), withAttributes: artistAttrs)

        // Current sung lyric line (prominent)
        let lyricPara = NSMutableParagraphStyle()
        lyricPara.lineBreakMode = .byTruncatingTail
        let currentAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 40, weight: .heavy),
            .foregroundColor: UIColor.white,
            .paragraphStyle: lyricPara,
        ]
        NSString(string: currentLine).draw(in: CGRect(x: 42, y: 184, width: size.width - 84, height: 54), withAttributes: currentAttrs)

        // Next lyric line (dimmed preview)
        if !nextLine.isEmpty {
            let nextAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.48),
                .paragraphStyle: lyricPara,
            ]
            NSString(string: nextLine).draw(in: CGRect(x: 42, y: 244, width: size.width - 84, height: 38), withAttributes: nextAttrs)
        }

        var formatDesc: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescriptionOut: &formatDesc) == noErr,
              let format = formatDesc else { return nil }

        let pts = timebase.map { CMTimebaseGetTime($0) } ?? CMClockGetTime(CMClockGetHostTimeClock())
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sample
        ) == noErr, let out = sample else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(out, createIfNecessary: true) as? [NSMutableDictionary],
           let dict = attachments.first {
            dict[kCMSampleAttachmentKey_DisplayImmediately] = kCFBooleanTrue
        }
        return out
    }
}

extension FloatingLyrics: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = false }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.isActive = false
            self.lastProblem = error.localizedDescription
        }
    }
}

extension FloatingLyrics: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in
            if playing { self.boundPlayer?.resume() } else { self.boundPlayer?.pause() }
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: 3600, preferredTimescale: 600))
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        !playbackFlag.isPlaying()
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        Task { @MainActor in
            if let player = self.boundPlayer { self.render(player: player, force: true) }
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime) async {
        await MainActor.run {
            guard let player = self.boundPlayer else { return }
            player.seek(to: player.time + skipInterval.seconds)
        }
    }
}

/// Hidden live `AVSampleBufferDisplayLayer` host placed behind `RootView`'s background at a real 3:1 size
/// so iOS `AVPictureInPictureController` reliably becomes possible and starts cleanly.
struct FloatingLyricsHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        FloatingLyrics.shared.attach(layer: view.displayLayer)
        return view
    }

    func updateUIView(_ uiView: LayerView, context: Context) {}

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }
}
