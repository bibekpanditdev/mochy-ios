import Foundation

/// Radix-2 Cooley-Tukey complex FFT, matching Mochy's crossmix spectral pipeline.
final class CrossmixFFT {
    private let n: Int
    private let levels: Int
    private let bitRev: [Int]
    private let cosTable: [Float]
    private let sinTable: [Float]

    init(size: Int) {
        precondition(size > 0 && (size & (size - 1)) == 0, "FFT size must be a power of 2")
        self.n = size
        var lvl = 0
        var tmp = size
        while tmp > 1 { tmp >>= 1; lvl += 1 }
        self.levels = lvl

        var rev = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i
            var r = 0
            for _ in 0..<lvl {
                r = (r << 1) | (x & 1)
                x >>= 1
            }
            rev[i] = r
        }
        self.bitRev = rev

        let half = size / 2
        var c = [Float](repeating: 0, count: half)
        var s = [Float](repeating: 0, count: half)
        for i in 0..<half {
            let angle = 2.0 * Double.pi * Double(i) / Double(size)
            c[i] = Float(cos(angle))
            s[i] = Float(sin(angle))
        }
        self.cosTable = c
        self.sinTable = s
    }

    func transform(real: inout [Float], imaginary: inout [Float]) {
        for i in 0..<n {
            let j = bitRev[i]
            if j > i {
                real.swapAt(i, j)
                imaginary.swapAt(i, j)
            }
        }
        var size = 2
        while size <= n {
            let halfSize = size >> 1
            let tableStep = n / size
            var i = 0
            while i < n {
                var k = 0
                for j in i..<(i + halfSize) {
                    let l = j + halfSize
                    let cosVal = cosTable[k]
                    let sinVal = sinTable[k]
                    let tpre = real[l] * cosVal + imaginary[l] * sinVal
                    let tpim = -real[l] * sinVal + imaginary[l] * cosVal
                    real[l] = real[j] - tpre
                    imaginary[l] = imaginary[j] - tpim
                    real[j] += tpre
                    imaginary[j] += tpim
                    k += tableStep
                }
                i += size
            }
            size <<= 1
        }
    }
}

/// Real-valued windowed spectrum using half-size complex FFT folding. Source: crossmix/Spectrum.kt.
final class CrossmixSpectrum {
    private let frameSize: Int
    private let half: Int
    private let fft: CrossmixFFT
    private let window: [Float]
    private let turnCos: [Float]
    private let turnSin: [Float]
    private var real: [Float]
    private var imaginary: [Float]

    init(frameSize: Int) {
        self.frameSize = frameSize
        self.half = frameSize / 2
        self.fft = CrossmixFFT(size: half)
        self.window = (0..<frameSize).map { Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double($0) / Double(frameSize - 1))) }
        self.turnCos = (0...half).map { Float(cos(2.0 * Double.pi * Double($0) / Double(frameSize))) }
        self.turnSin = (0...half).map { Float(sin(2.0 * Double.pi * Double($0) / Double(frameSize))) }
        self.real = [Float](repeating: 0, count: half)
        self.imaginary = [Float](repeating: 0, count: half)
    }

    func read(ring: [Float], start: Int, into magnitudes: inout [Float]) {
        let mask = frameSize - 1
        for i in 0..<half {
            real[i] = ring[(start + 2 * i) & mask] * window[2 * i]
            imaginary[i] = ring[(start + 2 * i + 1) & mask] * window[2 * i + 1]
        }
        fft.transform(real: &real, imaginary: &imaginary)
        let halfMask = half - 1
        for k in 0...half {
            let a = k & halfMask
            let b = (half - k) & halfMask
            let evenReal = 0.5 * (real[a] + real[b])
            let evenImag = 0.5 * (imaginary[a] - imaginary[b])
            let oddReal = 0.5 * (imaginary[a] + imaginary[b])
            let oddImag = 0.5 * (real[b] - real[a])
            let x = evenReal + oddReal * turnCos[k] + oddImag * turnSin[k]
            let y = evenImag + oddImag * turnCos[k] - oddReal * turnSin[k]
            magnitudes[k] = sqrt(x * x + y * y)
        }
    }
}

