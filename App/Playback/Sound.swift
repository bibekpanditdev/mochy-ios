import Foundation

/// One point on the equalizer's curve.
struct Band: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case low = "Low shelf", peak = "Peak", high = "High shelf" }
    var id = UUID()
    var kind = Kind.peak
    var frequency: Double
    var gain = 0.0
    var q = 1.4
    var on = true

    /// Mochy's ten starting points.
    static let standard = [31.0, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000].map { Band(frequency: $0) }

    static func stored() -> [Band] {
        guard let data = UserDefaults.standard.data(forKey: Pref.eqBands.rawValue), let bands = try? JSONDecoder().decode([Band].self, from: data) else { return standard }
        return bands
    }
}

/// A second-order filter, from Robert Bristow-Johnson's Audio EQ Cookbook.
struct Biquad: Equatable {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    init(_ band: Band, rate: Double) {
        let w = 2 * .pi * min(max(band.frequency, 10), rate * 0.49) / rate
        let a = pow(10, band.gain / 40), alpha = sin(w) / (2 * max(band.q, 0.1)), c = cos(w), root = 2 * a.squareRoot() * alpha
        var n: (Double, Double, Double), d: (Double, Double, Double)
        switch band.kind {
        case .peak:
            n = (1 + alpha * a, -2 * c, 1 - alpha * a)
            d = (1 + alpha / a, -2 * c, 1 - alpha / a)
        case .low:
            n = (a * ((a + 1) - (a - 1) * c + root), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - root))
            d = ((a + 1) + (a - 1) * c + root, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - root)
        case .high:
            n = (a * ((a + 1) + (a - 1) * c + root), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - root))
            d = ((a + 1) - (a - 1) * c + root, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - root)
        }
        b0 = n.0 / d.0; b1 = n.1 / d.0; b2 = n.2 / d.0; a1 = d.1 / d.0; a2 = d.2 / d.0
    }

    /// How much louder this makes a tone, in decibels.
    func gain(at frequency: Double, rate: Double) -> Double {
        let w = 2 * .pi * frequency / rate, c1 = cos(w), c2 = cos(2 * w), s1 = sin(w), s2 = sin(2 * w)
        let top = pow(b0 + b1 * c1 + b2 * c2, 2) + pow(b1 * s1 + b2 * s2, 2)
        let bottom = pow(1 + a1 * c1 + a2 * c2, 2) + pow(a1 * s1 + a2 * s2, 2)
        return 10 * log10(max(top, 1e-12) / max(bottom, 1e-12))
    }
}

/// Everything the Audio Lab does to a song, read from the settings in one go.
struct Sound: Equatable {
    struct Room: Equatable { var name: String; var size: Float; var damp: Float; var wet: Float }
    static let rooms = [Room(name: "Room", size: 0.55, damp: 0.6, wet: 0.16), Room(name: "Studio", size: 0.4, damp: 0.7, wet: 0.12), Room(name: "Bathroom", size: 0.6, damp: 0.15, wet: 0.24),
                        Room(name: "Plate", size: 0.72, damp: 0.25, wet: 0.2), Room(name: "Hall", size: 0.84, damp: 0.45, wet: 0.24), Room(name: "Cathedral", size: 0.94, damp: 0.35, wet: 0.32),
                        Room(name: "Stadium", size: 0.9, damp: 0.2, wet: 0.28), Room(name: "Dreamy", size: 0.96, damp: 0.5, wet: 0.42)]
    struct Press: Equatable { var name: String; var boost: Float; var threshold: Float; var ratio: Float }
    static let presses = [Press(name: "Gentle", boost: 3, threshold: -18, ratio: 1.6), Press(name: "Punchy", boost: 5, threshold: -20, ratio: 2.5),
                          Press(name: "Night mode", boost: 8, threshold: -34, ratio: 5), Press(name: "Max", boost: 10, threshold: -24, ratio: 6)]

    var bands: [Band] = []
    /// Decibels.
    var output: Float = 0
    var room: Room?
    var press: Press?
    var evenOut = false
    /// Decibels on top of evening out.
    var preamp: Float = 0
    /// Seconds for one turn around the head. 0 is off.
    var turn: Float = 0
    /// How much of each side reaches the far ear. 0 is off.
    var cross: Float = 0
    /// Milliseconds the far ear waits.
    var crossDelay: Float = 0.3
    var mono = false
    var semitones: Float = 0
    var limit: Float = 1

    var isPlain: Bool { self == Sound() }

