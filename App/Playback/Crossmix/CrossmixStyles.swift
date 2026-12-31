import Foundation

/// Per-deck real-time DSP parameter snapshot evaluated from a CrossmixStyle at one transition beat.
/// Source: crossmix/CrossmixStyles.kt.
struct CrossmixFxParams: Equatable, Sendable {
    static let openHz: Float = 20_000

    enum Deck: Equatable, Sendable {
        case live
        case loop
        case spinBack
        case tapeStop
    }

    var gain: Float = 1
    var lowCutHz: Float = 0
    var highCutHz: Float = openHz
    var resonance: Float = 0.707
    var lowBand: Float = 1
    var midBand: Float = 1
    var highBand: Float = 1
    var vocalCenterCut: Float = 0
    var sideCut: Float = 0
    var bassCut: Float = 0
    var echoSend: Float = 0
    var echoBeats: Float = 0.75
    var echoFeedback: Float = 0.45
    var echoTone: Float = 0.6
    var echoPingPong: Bool = false
    var reverbSend: Float = 0
    var reverbSize: Float = 0.84
    var reverbFreeze: Float = 0
    var gateDepth: Float = 0
    var gateDivision: Float = 4
    var gateDuty: Float = 0.5
    var flangerMix: Float = 0
    var flangerRateHz: Float = 0.3
    var crush: Float = 0
    var pan: Float = 0
    var width: Float = 1
    var orbit: Float = 0
    var orbitBeats: Float = 8
    var noiseLevel: Float = 0
    var noiseHz: Float = 1_000
    var deck: Deck = .live
    var deckAmount: Float = 0
    var deckMark: Float = 0

    /// Transition beat clock fed to CrossmixDSP for beat-synced echo, gate, orbit, and loop roll.
    var beat: Float = 0
    var beatMs: Float = 500

    mutating func reset() {
        self = CrossmixFxParams()
    }

    mutating func recede(distance: Float, side: Float, room: Float = 1) {
        let d = min(max(distance, 0), 1)
        guard d > 0 else { return }
        gain *= pow(10, -12 * pow(d, 1.25) / 20)
        highCutHz = min(highCutHz, CrossmixCurve.sweep(pow(d, 0.85), from: Self.openHz, to: 950))
        resonance += (0.62 - resonance) * d
        midBand *= 1 - 0.4 * d
        width *= 1 - 0.8 * d
        pan = min(max(pan + side * 0.6 * d, -1), 1)
        reverbSend = max(reverbSend, 0.3 * room * d)
    }
}

enum CrossmixRole: Sendable {
    case outgoing
    case incoming
}

enum StyleUse: Sendable {
    case everyday
    case lift
    case fall
    case flavour
}

/// All 27 DJ transition styles from Mochy CrossMix. Source: crossmix/CrossmixStyles.kt.
enum CrossmixStyle: String, CaseIterable, Identifiable, Sendable {
    case silkBlend = "Silk blend"
    case bassSwap = "Bass swap"
    case filterSweep = "Filter sweep"
    case highPassLift = "High-pass lift"
    case echoOut = "Echo out"
    case dubThrow = "Dub throw"
    case reverbWash = "Reverb wash"
    case backspin = "Backspin"
    case rewindWash = "Rewind wash"
    case tapeStop = "Tape stop"
    case powerDown = "Power down"
    case loopRoll = "Loop roll"
    case stutterGate = "Stutter gate"
    case riserBuild = "Riser build"
    case downlifter = "Downlifter"
    case phaserGlide = "Phaser glide"
    case lofiMelt = "Lo-fi melt"
    case spatialOrbit = "Spatial orbit"
    case dopplerPass = "Doppler pass"
    case vocalHandoff = "Vocal hand-off"
    case dropCut = "Drop cut"
    case gateFade = "Gate fade"
    case harmonicGlide = "Harmonic glide"
    case breakdownBridge = "Breakdown bridge"
    case thunderDrop = "Thunder drop"
    case farAway = "Fade to far"
    case dampen = "Dampen"