/// Compact dilated temporal convolutional network that detects beats and bar downbeats across 48 mel bands.
/// Source: crossmix/BeatNet.kt.
final class BeatNet: @unchecked Sendable {
    static let bands = 48
    static let magic: UInt32 = 0x4D42_4E31 // "MBN1"
    private static let stretch = 1_024

    struct Heard: Sendable {
        let beat: [Float]
        let bar: [Float]
    }

    enum LoadError: Error, LocalizedError {
        case truncated
        case badMagic(UInt32)
        case missingAsset

        var errorDescription: String? {
            switch self {
            case .truncated: "BeatNet weights file is truncated."
            case .badMagic(let v): String(format: "Unexpected BeatNet magic 0x%08X.", v)
            case .missingAsset: "Bundled beats.weights resource was not found."
            }
        }
    }

    private struct Layer {
        let dilation: Int
        let listen: Conv1
        let back: Conv1
    }

    private struct Conv1 {
        let inputs: Int
        let outputs: Int
        let taps: Int
        let weights: [Float]
        let bias: [Float]
    }

    private struct Conv2 {
        let inputs: Int
        let outputs: Int
        let bandTaps: Int
        let weights: [Float]
        let bias: [Float]
    }

    private let frontOne: Conv2
    private let frontTwo: Conv2
    private let mix: Conv1
    private let layers: [Layer]
    private let head: Conv1
    private let bandScale: [Float]
    private let bandShift: [Float]

    private init(frontOne: Conv2, frontTwo: Conv2, mix: Conv1, layers: [Layer], head: Conv1, bandScale: [Float], bandShift: [Float]) {
        self.frontOne = frontOne
        self.frontTwo = frontTwo
        self.mix = mix
        self.layers = layers
        self.head = head
        self.bandScale = bandScale
        self.bandShift = bandShift
    }

    static let shared: BeatNet? = loadBundled()

    static func loadBundled() -> BeatNet? {
        let url = Bundle.main.url(forResource: "beats", withExtension: "weights")
            ?? Bundle.main.url(forResource: "beats", withExtension: "weights", subdirectory: "Resources")
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? read(data)
    }

    static func read(_ data: Data) throws -> BeatNet {
        var reader = BigEndianReader(data: data)
        let header = try reader.readUInt32()
        guard header == magic else { throw LoadError.badMagic(header) }
        var scale = [Float](repeating: 0, count: bands)
        var shift = [Float](repeating: 0, count: bands)
        for i in 0..<bands { scale[i] = try reader.readFloat() }
        for i in 0..<bands { shift[i] = try reader.readFloat() }
        let one = try reader.readConv2()
        let two = try reader.readConv2()
        let mix = try reader.readConv1()
        let layerCount = try reader.readUInt8()
        var layers: [Layer] = []
        layers.reserveCapacity(layerCount)
        for _ in 0..<layerCount {
            let dilation = try reader.readUInt16()
            let listen = try reader.readConv1()
            let back = try reader.readConv1()
            layers.append(Layer(dilation: dilation, listen: listen, back: back))
        }
        let head = try reader.readConv1()
        return BeatNet(frontOne: one, frontTwo: two, mix: mix, layers: layers, head: head, bandScale: scale, bandShift: shift)
    }

    func listen(bands: [Float], frames: Int) -> Heard {
        guard frames > 0, bands.count >= frames * Self.bands else { return Heard(beat: [], bar: []) }
        var state = front(bands: bands, frames: frames)
        var heard = Array(repeating: [Float](repeating: 0, count: frames), count: state.count)
        var back = Array(repeating: [Float](repeating: 0, count: frames), count: state.count)
        for layer in layers {
            convolve(layer.listen, input: state, output: &heard, dilation: layer.dilation, frames: frames)
            rectify(&heard)
            convolve(layer.back, input: heard, output: &back, dilation: 1, frames: frames)
            for c in state.indices {
                for t in 0..<frames { state[c][t] += back[c][t] }
            }
        }
        rectify(&state)
        var out = Array(repeating: [Float](repeating: 0, count: frames), count: 2)
        convolve(head, input: state, output: &out, dilation: 1, frames: frames)
        for row in 0..<2 {
            for t in 0..<frames {
                out[row][t] = 1.0 / (1.0 + exp(-out[row][t]))
            }
        }
        return Heard(beat: out[0], bar: out[1])
    }