    static func stored() -> Sound {
        var sound = Sound()
        if Pref.equalizer.on {
            sound.bands = Band.stored().filter { $0.on && $0.gain != 0 }
            sound.output = Float(Pref.eqOutput.number)
        }
        if Pref.reverb.on {
            var room = rooms.first { $0.name == Pref.reverbRoom.text } ?? rooms[4]
            room.wet = Float(Pref.reverbMix.number)
            sound.room = room
        }
        if Pref.loudness.on { sound.press = presses.first { $0.name == Pref.loudnessMode.text } ?? presses[0] }
        sound.evenOut = Pref.normalize.on
        sound.preamp = Pref.normalize.on ? Float(Pref.preamp.number) : 0
        if Pref.eightD.on { sound.turn = Float(Pref.eightDSpeed.number) }
        if Pref.spatial.on {
            sound.cross = Float(Pref.spatialWidth.number) * 0.7
            sound.crossDelay = Pref.spatialMode.text == "Speakers" ? Float(0.2 + Pref.spatialAngle.number / 90 * 0.5) : 0.3
        }
        sound.mono = Pref.mono.on
        sound.semitones = Float(Pref.pitch.number)
        if Pref.volumeCurve.on { sound.limit = Float(Pref.volumeLimit.number) }
        return sound
    }
}

/// A ring of samples.
private final class Line {
    let size: Int
    private let samples: UnsafeMutablePointer<Float>
    private var place = 0
    /// What a comb filter remembers of its last echo.
    var held: Float = 0

    init(_ size: Int) {
        self.size = max(size, 1)
        samples = .allocate(capacity: self.size)
        samples.initialize(repeating: 0, count: self.size)
    }
    deinit { samples.deallocate() }

    var oldest: Float { samples[place] }
    func push(_ value: Float) { samples[place] = value; place += 1; if place == size { place = 0 } }
    /// The sample from `delay` samples ago, between two when it falls there.
    func back(_ delay: Float) -> Float {
        let whole = Int(delay), part = delay - Float(whole)
        var i = place - 1 - whole; if i < 0 { i += size }
        var j = i - 1; if j < 0 { j += size }
        return samples[i] * (1 - part) + samples[j] * part
    }
}

/// Changes the sound of a song on its way to the speaker. Runs on the audio thread; nothing here waits or asks for memory while a song plays,
/// except for the moment a setting changes.
final class SoundShaper {
    private var sound = Sound()
    private let rate: Float
    private var filters: [(k: Biquad, l1: Double, l2: Double, r1: Double, r2: Double)] = []
    private var combs: [[Line]] = [[], []]
    private var passes: [[Line]] = [[], []]
    private let ears: [Line]
    private let pitchLines: [Line]
    private var pitchPlace: Float = 0
    private var shade: (Float, Float) = (0, 0)
    private var behind: (Float, Float) = (0, 0)
    private var angle: Float = 0
    private var level: Float = 0
    /// The song's own loudness so far, and the gain that evens it out.
    private var heard: Float = 0.02
    private var even: Float = 1

    init(rate: Float) {
        self.rate = rate
        ears = [Line(Int(rate / 100)), Line(Int(rate / 100))]
        pitchLines = [Line(Int(rate / 8)), Line(Int(rate / 8))]
    }

    func set(_ new: Sound) {
        if new.bands != sound.bands || filters.count != new.bands.count {
            filters = new.bands.enumerated().map { i, band in
                let old = filters.indices.contains(i) ? filters[i] : (k: Biquad(band, rate: Double(rate)), l1: 0, l2: 0, r1: 0, r2: 0)
                return (k: Biquad(band, rate: Double(rate)), l1: old.l1, l2: old.l2, r1: old.r1, r2: old.r2)
            }
        }
        if new.room != nil, combs[0].isEmpty {
            // Freeverb's tunings, made for 44.1 kHz.
            for side in 0..<2 {
                let spread = side * 23
                combs[side] = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { Line(Int(Float($0 + spread) * rate / 44100)) }
                passes[side] = [556, 441, 341, 225].map { Line(Int(Float($0 + spread) * rate / 44100)) }
            }
        } else if new.room == nil {
            combs = [[], []]; passes = [[], []]
        }
        sound = new
    }

