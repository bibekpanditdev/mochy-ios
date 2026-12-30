import Accelerate
import AVFoundation

/// How loud each pitch of an imported song is at a moment, for the bars around Poster's cover.
/// AVAudioPlayer does not hand out its sound, so this reads the same file next to it. Numbers: Mochy's AudioSpectrum.kt.
actor Spectrum {
    static let bands = 40
    static let size = 2048

    private var url: URL?
    private var file: AVAudioFile?
    private let transform = try? vDSP.DiscreteFourierTransform(previous: nil, count: Spectrum.size, direction: .forward,
                                                               transformType: .complexComplex, ofType: Float.self)
    private let window: [Float] = (0..<Spectrum.size).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(Spectrum.size - 1)) }
    private let silence = [Float](repeating: 0, count: Spectrum.size)

    /// One value per band from low to high, 0 silent to 1 loud. Nil where the file has nothing to read.
    func levels(of url: URL, at time: TimeInterval) -> [Float]? {
        if url != self.url {
            self.url = url
            file = try? AVAudioFile(forReading: url)
        }
        guard let file else { return nil }
        let n = Self.size, format = file.processingFormat
        let start = AVAudioFramePosition(time * format.sampleRate) - AVAudioFramePosition(n / 2)
        guard start >= 0, start + AVAudioFramePosition(n) <= file.length,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        file.framePosition = start
        do { try file.read(into: buffer, frameCount: AVAudioFrameCount(n)) } catch { return nil }
        guard let channels = buffer.floatChannelData, Int(buffer.frameLength) == n else { return nil }

        let count = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for channel in 0..<count {
            for i in 0..<n { mono[i] += channels[channel][i] / Float(count) }
        }
        return levels(of: mono, rate: Float(format.sampleRate))
    }

    /// The same for sound already in hand, `size` samples of it.
    func levels(of mono: [Float], rate: Float) -> [Float]? {
        guard let transform, mono.count == Self.size else { return nil }
        let result = transform.transform(real: vDSP.multiply(mono, window), imaginary: silence)
        let loudness = (0..<(Self.size / 2)).map { i -> Float in
            let re = result.real[i], im = result.imaginary[i]
            return (re * re + im * im).squareRoot() * 4 / Float(Self.size)
        }
        return Self.split(loudness, rate: rate)
    }

    /// Bands spaced by pitch from 45 Hz to 15 kHz, tilted so the high ones count too.
    private static func split(_ loudness: [Float], rate: Float) -> [Float] {
        let bin = rate / Float(size), low: Float = 45, high = min(15_000, rate / 2 * 0.95)
        return (0..<bands).map { band -> Float in
            let from = low * pow(high / low, Float(band) / Float(bands))
            let to = low * pow(high / low, Float(band + 1) / Float(bands))
            let peak: Float
            if (to - from) / bin < 1 {
                let x = (from + to) / 2 / bin
                let i = min(max(Int(x), 1), loudness.count - 2)
                peak = mixed(loudness[i], loudness[i + 1], x - Float(i))
            } else {
                let first = min(max(Int(from / bin), 1), loudness.count - 1)
                let last = min(max(Int(to / bin), first), loudness.count - 1)
                peak = loudness[first...last].max() ?? 0
            }
            let tilt = 3.5 * log2((from * to).squareRoot() / 1000)
            return min(max((20 * log10(max(peak, 1e-6)) + tilt + 62) / 56, 0), 1)
        }
    }

    private static func mixed(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * min(max(t, 0), 1) }
}

/// What the bars show: they jump up with the sound and sink slowly.
@MainActor
final class BarLevels {
    private var shown: [Float] = []
    private var heard: [Float]?
    private var ceiling: Float = 0.6
    private var last: Date?
    private var reading = false
    private let spectrum = Spectrum()

    /// The levels for one frame.
    func step(to date: Date, count: Int, track: Track?, time: TimeInterval, playing: Bool, stream: StreamTap) -> [CGFloat] {
        if shown.count != count { shown = Array(repeating: 0, count: count) }
        let passed = Float(min(max(last.map { date.timeIntervalSince($0) } ?? 0.016, 0.001), 0.1))
        last = date

        if playing, let track { listen(to: track, at: time, stream) } else { heard = nil }
        let targets = (0..<count).map { bar -> Float in
            guard let heard, !heard.isEmpty else { return 0 }
            let x = Float(bar) * Float(heard.count - 1) / Float(max(count - 1, 1))
            let i = min(Int(x), heard.count - 1), j = min(i + 1, heard.count - 1)
            return heard[i] + (heard[j] - heard[i]) * (x - Float(i))
        }
        // The loudest bar lately sets the scale, so quiet songs fill the bars too.
        let loudest = targets.max() ?? 0
        ceiling = loudest > ceiling ? loudest : max(0.35, ceiling - passed * 0.12)
        for i in 0..<count {
            let level = min(max((targets[i] - ceiling + 0.62) / 0.62, 0), 1)
            let shaped = level * level * (3 - 2 * level)
            shown[i] += (shaped - shown[i]) * (1 - exp(-passed / (shaped > shown[i] ? 0.045 : 0.17)))
        }
        return shown.map { CGFloat($0) }
    }

    private func listen(to track: Track, at time: TimeInterval, _ stream: StreamTap) {
        // Demo songs have no sound. They get the moving pattern Mochy draws in its previews.
        guard track.source != .demo else {
            heard = (0..<Spectrum.bands).map { i in
                let x = Double(i)
                return Float(0.55 + 0.35 * sin(x * 0.9 + time * 3) * sin(x * 0.37 + 1 + time * 1.7))
            }
            return
        }
        guard !reading else { return }
        reading = true
        Task {
            if track.source == .file {
                heard = await spectrum.levels(of: ImportedMusic.folder.appending(path: track.location), at: time)
            } else if let sound = stream.latest() {
                heard = await spectrum.levels(of: sound.mono, rate: sound.rate)
            }
            reading = false
        }
    }
}