    private func front(bands: [Float], frames: Int) -> [[Float]] {
        var out = Array(repeating: [Float](repeating: 0, count: frames), count: mix.outputs)
        var from = 0
        while from < frames {
            let until = min(from + Self.stretch, frames)
            let first = max(from - 2, 0)
            let partFrames = min(until + 2, frames) - first
            let part = frontPart(bands: bands, first: first, frames: partFrames)
            let offset = from - first
            let count = until - from
            for c in out.indices {
                for t in 0..<count {
                    out[c][from + t] = part[c][offset + t]
                }
            }
            from += Self.stretch
        }
        return out
    }

    private func frontPart(bands: [Float], first: Int, frames: Int) -> [[Float]] {
        var planes = Array(repeating: [Float](repeating: 0, count: frames), count: Self.bands)
        for b in 0..<Self.bands {
            let s = bandScale[b]
            let sh = bandShift[b]
            for t in 0..<frames {
                planes[b][t] = bands[(first + t) * Self.bands + b] * s + sh
            }
        }
        let p1 = patch(frontOne, input: [planes], frames: frames)
        let p2 = patch(frontTwo, input: p1, frames: frames)
        let bandsPerChannel = p2[0].count
        var flat: [[Float]] = []
        flat.reserveCapacity(p2.count * bandsPerChannel)
        for ch in p2 {
            for row in ch { flat.append(row) }
        }
        var out = Array(repeating: [Float](repeating: 0, count: frames), count: mix.outputs)
        convolve(mix, input: flat, output: &out, dilation: 1, frames: frames)
        rectify(&out)
        return out
    }

    private func patch(_ conv: Conv2, input: [[[Float]]], frames: Int) -> [[[Float]]] {
        let bandsIn = input[0].count
        let bandsOut = bandsIn / 2
        let half = conv.bandTaps / 2
        var result = Array(repeating: Array(repeating: [Float](repeating: 0, count: frames), count: bandsOut), count: conv.outputs)
        for o in 0..<conv.outputs {
            let bias = conv.bias[o]
            for band in 0..<bandsOut {
                var row = [Float](repeating: bias, count: frames)
                for i in 0..<conv.inputs {
                    for tap in 0..<conv.bandTaps {
                        let from = band * 2 + tap - half
                        guard from >= 0 && from < bandsIn else { continue }
                        let source = input[i][from]
                        let at = ((o * conv.inputs + i) * 3) * conv.bandTaps + tap
                        addThree(
                            row: &row,
                            source: source,
                            a: conv.weights[at],
                            b: conv.weights[at + conv.bandTaps],
                            c: conv.weights[at + 2 * conv.bandTaps],
                            step: 1,
                            frames: frames
                        )
                    }
                }
                for t in 0..<frames where row[t] < 0 { row[t] = 0 }
                result[o][band] = row
            }
        }
        return result
    }

    private func convolve(_ conv: Conv1, input: [[Float]], output: inout [[Float]], dilation: Int, frames: Int) {
        for o in 0..<conv.outputs {
            let bias = conv.bias[o]
            for t in 0..<frames { output[o][t] = bias }
            for i in 0..<conv.inputs {
                let at = (o * conv.inputs + i) * conv.taps
                let source = input[i]
                if conv.taps == 1 {
                    let w = conv.weights[at]
                    for t in 0..<frames { output[o][t] += w * source[t] }
                } else {
                    addFive(row: &output[o], source: source, weights: conv.weights, at: at, step: dilation, frames: frames)
                }
            }
        }
    }

    private func addFive(row: inout [Float], source: [Float], weights: [Float], at: Int, step: Int, frames: Int) {
        let a = weights[at]
        let b = weights[at + 1]
        let c = weights[at + 2]
        let d = weights[at + 3]
        let e = weights[at + 4]
        let far = 2 * step
        let from = min(far, frames)
        let until = max(from, frames - far)
        if from < until {
            for t in from..<until {
                row[t] += a * source[t - far] + b * source[t - step] + c * source[t] + d * source[t + step] + e * source[t + far]
            }
        }
        for t in 0..<from { row[t] += edge(source: source, weights: weights, at: at, taps: 5, t: t, step: step, frames: frames) }
        if until < frames {
            for t in until..<frames { row[t] += edge(source: source, weights: weights, at: at, taps: 5, t: t, step: step, frames: frames) }
        }
    }