    var id: String { rawValue }
    var label: String { rawValue }

    var ordinal: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    var needsBeatMatch: Bool {
        switch self {
        case .bassSwap, .stutterGate, .dropCut, .gateFade, .harmonicGlide: true
        default: false
        }
    }

    var entersAtEnd: Bool {
        switch self {
        case .highPassLift, .echoOut, .dubThrow, .backspin, .rewindWash, .tapeStop,
             .powerDown, .loopRoll, .riserBuild, .vocalHandoff, .dropCut, .thunderDrop: true
        default: false
        }
    }

    var lengths: [Int] {
        switch self {
        case .silkBlend, .filterSweep, .highPassLift, .downlifter, .dopplerPass,
             .dropCut, .thunderDrop, .farAway, .dampen, .loopRoll: [8, 16]
        case .bassSwap: [8, 16, 32]
        case .echoOut, .backspin, .tapeStop, .vocalHandoff: [4, 8]
        case .dubThrow, .rewindWash, .powerDown: [8]
        case .reverbWash, .lofiMelt, .breakdownBridge: [16, 24]
        case .stutterGate, .riserBuild, .phaserGlide, .spatialOrbit, .gateFade, .harmonicGlide: [16, 32]
        }
    }

    var tailBeats: Int {
        switch self {
        case .echoOut, .rewindWash, .thunderDrop: 12
        case .dubThrow, .reverbWash: 16
        case .powerDown, .downlifter, .spatialOrbit, .vocalHandoff, .farAway: 8
        case .riserBuild, .breakdownBridge: 4
        case .dampen: 6
        default: 0
        }
    }

    var use: StyleUse {
        switch self {
        case .silkBlend, .bassSwap, .filterSweep, .echoOut, .vocalHandoff,
             .dropCut, .harmonicGlide, .farAway, .dampen: .everyday
        case .highPassLift, .backspin, .loopRoll, .riserBuild, .thunderDrop: .lift
        case .tapeStop, .powerDown, .downlifter: .fall
        default: .flavour
        }
    }

    var blendsBoth: Bool { !entersAtEnd && self != .farAway && self != .dampen }

    func swapAt(_ length: Int) -> Int {
        entersAtEnd ? length : length - min(8, length / 2)
    }

    static func headroom(_ own: Float, _ other: Float) -> Float {
        let power = own * own + other * other
        return power > 1 ? 1 / sqrt(power) : 1
    }

