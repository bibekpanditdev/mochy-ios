import Foundation

/// One point on the equalizer's curve. Two are the same when they sound the same.
struct Band: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case low = "Low shelf", peak = "Peak", high = "High shelf" }
    var id = UUID()
    var kind = Kind.peak
    var frequency: Double
    var gain = 0.0
    var q = 1.41
    var on = true

    static func == (a: Band, b: Band) -> Bool { a.kind == b.kind && a.frequency == b.frequency && a.gain == b.gain && a.q == b.q && a.on == b.on }
    func hash(into hasher: inout Hasher) { hasher.combine(frequency); hasher.combine(gain) }

    /// Mochy's ten starting points.
    static let standard = [31.0, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000].map { Band(frequency: $0) }

    static func stored() -> [Band] {
        guard let data = UserDefaults.standard.data(forKey: Pref.eqBands.rawValue), let bands = try? JSONDecoder().decode([Band].self, from: data) else { return standard }
        return bands
    }

    /// How far a curve has to come down so that the limiter at the end can catch the rest. High notes may stand out more: songs have little up there.
    static func headroom(_ bands: [Band]) -> Double {
        let filters = bands.filter { $0.on && $0.gain != 0 }.map { Biquad($0, rate: 48000) }
        guard !filters.isEmpty else { return 0 }
        var worst = 0.0
        for i in 0..<160 {
            let f = 20 * pow(1000, Double(i) / 159)
            let gain = filters.reduce(0.0) { $0 + $1.gain(at: f, rate: 48000) }
            worst = max(worst, gain - 4 - 3 * max(0, log2(f / 1000)))
        }
        return worst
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
    struct Room: Equatable {
        var name = "Room"
        var mix: Float = 0.5, size: Float = 0.55, damp: Float = 0.45, wet: Float = 0.6, dry: Float = 1, width: Float = 1
        /// Milliseconds before the room answers.
        var delay: Float = 12
        /// Hertz. Below it nothing goes into the room, so the bass stays dry.
        var lowCut: Float = 180
    }
    /// Source: eq/ReverbSettings.kt.
    static let rooms = [
        Room(), Room(name: "Studio", mix: 0.4, size: 0.3, damp: 0.65, wet: 0.45, width: 0.8, delay: 5, lowCut: 250),
        Room(name: "Bathroom", mix: 0.5, size: 0.42, damp: 0.05, wet: 0.7, width: 0.6, delay: 2, lowCut: 120), Room(name: "Plate", mix: 0.45, size: 0.65, damp: 0.1, wet: 0.55, delay: 0, lowCut: 300),
        Room(name: "Hall", mix: 0.5, size: 0.78, damp: 0.35, wet: 0.6, delay: 25, lowCut: 150), Room(name: "Cathedral", mix: 0.55, size: 0.95, damp: 0.2, wet: 0.7, delay: 40, lowCut: 120),
        Room(name: "Stadium", mix: 0.6, size: 0.9, damp: 0.5, wet: 0.65, delay: 60, lowCut: 200), Room(name: "Dreamy", mix: 0.7, size: 0.93, damp: 0.6, wet: 0.85, delay: 30, lowCut: 300),
    ]
    /// Where each part of a room is stored.
    static let roomParts: [(Pref, WritableKeyPath<Room, Float>)] = [
        (.reverbMix, \.mix), (.reverbSize, \.size), (.reverbDamp, \.damp), (.reverbWet, \.wet), (.reverbDry, \.dry), (.reverbWidth, \.width), (.reverbDelay, \.delay), (.reverbLowCut, \.lowCut),
    ]

    /// Loudness: decibels on top, and how far quiet parts come up toward the loud ones. Source: eq/audio/LoudnessAudioProcessor.kt.
    struct Press: Equatable {
        var boost: Float, squash: Float
        var threshold: Float { -10 - 24 * squash }
        var ratio: Float { 1 + 3 * squash }
        var lift: Float { boost - threshold * (1 - 1 / ratio) * 0.5 }
    }

    var bands: [Band] = []
    /// Decibels.
    var output: Float = 0
    var room: Room?
    var press: Press?
    var evenOut = false
    /// Decibels on top of evening out.
    var preamp: Float = 0
    /// Turns around the head each second. 0 is off.
    var turn: Float = 0
    /// How far to the side a turn goes, 0 to 1.
    var depth: Float = 0
    /// How much of each side reaches the far ear. 0 is off.
    var cross: Float = 0
    /// Milliseconds the far ear waits.
    var crossDelay: Float = 0.3
    /// Hertz. The head keeps higher notes from the far ear.
    var crossCut: Float = 700
    var mono = false
    var semitones: Float = 0
    var limit: Float = 1

    var isPlain: Bool { self == Sound() }

    static func stored() -> Sound {
        var sound = Sound()
        if Pref.equalizer.on {
            sound.bands = Band.stored()
            if Pref.autoEqOn.on, let fit = AutoEq.Fit.stored() { sound.bands += fit.filters }
            sound.bands.removeAll { !$0.on || $0.gain == 0 }
            sound.output = Float(Pref.eqOutput.number - (Pref.eqAuto.on ? Band.headroom(sound.bands) : 0))
        }
        if Pref.reverb.on {
            var room = Room(name: "")
            for (pref, part) in roomParts { room[keyPath: part] = Float(pref.number) }
            sound.room = room
        }
        if Pref.eightD.on {
            sound.turn = Float(min(max(Pref.eightDSpeed.number, 0.05), 0.5))
            sound.depth = Float(Pref.eightDDepth.number)
            let level = Float(Pref.eightDRoom.number)
            if sound.room == nil, level > 0 { sound.room = Room(name: "", mix: level * 0.6, size: 0.3 + level * 0.6, damp: 0.4, wet: 0.6) }
        }
        if Pref.loudness.on { sound.press = Press(boost: Float(Pref.loudBoost.number), squash: Float(Pref.loudSquash.number)) }
        sound.evenOut = Pref.normalize.on
        sound.preamp = Pref.normalize.on ? Float(Pref.preamp.number) : 0
        if Pref.spatial.on {
            let amount = Float(Pref.spatialWidth.number)
            if Pref.spatialMode.text == "Speakers" {
                // A head 17.5 cm wide between two speakers.
                let angle = Float(Pref.spatialAngle.number) * .pi / 180
                sound.cross = (0.8 - 0.3 * sin(angle)) * amount
                sound.crossDelay = 0.255 * (angle + sin(angle))
                sound.crossCut = 2600 - 1600 * sin(angle)
            } else {
                sound.cross = pow(10, -Float(Pref.spatialFeed.number) / 20) * amount
                sound.crossCut = Float(Pref.spatialCutoff.number)
            }
        }
        sound.mono = Pref.mono.on
        sound.semitones = Pref.keepPitch.on ? Float(Pref.pitch.number) : 0
        if Pref.volumeCurve.on { sound.limit = Float(Pref.volumeLimit.number) }
        return sound
    }
}