    private func addThree(row: inout [Float], source: [Float], a: Float, b: Float, c: Float, step: Int, frames: Int) {
        if frames > 2 * step {
            for t in step..<(frames - step) {
                row[t] += a * source[t - step] + b * source[t] + c * source[t + step]
            }
        }
        row[0] += b * source[0] + (frames > 1 ? c * source[1] : 0)
        if frames > 1 {
            row[frames - 1] += a * source[frames - 2] + b * source[frames - 1]
        }
    }

    private func edge(source: [Float], weights: [Float], at: Int, taps: Int, t: Int, step: Int, frames: Int) -> Float {
        var sum: Float = 0
        let half = taps / 2
        for tap in 0..<taps {
            let from = t + (tap - half) * step
            if from >= 0 && from < frames { sum += weights[at + tap] * source[from] }
        }
        return sum
    }

    private func rectify(_ rows: inout [[Float]]) {
        for r in rows.indices {
            for t in rows[r].indices where rows[r][t] < 0 { rows[r][t] = 0 }
        }
    }

    private struct BigEndianReader {
        let data: Data
        var offset = 0

        mutating func readUInt8() throws -> Int {
            guard offset + 1 <= data.count else { throw LoadError.truncated }
            let v = Int(data[offset])
            offset += 1
            return v
        }

        mutating func readInt8() throws -> Int8 {
            guard offset + 1 <= data.count else { throw LoadError.truncated }
            let v = Int8(bitPattern: data[offset])
            offset += 1
            return v
        }

        mutating func readUInt16() throws -> Int {
            guard offset + 2 <= data.count else { throw LoadError.truncated }
            let v = (Int(data[offset]) << 8) | Int(data[offset + 1])
            offset += 2
            return v
        }

        mutating func readUInt32() throws -> UInt32 {
            guard offset + 4 <= data.count else { throw LoadError.truncated }
            let v = (UInt32(data[offset]) << 24)
                | (UInt32(data[offset + 1]) << 16)
                | (UInt32(data[offset + 2]) << 8)
                | UInt32(data[offset + 3])
            offset += 4
            return v
        }

        mutating func readFloat() throws -> Float {
            Float(bitPattern: try readUInt32())
        }

        mutating func readWeights(outputs: Int, each: Int) throws -> [Float] {
            var all = [Float](repeating: 0, count: outputs * each)
            for o in 0..<outputs {
                let scale = try readFloat()
                let base = o * each
                for k in 0..<each {
                    all[base + k] = Float(try readInt8()) * scale
                }
            }
            return all
        }

        mutating func readConv1() throws -> Conv1 {
            let inputs = try readUInt16()
            let outputs = try readUInt16()
            let taps = try readUInt8()
            let w = try readWeights(outputs: outputs, each: inputs * taps)
            var b = [Float](repeating: 0, count: outputs)
            for i in 0..<outputs { b[i] = try readFloat() }
            return Conv1(inputs: inputs, outputs: outputs, taps: taps, weights: w, bias: b)
        }

        mutating func readConv2() throws -> Conv2 {
            let inputs = try readUInt16()
            let outputs = try readUInt16()
            let taps = try readUInt8()
            let w = try readWeights(outputs: outputs, each: inputs * 3 * taps)
            var b = [Float](repeating: 0, count: outputs)
            for i in 0..<outputs { b[i] = try readFloat() }
            return Conv2(inputs: inputs, outputs: outputs, bandTaps: taps, weights: w, bias: b)
        }
    }
}

/// 48 triangular mel filterbank bands from 30 Hz to 10.5 kHz. Source: crossmix/BeatNet.kt.
final class BeatBands {
    private var from: [Int]
    private var weights: [[Float]]
    private let level: Float