    func evaluate(role: CrossmixRole, beat: Float, length: Float, swap: Float, variation: Int) -> CrossmixFxParams {
        var out = CrossmixFxParams()
        let p = min(max(beat / max(length, 1e-4), 0), 1)
        let swapShare = min(max(swap / max(length, 1e-4), 0.1), 1)
        let outgoing = role == .outgoing
        let openHz = CrossmixFxParams.openHz
        let ramp = CrossmixCurve.ramp
        let smooth = CrossmixCurve.smooth
        let fadeOut = CrossmixCurve.fadeOut
        let fadeIn = CrossmixCurve.fadeIn
        let cutAt = CrossmixCurve.cutAt
        let entry = CrossmixCurve.entry
        let sweepDown = CrossmixCurve.sweep
        let sweepUp = CrossmixCurve.sweep
        let entryHP = CrossmixCurve.entryHighPass

        switch self {
        case .silkBlend:
            if outgoing {
                out.gain = beat <= swap ? 1 : fadeOut(ramp(beat, swap, length))
                out.highCutHz = sweepDown(pow(ramp(beat, swap, length), 0.8), openHz, 1_600)
            } else {
                out.gain = fadeIn(ramp(beat, 0, swap))
                out.lowCutHz = entryHP(p, 900, 0.8 * swapShare)
            }
        case .bassSwap:
            if outgoing {
                out.gain = beat <= swap ? 1 : fadeOut(ramp(beat, swap, length))
                out.highCutHz = sweepDown(ramp(p, 0.3, 1), openHz, 2_200)
            } else {
                out.gain = fadeIn(ramp(beat, 0, swap))
                out.lowCutHz = entryHP(p, 520, 0.9 * swapShare)
            }
        case .filterSweep:
            if outgoing {
                out.highCutHz = sweepDown(pow(p, 0.6), openHz, 300)
                out.resonance = 0.707 + 0.15 * sin(Float.pi * p)
                out.gain = fadeOut(ramp(p, 0.6, 1))
            } else {
                out.lowCutHz = entryHP(p, 1_200, 0.6)
                out.gain = fadeIn(ramp(p, 0, 0.5))
            }
        case .highPassLift:
            if outgoing {
                out.lowCutHz = sweepUp(pow(ramp(p, 0, 1), 1.4), 20, 1_900)
                out.resonance = 0.9
                out.reverbSend = 0.25 * p
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.25)
            }
        case .echoOut:
            if outgoing {
                out.echoBeats = 1
                out.echoSend = ramp(beat, length - 1, length - 0.05) * max(cutAt(beat, length + 0.01), 0)
                out.echoFeedback = 0.45
                out.echoTone = 0.55
                out.highCutHz = sweepDown(ramp(beat, length - 1, length), openHz, 9_000)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.5)
                out.lowCutHz = sweepDown(ramp(beat, length, length + 2), 420, 0)
            }
        case .dubThrow:
            if outgoing {
                out.echoBeats = 0.5
                out.echoPingPong = true
                out.echoSend = ramp(beat, length - 6, length - 1) * max(cutAt(beat, length + 0.01), 0)
                out.echoFeedback = 0.72
                out.echoTone = 0.25
                out.reverbSend = 0.18 * ramp(beat, length - 4, length)
                out.highCutHz = sweepDown(ramp(beat, length - 4, length), openHz, 1_800)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 1)
                out.highCutHz = sweepUp(ramp(beat, length, length + 4), 900, openHz)
            }
        case .reverbWash:
            if outgoing {
                out.reverbSend = 0.95 * smooth(p) * max(cutAt(beat, length + 0.01), 0)
                out.reverbSize = 0.9
                out.reverbFreeze = ramp(p, 0.8, 1) * 0.6
                out.highCutHz = sweepDown(ramp(p, 0.3, 1), openHz, 2_200)
                out.gain = fadeOut(ramp(p, 0.15, 0.9))
            } else {
                out.gain = fadeIn(ramp(p, 0.35, 1))
                out.highCutHz = sweepUp(ramp(p, 0.35, 1), 1_200, openHz)
                out.reverbSend = 0.3 * (1 - ramp(p, 0.6, 1))
            }
        case .backspin:
            if outgoing {
                let spinBeats: Float = variation % 2 == 0 ? 2 : 1.5
                let t = ramp(beat, length - spinBeats, length)
                if t > 0 { out.deck = .spinBack; out.deckAmount = t }
                out.highCutHz = sweepDown(t, openHz, 2_400)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.12)
            }
        case .rewindWash:
            if outgoing {
                let t = ramp(beat, length - 2, length)
                if t > 0 { out.deck = .spinBack; out.deckAmount = t }
                out.reverbSend = 0.75 * ramp(beat, length - 3, length - 1) * max(cutAt(beat, length + 0.01), 0)
                out.reverbSize = 0.92
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.25)
                out.highCutHz = sweepUp(ramp(beat, length, length + 4), 700, openHz)
            }
        case .tapeStop:
            if outgoing {
                let stopBeats: Float = variation % 2 == 0 ? 2 : 3
                let t = ramp(beat, length - stopBeats, length)
                if t > 0 { out.deck = .tapeStop; out.deckAmount = t }
                out.highCutHz = sweepDown(t, openHz, 1_600)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.12)
            }
        case .powerDown:
            if outgoing {
                let t = ramp(beat, length - 4, length)
                if t > 0 { out.deck = .tapeStop; out.deckAmount = t }
                out.highCutHz = sweepDown(t, openHz, 900)
                out.reverbSend = 0.5 * t * max(cutAt(beat, length + 0.01), 0)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 2)
                out.lowCutHz = sweepDown(ramp(beat, length, length + 4), 650, 0)
            }
        case .loopRoll:
            if outgoing {
                let rollStart = length - 4
                if beat >= rollStart {
                    let step = min(max(Int(beat - rollStart), 0), 3)
                    out.deck = .loop
                    out.deckAmount = 1.0 / Float(1 << step)
                    out.deckMark = rollStart + Float(step)
                }
                out.lowCutHz = sweepUp(ramp(beat, rollStart - 4, length), 20, 1_300)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.06)
            }
        case .stutterGate:
            if outgoing {
                out.gateDivision = variation % 2 == 0 ? 4 : 2
                out.gateDepth = 0.9 * smooth(ramp(p, 0.1, 0.8))
                out.gateDuty = 0.55 - 0.3 * p
                out.echoSend = 0.18 * ramp(p, 0.5, 1)
                out.echoBeats = 0.25
                out.gain = fadeOut(ramp(p, 0.75, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0.35, 0.85))
            }
        case .riserBuild:
            if outgoing {
                out.noiseLevel = 0.3 * pow(ramp(p, 0.2, 1), 1.6) * cutAt(beat, length)
                out.noiseHz = sweepUp(ramp(p, 0.2, 1), 350, 9_000)
                out.lowCutHz = sweepUp(ramp(p, 0.3, 1), 20, 850)
                out.reverbSend = 0.35 * ramp(p, 0.4, 1) * max(cutAt(beat, length + 0.01), 0)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.03)
                out.lowBand = 1 + 0.18 * (1 - ramp(beat, length, length + 1))
            }
        case .downlifter:
            if outgoing {
                out.noiseLevel = 0.22 * (1 - ramp(p, 0.05, 0.6)) * ramp(p, 0, 0.05)
                out.noiseHz = sweepDown(ramp(p, 0, 0.6), 7_000, 280)
                out.highCutHz = sweepDown(ramp(p, 0, 0.8), openHz, 600)
                out.reverbSend = 0.45 * ramp(p, 0.1, 0.7)
                out.gain = fadeOut(ramp(p, 0.2, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0.3, 1))
                out.highCutHz = sweepUp(ramp(p, 0.3, 1), 1_800, openHz)
            }
        case .phaserGlide:
            if outgoing {
                out.flangerMix = 0.65 * smooth(ramp(p, 0, 0.6))
                out.flangerRateHz = 0.2 + 0.3 * p
                out.gain = fadeOut(ramp(p, 0.2, 1))
            } else {
                out.flangerMix = 0.5 * (1 - ramp(p, 0.4, 1))
                out.flangerRateHz = 0.35
                out.gain = fadeIn(ramp(p, 0, 0.8))
            }
        case .lofiMelt:
            if outgoing {
                out.crush = 0.85 * smooth(ramp(p, 0, 0.8))
                out.highCutHz = sweepDown(ramp(p, 0, 1), openHz, 2_800)
                out.width = 1 - 0.6 * p
                out.gain = fadeOut(ramp(p, 0.25, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0.1, 0.9))
                out.highCutHz = sweepUp(ramp(p, 0.1, 1), 2_800, openHz)
                out.crush = 0.35 * (1 - ramp(p, 0.2, 0.7))
            }
        case .spatialOrbit:
            if outgoing {
                out.orbit = smooth(ramp(p, 0, 0.8))
                out.orbitBeats = variation % 2 == 0 ? 8 : 16
                out.width = 1 + 0.6 * p
                out.reverbSend = 0.55 * ramp(p, 0.2, 1) * max(cutAt(beat, length + 0.01), 0)
                out.gain = fadeOut(ramp(p, 0.3, 1))
            } else {
                out.pan = -0.75 * (1 - smooth(ramp(p, 0.2, 1)))
                out.width = 0.3 + 0.7 * ramp(p, 0.3, 1)
                out.gain = fadeIn(ramp(p, 0.15, 0.9))
            }
        case .dopplerPass:
            if outgoing {
                out.pan = 0.85 * smooth(p)
                out.highCutHz = sweepDown(ramp(p, 0.3, 1), openHz, 1_500)
                out.gain = fadeOut(ramp(p, 0.2, 1))
            } else {
                out.pan = -0.85 * (1 - smooth(p))
                out.highCutHz = sweepUp(ramp(p, 0, 0.7), 1_500, openHz)
                out.gain = fadeIn(ramp(p, 0, 0.8))
            }
        case .vocalHandoff:
            if outgoing {
                out.reverbSend = 0.7 * ramp(beat, length - 1, length) * max(cutAt(beat, length + 1), 0)
                out.reverbSize = 0.88
                out.gain = cutAt(beat, length + 0.5)
                out.highCutHz = sweepDown(ramp(beat, length - 1, length + 0.5), openHz, 3_000)
            } else {
                out.gain = entry(beat, length, 1)
                out.lowCutHz = sweepDown(ramp(beat, length, length + 2), 300, 0)
            }
        case .dropCut:
            if outgoing {
                out.lowCutHz = sweepUp(ramp(beat, length - 2, length), 20, 650)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.03)
            }
        case .gateFade:
            if outgoing {
                out.gateDivision = 2
                out.gateDepth = smooth(ramp(p, 0, 0.4))
                out.gateDuty = 0.9 - 0.75 * p
                out.gain = fadeOut(ramp(p, 0.6, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0, 0.6))
            }
        case .harmonicGlide:
            if outgoing {
                out.midBand = 1 - 0.4 * ramp(p, 0.3, 0.7)
                out.highCutHz = sweepDown(ramp(p, 0.4, 1), openHz, 8_000)
                out.gain = beat <= swap ? 1 : fadeOut(ramp(beat, swap, length))
            } else {
                out.midBand = 0.5 + 0.5 * ramp(p, 0.3, 0.7)
                out.gain = fadeIn(ramp(beat, 0, swap))
                out.lowCutHz = entryHP(p, 320, 0.8 * swapShare)
            }
        case .breakdownBridge:
            if outgoing {
                out.highCutHz = sweepDown(ramp(p, 0, 0.35), openHz, 480)
                out.resonance = 0.85
                out.reverbSend = 0.3 * ramp(p, 0.2, 0.7)
                out.gain = fadeOut(ramp(p, 0.4, 0.85))
            } else {
                out.highCutHz = sweepUp(ramp(p, 0.6, 1), 480, openHz)
                out.resonance = 0.85 - 0.15 * ramp(p, 0.6, 1)
                out.gain = fadeIn(ramp(p, 0.15, 0.55))
            }
        case .farAway:
            if outgoing {
                out.recede(distance: smooth(ramp(p, 0, 0.8)), side: variation % 2 == 0 ? -1 : 1)
                out.gain *= fadeOut(ramp(p, 0.55, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0, 0.3))
                out.lowCutHz = entryHP(p, 700, 0.5)
            }
        case .dampen:
            if outgoing {
                out.recede(distance: 0.85 * smooth(ramp(p, 0, 0.35)), side: 0, room: 0.6)
                out.gain *= fadeOut(ramp(p, 0.4, 1))
            } else {
                out.gain = fadeIn(ramp(p, 0, 0.3))
                out.lowCutHz = entryHP(p, 500, 0.4)
            }
        case .thunderDrop:
            if outgoing {
                out.lowBand = 1 - ramp(beat, length - 2, length - 1)
                out.echoBeats = 0.75
                out.echoSend = 0.7 * ramp(beat, length - 2, length - 0.5) * max(cutAt(beat, length + 0.01), 0)
                out.echoFeedback = 0.55
                out.reverbSend = 0.45 * ramp(beat, length - 2, length) * max(cutAt(beat, length + 0.01), 0)
                out.gain = cutAt(beat, length)
            } else {
                out.gain = entry(beat, length, 0.03)
                out.lowBand = 1 + 0.25 * (1 - ramp(beat, length, length + 1))
            }
        }

        if !entersAtEnd {
            let handed = ramp(beat, swap - 0.5, swap)
            out.bassCut = outgoing ? handed : 1 - handed
        }
        if outgoing {
            let feed = cutAt(beat, length + 1)
            out.echoSend *= feed
            out.reverbSend *= feed
            out.noiseLevel *= feed
        } else if beat < 0 {
            out.gain = 0
            out.echoSend = 0
            out.reverbSend = 0
            out.noiseLevel = 0
        }
        return out
    }

    func yieldVocals(role: CrossmixRole, beat: Float, length: Float, swap: Float, amount: Float, into out: inout CrossmixFxParams) {
        let a = min(max(amount, 0), 1)
        guard a > 0 else { return }
        let p = min(max(beat / max(length, 1e-4), 0), 1)
        if role == .outgoing {
            out.highCutHz = min(out.highCutHz, CrossmixCurve.sweep(a * CrossmixCurve.smooth(CrossmixCurve.ramp(p, 0.05, 0.5)), from: CrossmixFxParams.openHz, to: 1_600))
            out.gain *= 1 - 0.25 * a * CrossmixCurve.smooth(CrossmixCurve.ramp(p, 0.1, 0.6))
            out.gain *= 1 - a * CrossmixCurve.smooth(CrossmixCurve.ramp(beat, swap, swap + (length - swap) * 0.5))
        } else if beat >= 0 {
            let openBy = min(max(swap / max(length, 1e-4), 0.1), 1)
            let top = 700 + 1_700 * a
            out.lowCutHz = max(out.lowCutHz, CrossmixCurve.sweep(CrossmixCurve.ramp(p, openBy * (0.3 + 0.4 * a), openBy), from: top, to: 0))
        }
    }
}