/// A ring of samples.
final class DelayLine {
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

/// What can lie over a fade. Source: enum TransportEffect in constants/PreferenceKeys.kt.
enum FadeEffect: String, CaseIterable {
    case none = "None", echo = "Echo", rewind = "Rewind", tape = "Tape stop", far = "Fade to far", wash = "Reverb wash", sweep = "Filter sweep"
    /// These also open up again when a song comes back. The others only have an ending.
    var opens: Bool { self == .far || self == .sweep }
    static var chosen: FadeEffect { FadeEffect(rawValue: Pref.fadeEffect.text) ?? .none }
}

/// A song fading out or in under an effect. It brings the volume down itself, because echoes must be heard after the song.
final class FadeRun {
    private let effect: FadeEffect
    private let leaving: Bool
    private let length: Float
    private let rate: Float
    private var place: Float = 0
    /// How many samples the ear is behind the song.
    private var lag: Float = 0
    private var memory: [DelayLine] = []
    private var rooms: [[DelayLine]] = []
    private var low: [Float] = [0, 0], band: [Float] = [0, 0]

    init(_ effect: FadeEffect, seconds: Double, rate: Float, leaving: Bool) {
        self.effect = effect
        self.leaving = leaving
        self.rate = rate
        length = max(Float(seconds) * rate, 1)
        switch effect {
        case .echo: memory = [DelayLine(Int(rate * 0.4)), DelayLine(Int(rate * 0.4))]
        case .rewind, .tape: memory = [DelayLine(Int(length) + 4), DelayLine(Int(length) + 4)]
        case .wash: rooms = [0, 23].map { spread in [1422, 1491, 1557, 1617].map { DelayLine(Int(Float($0 + spread) * rate / 44100)) } }
        default: break
        }
    }