    init(frameSize: Int, sampleRate: Int) {
        self.level = 1.0 / sqrt(Float(frameSize))
        let count = BeatNet.bands
        let lowMel = Self.mel(30.0)
        let highMel = Self.mel(10_500.0)
        let edges = (0..<(count + 2)).map { i in
            Self.hz(lowMel + (highMel - lowMel) * Double(i) / Double(count + 1))
        }
        let bins = frameSize / 2 + 1
        var fromArr = [Int](repeating: 0, count: count)
        var wArr: [[Float]] = []
        wArr.reserveCapacity(count)
        for b in 0..<count {
            var shape = [Double](repeating: 0, count: bins)
            for bin in 0..<bins {
                let f = Double(bin) * Double(sampleRate) / Double(frameSize)
                let up = (f - edges[b]) / (edges[b + 1] - edges[b])
                let down = (edges[b + 2] - f) / (edges[b + 2] - edges[b + 1])
                shape[bin] = max(0.0, min(up, down))
            }
            let first = shape.firstIndex(where: { $0 > 0.0 }) ?? 0
            let last = shape.lastIndex(where: { $0 > 0.0 }) ?? first
            fromArr[b] = first
            wArr.append((first...last).map { Float(shape[$0]) })
        }
        self.from = fromArr
        self.weights = wArr
    }

    func write(magnitudes: [Float], into dest: inout [Float]) {
        for b in weights.indices {
            let shape = weights[b]
            let start = from[b]
            var sum: Float = 0
            for k in shape.indices { sum += shape[k] * magnitudes[start + k] }
            dest.append(log(1.0 + 1_000.0 * level * sum))
        }
    }

    private static func mel(_ hz: Double) -> Double {
        hz >= 1_000.0 ? 15.0 + log(hz / 1_000.0) / (log(6.4) / 27.0) : hz * 3.0 / 200.0
    }

    private static func hz(_ mel: Double) -> Double {
        mel >= 15.0 ? 1_000.0 * exp(log(6.4) / 27.0 * (mel - 15.0)) : mel * 200.0 / 3.0
    }
}

/// Long-window musical key detector with microtonal tuning correction. Source: crossmix/KeyFinder.kt.
final class KeyFinder {
    private static let frameSize = 8_192
    private static let stepsPerNote = 10
    private static let steps = 12 * stepsPerNote
    private static let lowHz: Float = 65
    private static let highHz: Float = 2_000
    private static let quietPeak: Float = 1e-3
    private static let majorShape: [Double] = [1.987, -1.139, 0.392, -1.063, 1.028, -0.203, -0.924, 1.709, -1.011, 0.153, -1.162, 0.208]
    private static let minorShape: [Double] = [2.101, -0.737, -0.055, 0.133, -0.399, -0.357, -0.572, 1.664, -0.565, -0.989, 0.149, -0.348]
    private static let minorLean: Double = 0.558

    private let sampleRate: Int
    private var ring = [Float](repeating: 0, count: frameSize)
    private var writeIndex = 0
    private var untilFrame = frameSize
    private var magnitude = [Float](repeating: 0, count: frameSize / 2 + 1)
    private let spectrum = CrossmixSpectrum(frameSize: frameSize)
    private let lowBin: Int
    private let highBin: Int
    private var pitches = [Double](repeating: 0, count: steps)
    private var frame = [Float](repeating: 0, count: steps)

    init(sampleRate: Int) {
        self.sampleRate = sampleRate
        self.lowBin = max(1, Int(Self.lowHz / Float(sampleRate) * Float(Self.frameSize)))
        self.highBin = min(Self.frameSize / 2 - 1, Int(Self.highHz / Float(sampleRate) * Float(Self.frameSize)))
    }

    func feed(_ sample: Float) {
        ring[writeIndex] = sample
        writeIndex = (writeIndex + 1) & (Self.frameSize - 1)
        untilFrame -= 1
        if untilFrame == 0 {
            untilFrame = Self.frameSize / 2
            readFrame()
        }
    }