    /// `step` is 1 for separate channels and 2 when left and right take turns.
    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int, step: Int) {
        guard !sound.isPlain, count > 0 else { return }
        let gain = pow(10, sound.output / 20) * pow(10, sound.preamp / 20) * sound.limit
        let boost = pow(10, (sound.press?.boost ?? 0) / 20)
        let shift = pow(2, sound.semitones / 12)
        let window = rate * 0.06
        let turnStep = sound.turn > 0 ? 2 * Float.pi / (sound.turn * rate) : 0
        let far = sound.cross, farDelay = max(sound.crossDelay * rate / 1000, 1)
        let evenStep = 1 / (rate * 1.5)

        for frame in 0..<count {
            let i = frame * step
            var l = left[i], r = right[i]

            if sound.semitones != 0 {
                pitchLines[0].push(l); pitchLines[1].push(r)
                pitchPlace += (1 - shift) / window
                pitchPlace -= pitchPlace.rounded(.down)
                let other = pitchPlace + 0.5 - (pitchPlace + 0.5).rounded(.down)
                let a = sin(.pi * pitchPlace), b = sin(.pi * other)
                let share = a * a, rest = b * b
                l = pitchLines[0].back(pitchPlace * window) * share + pitchLines[0].back(other * window) * rest
                r = pitchLines[1].back(pitchPlace * window) * share + pitchLines[1].back(other * window) * rest
            }

            for f in filters.indices {
                let k = filters[f].k
                let x = Double(l), y = k.b0 * x + filters[f].l1
                filters[f].l1 = k.b1 * x - k.a1 * y + filters[f].l2
                filters[f].l2 = k.b2 * x - k.a2 * y
                l = Float(y)
                let u = Double(r), v = k.b0 * u + filters[f].r1
                filters[f].r1 = k.b1 * u - k.a1 * v + filters[f].r2
                filters[f].r2 = k.b2 * u - k.a2 * v
                r = Float(v)
            }

            if sound.evenOut {
                heard += (max(l * l, r * r) - heard) * evenStep
                // Toward -17 dB, at most 6 dB either way, and not on silence.
                if heard > 1e-5 { even += (min(max(0.14 / heard.squareRoot(), 0.5), 2) - even) * evenStep }
                l *= even; r *= even
            }

            if let press = sound.press {
                let peak = max(abs(l), abs(r))
                level += (peak - level) * (peak > level ? 0.004 : 0.0002)
                let over = 20 * log10(max(level, 1e-6)) - press.threshold
                let cut = over > 0 ? pow(10, -over * (1 - 1 / press.ratio) / 20) : 1
                l *= cut * boost; r *= cut * boost
            }

            if far > 0 {
                shade.0 += (l - shade.0) * 0.1; shade.1 += (r - shade.1) * 0.1
                ears[0].push(shade.0); ears[1].push(shade.1)
                let fromRight = ears[1].back(farDelay), fromLeft = ears[0].back(farDelay)
                l = (l + fromRight * far) / (1 + far * 0.6)
                r = (r + fromLeft * far) / (1 + far * 0.6)
            }

            if turnStep > 0 {
                angle += turnStep
                if angle > 2 * .pi { angle -= 2 * .pi }
                let side = sin(angle), back = max(-cos(angle), 0)
                let middle = (l + r) * 0.5
                let near = middle + (l - r) * 0.25, away = middle - (l - r) * 0.25
                behind.0 += (near - behind.0) * 0.18; behind.1 += (away - behind.1) * 0.18
                // Darker behind the head, as outer ears make it.
                l = (near * (1 - back * 0.7) + behind.0 * back * 0.7) * (0.62 - side * 0.5)
                r = (away * (1 - back * 0.7) + behind.1 * back * 0.7) * (0.62 + side * 0.5)
                l *= 1.35; r *= 1.35
            }

            if let room = sound.room, !combs[0].isEmpty {
                let input = (l + r) * 0.015
                let keep = 0.7 + room.size * 0.28, damp = room.damp * 0.4
                func echo(_ side: Int) -> Float {
                    var sum: Float = 0
                    for line in combs[side] {
                        let out = line.oldest
                        line.held = out * (1 - damp) + line.held * damp
                        line.push(input + line.held * keep)
                        sum += out
                    }
                    for line in passes[side] {
                        let out = line.oldest
                        line.push(sum + out * 0.5)
                        sum = out - sum
                    }
                    return sum
                }
                let el = echo(0), er = echo(1)
                l = l * (1 - room.wet * 0.4) + el * room.wet * 3
                r = r * (1 - room.wet * 0.4) + er * room.wet * 3
            }

            if sound.mono { l = (l + r) * 0.5; r = l }
            left[i] = Self.soft(l * gain)
            right[i] = Self.soft(r * gain)
        }
    }

    /// Bends peaks over instead of letting them clip.
    static func soft(_ x: Float) -> Float {
        let size = abs(x)
        guard size > 0.8 else { return x.isFinite ? x : 0 }
        guard size.isFinite else { return 0 }
        return (x < 0 ? -1 : 1) * (0.8 + 0.2 * tanh((size - 0.8) / 0.2))
    }
}