    private func ease(_ x: Float) -> Float { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }

    func run(_ l: inout Float, _ r: inout Float) {
        let done = min(place / length, 1), p = leaving ? done : 1 - done
        place += 1
        let down = 1 - ease(p)
        switch effect {
        case .none: l *= down; r *= down
        case .echo:
            let gap = rate * 0.32, end = 1 - ease((p - 0.8) / 0.2), dry = 1 - ease(p * 1.8)
            let left = memory[0].back(gap), right = memory[1].back(gap)
            memory[0].push(l * dry + right * 0.6); memory[1].push(r * dry + left * 0.6)
            l = (l * dry + left * 0.7) * end; r = (r * dry + right * 0.7) * end
        case .rewind:
            // Forward for almost half of the time, then back over the same stretch.
            memory[0].push(l); memory[1].push(r)
            let speed = 1 - 2 * ease((p - 0.45) / 0.1)
            lag = min(lag + 1 - speed, place - 1)
            let end = 1 - ease((p - 0.6) / 0.4)
            l = memory[0].back(max(min(lag, length), 0)) * end; r = memory[1].back(max(min(lag, length), 0)) * end
        case .tape:
            memory[0].push(l); memory[1].push(r)
            lag = min(lag + p, place - 1)
            let end = 1 - ease((p - 0.6) / 0.4)
            l = memory[0].back(max(min(lag, length), 0)) * end; r = memory[1].back(max(min(lag, length), 0)) * end
        case .far, .sweep:
            let bottom: Float = effect == .far ? 400 : 120, ring: Float = effect == .far ? 1.4 : 0.6
            let cut = 14000 * pow(bottom / 14000, p), f = 2 * sin(.pi * min(cut / rate, 0.16))
            let end = effect == .far ? down : 1 - ease((p - 0.6) / 0.4)
            func pass(_ x: Float, _ side: Int) -> Float {
                low[side] += f * band[side]
                band[side] += f * (x - low[side] - ring * band[side])
                return low[side]
            }
            // While it is nearly open the filter fades in, because it can't open all the way.
            let share = min(p * 8, 1)
            l = (l + (pass(l, 0) - l) * share) * end; r = (r + (pass(r, 1) - r) * share) * end
        case .wash:
            let input = (l + r) * 0.12 * down, end = 1 - ease((p - 0.8) / 0.2)
            func room(_ side: Int) -> Float { rooms[side].reduce(Float(0)) { sum, line in let out = line.oldest; line.push(input + out * 0.93); return sum + out } }
            l = (l * down + room(0) * p) * end; r = (r * down + room(1) * p) * end
        }
    }
}

/// Changes the sound of a song on its way to the speaker. Runs on the audio thread; nothing here waits or asks for memory while a song plays,
/// except for the moment a setting changes.
final class SoundShaper {
    private var sound = Sound()
    private let rate: Float
    private var filters: [(k: Biquad, l1: Double, l2: Double, r1: Double, r2: Double)] = []
    private var combs: [[DelayLine]] = [[], []]
    private var passes: [[DelayLine]] = [[], []]
    private let ears: [DelayLine]
    private let pitchLines: [DelayLine]
    private var pitchPlace: Float = 0
    private var shade: (Float, Float) = (0, 0)
    private var behind: (Float, Float) = (0, 0)
    private var angle: Float = 0
    /// What waits to go into the room, and the low cut in front of it.
    private let waiting: DelayLine
    private var cut: (Float, Float) = (0, 0)
    var fade: FadeRun?
    private var level: Float = 0
    /// The song's own loudness so far, and the gain that evens it out.
    private var heard: Float = 0.02
    private var heardFor: Float
    private(set) var even: Float = 1
    /// The gain of the song before, when an album keeps its loud and quiet songs.
    var kept: Float?