    private func readFrame() {
        spectrum.read(ring: ring, start: writeIndex, into: &magnitude)
        for i in frame.indices { frame[i] = 0 }
        var total: Float = 0
        guard lowBin <= highBin else { return }
        for bin in lowBin...highBin {
            let here = magnitude[bin]
            if here <= magnitude[bin - 1] || here < magnitude[bin + 1] || here < Self.quietPeak { continue }
            let a = log(magnitude[bin - 1] + 1e-9)
            let b = log(here + 1e-9)
            let c = log(magnitude[bin + 1] + 1e-9)
            let shift = min(max(0.5 * (a - c) / (a - 2 * b + c - 1e-12), -0.5), 0.5)
            let hz = (Double(bin) + Double(shift)) * Double(sampleRate) / Double(Self.frameSize)
            guard hz > 0 else { continue }
            let note = 12.0 * log(hz / 440.0) / log(2.0) + 69.0
            let weight = sqrt(here)
            let stepIdx = floorMod(Int(floor(note * Double(Self.stepsPerNote) + 0.5)), Self.steps)
            frame[stepIdx] += weight
            total += weight
        }
        if total > 0 {
            for i in frame.indices { pitches[i] += Double(frame[i] / total) }
        }
    }

    func find() -> (key: String?, confidence: Float) {
        guard let notes = normalizedNotes() else { return (nil, 0) }
        var scores = [Double](repeating: 0, count: 24)
        for root in 0..<12 {
            for i in 0..<12 {
                let level = notes[(i + root) % 12]
                scores[root] += level * Self.majorShape[i]
                scores[root + 12] += level * Self.minorShape[i]
            }
            scores[root + 12] += Self.minorLean
        }
        let best = scores.indices.max(by: { scores[$0] < scores[$1] }) ?? 0
        let denom = scores.reduce(0.0) { $0 + exp($1 - scores[best]) }
        let share = denom > 0 ? 1.0 / denom : 0
        let name = Harmony.name(pitchClass: best % 12, minor: best >= 12)
        return (name, min(max(Float(share * 2.5), 0), 1))
    }

    private func normalizedNotes() -> [Double]? {
        guard pitches.reduce(0, +) > 0 else { return nil }
        var x = 0.0
        var y = 0.0
        for i in pitches.indices {
            let angle = 2.0 * Double.pi * Double(i) / Double(Self.stepsPerNote)
            x += pitches[i] * cos(angle)
            y += pitches[i] * sin(angle)
        }
        let tuning = atan2(y, x) / (2.0 * Double.pi)
        var notes = [Double](repeating: 0, count: 12)
        for i in pitches.indices {
            let at = Double(i) / Double(Self.stepsPerNote) - tuning
            let nearest = rint(at)
            let delta = (at - nearest) / 0.18
            notes[floorMod(Int(nearest), 12)] += pitches[i] * exp(-0.5 * delta * delta)
        }
        let sum = max(notes.reduce(0, +), 1e-9)
        let scale = 12.0 / sum
        return notes.map { $0 * scale }
    }
}

/// Key names, pitch classes, and Camelot wheel harmonic distance. Source: crossmix/KeyFinder.kt.
enum Harmony {
    private static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func name(pitchClass: Int, minor: BooleanLiteralType) -> String {
        names[floorMod(pitchClass, 12)] + (minor ? " minor" : " major")
    }

    static func pitchClass(_ key: String?) -> Int? {
        guard let key, let root = key.split(separator: " ").first.map(String.init) else { return nil }
        return names.firstIndex(of: root)
    }

    static func camelotDistance(_ a: String?, _ b: String?) -> Int? {
        guard let ca = camelot(a), let cb = camelot(b) else { return nil }
        let diff = abs(ca.number - cb.number)
        let ring = min(diff, 12 - diff)
        if ca.minor == cb.minor { return ring }
        return ring == 0 ? 1 : ring + 1
    }

    private static func camelot(_ key: String?) -> (number: Int, minor: Bool)? {
        guard let key, let pc = pitchClass(key) else { return nil }
        let minor = key.hasSuffix("minor")
        let majorRoot = minor ? (pc + 3) % 12 : pc
        let number = (majorRoot * 7) % 12
        return (number, minor)
    }
}

@inline(__always)
func floorMod(_ a: Int, _ b: Int) -> Int {
    let r = a % b
    return r < 0 ? r + b : r
}