enum CrossmixCurve {
    static func ramp(_ x: Float, _ a: Float, _ b: Float) -> Float {
        if b <= a { return x >= b ? 1 : 0 }
        return min(max((x - a) / (b - a), 0), 1)
    }

    static func smooth(_ x: Float) -> Float { x * x * (3 - 2 * x) }

    static func fadeOut(_ x: Float) -> Float { cos(min(max(x, 0), 1) * Float.pi / 2) }

    static func fadeIn(_ x: Float) -> Float { sin(min(max(x, 0), 1) * Float.pi / 2) }

    static func cutAt(_ beat: Float, _ at: Float) -> Float { 1 - ramp(beat, at - 0.0625, at) }

    static func entry(_ beat: Float, _ at: Float, _ overBeats: Float) -> Float { fadeIn(ramp(beat, at, at + overBeats)) }

    static func entryHighPass(_ p: Float, _ topHz: Float, _ openBy: Float) -> Float {
        let remaining = 1 - ramp(p, 0, openBy)
        if remaining <= 0 { return 0 }
        return 20 * pow(topHz / 20, pow(remaining, 0.35))
    }

    static func sweep(_ t: Float, from: Float, to: Float) -> Float {
        if t <= 0 { return from }
        if t >= 1 { return to }
        let a = max(from, 20)
        let b = max(to, 20)
        let value = a * pow(b / a, t)
        return (to <= 0 && t >= 0.98) ? 0 : value
    }
}