    init(rate: Float) {
        self.rate = rate
        heardFor = rate * 1.5
        waiting = DelayLine(Int(rate * 0.13))
        ears = [DelayLine(Int(rate / 100)), DelayLine(Int(rate / 100))]
        pitchLines = [DelayLine(Int(rate / 8)), DelayLine(Int(rate / 8))]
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
                combs[side] = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { DelayLine(Int(Float($0 + spread) * rate / 44100)) }
                passes[side] = [556, 441, 341, 225].map { DelayLine(Int(Float($0 + spread) * rate / 44100)) }
            }
        } else if new.room == nil {
            combs = [[], []]; passes = [[], []]
        }
        sound = new
    }

    /// `step` is 1 for separate channels and 2 when left and right take turns.
    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int, step: Int) {
        guard !sound.isPlain || fade != nil, count > 0 else { return }
        let gain = pow(10, sound.output / 20) * pow(10, sound.preamp / 20) * sound.limit
        let boost = pow(10, (sound.press?.lift ?? 0) / 20)
        let shift = pow(2, sound.semitones / 12)
        let window = rate * 0.06
        let turnStep = 2 * Float.pi * sound.turn / rate
        let far = sound.cross, farDelay = max(sound.crossDelay * rate / 1000, 1), farShade = 1 - exp(-2 * .pi * sound.crossCut / rate)
        let roomDelay = (sound.room?.delay ?? 0) * rate / 1000, roomCut = exp(-2 * .pi * (sound.room?.lowCut ?? 0) / rate)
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
                // The average of the last minute, silence left out, so quiet verses stay quiet.
                let power = max(l * l, r * r)
                if power > 1e-6 { heardFor = min(heardFor + 1, rate * 60); heard += (power - heard) / heardFor }
                // Toward -17 dB, at most 6 dB either way.
                if let kept { even = kept } else { even += (min(max(0.14 / max(heard, 1e-5).squareRoot(), 0.5), 2) - even) * evenStep }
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
                shade.0 += (l - shade.0) * farShade; shade.1 += (r - shade.1) * farShade
                ears[0].push(shade.0); ears[1].push(shade.1)
                let fromRight = ears[1].back(farDelay), fromLeft = ears[0].back(farDelay)
                l = (l + fromRight * far) / (1 + far * 0.6)
                r = (r + fromLeft * far) / (1 + far * 0.6)
            }

            if turnStep > 0 {
                angle += turnStep
                if angle > 2 * .pi { angle -= 2 * .pi }
                let side = sin(angle) * sound.depth, back = max(-cos(angle), 0) * sound.depth
                behind.0 += (l - behind.0) * 0.18; behind.1 += (r - behind.1) * 0.18
                // Darker behind the head, as outer ears make it.
                let place = (side + 1) * .pi / 4
                l = (l + (behind.0 - l) * back * 0.6) * cos(place) * 1.25
                r = (r + (behind.1 - r) * back * 0.6) * sin(place) * 1.25
            }

            if let room = sound.room, !combs[0].isEmpty {
                waiting.push((l + r) * 0.015)
                let late = waiting.back(roomDelay)
                cut.0 = roomCut * (cut.0 + late - cut.1); cut.1 = late
                let input = cut.0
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
                let wet = room.wet * 3, near = wet * (room.width / 2 + 0.5), away = wet * (1 - room.width) / 2
                let roomL = el * near + er * away + l * room.dry, roomR = er * near + el * away + r * room.dry
                l += (roomL - l) * room.mix
                r += (roomR - r) * room.mix
            }

            if sound.mono { l = (l + r) * 0.5; r = l }
            fade?.run(&l, &r)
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
