import Foundation

/// Real-time stereo DJ transition DSP executing CrossmixFxParams inside StreamTap's audio callback.
/// Pre-allocates all delay lines in init so `run(...)` performs zero heap allocations.
final class CrossmixDSP: @unchecked Sendable {
    private let rate: Float
    private var params: CrossmixFxParams?

    // Deck capture ring buffer (4 s) for SpinBack, TapeStop, and Loop Roll.
    private let deckCap: Int
    private var deckL: [Float]
    private var deckR: [Float]
    private var deckWrite = 0
    private var deckMode: CrossmixFxParams.Deck = .live
    private var deckReadPos: Double = 0
    private var deckLoopStart = 0
    private var deckLoopLen = 1
    private var deckLastMark: Float = -1

    // Echo delay line (2.5 s) with one-pole tone filter.
    private let echoCap: Int
    private var echoL: [Float]
    private var echoR: [Float]
    private var echoPos = 0
    private var echoFiltL: Float = 0
    private var echoFiltR: Float = 0
    private var echoEnergy: Float = 0

    // Lightweight 4-comb + 2-allpass Schroeder stereo reverb.
    private var combBufL: [[Float]]
    private var combBufR: [[Float]]
    private var combPosL: [Int]
    private var combPosR: [Int]
    private var combFiltL: [Float]
    private var combFiltR: [Float]
    private var apBufL: [[Float]]
    private var apBufR: [[Float]]
    private var apPosL: [Int]
    private var apPosR: [Int]
    private var reverbEnergy: Float = 0

    // Flanger delay line (20 ms).
    private let flangerCap: Int
    private var flangerL: [Float]
    private var flangerR: [Float]
    private var flangerPos = 0
    private var flangerPhase: Float = 0

    // State-variable filters (low-cut, high-cut, 2-stage steep bass-cut, low/high EQ crossover, noise bandpass).
    private var hp1L = SVF(), hp1R = SVF()
    private var lp1L = SVF(), lp1R = SVF()
    private var bass1L = SVF(), bass1R = SVF(), bass2L = SVF(), bass2R = SVF()
    private var eqLowL = OnePole(), eqLowR = OnePole()
    private var eqHighL = OnePole(), eqHighR = OnePole()
    private var noiseFilter = SVF()

    // Bit/rate crusher + noise RNG + smooth gain.
    private var crushHoldL: Float = 0
    private var crushHoldR: Float = 0
    private var crushCount: Float = 0
    private var rngState: UInt32 = 0x243F_6A88
    private var smoothGain: Float = 1

    init(rate: Float) {
        let sr = max(rate, 8_000)
        self.rate = sr
        self.deckCap = max(Int(sr * 4.0), 4_096)
        self.deckL = [Float](repeating: 0, count: deckCap)
        self.deckR = [Float](repeating: 0, count: deckCap)

        self.echoCap = max(Int(sr * 2.5), 4_096)
        self.echoL = [Float](repeating: 0, count: echoCap)
        self.echoR = [Float](repeating: 0, count: echoCap)

        let scale = sr / 44_100.0
        let combLens = [1116, 1188, 1277, 1356].map { max(Int(Float($0) * scale), 64) }
        let apLens = [556, 441].map { max(Int(Float($0) * scale), 32) }
        self.combBufL = combLens.map { [Float](repeating: 0, count: $0) }
        self.combBufR = combLens.map { [Float](repeating: 0, count: $0 + 23) }
        self.combPosL = [Int](repeating: 0, count: combLens.count)
        self.combPosR = [Int](repeating: 0, count: combLens.count)
        self.combFiltL = [Float](repeating: 0, count: combLens.count)
        self.combFiltR = [Float](repeating: 0, count: combLens.count)
        self.apBufL = apLens.map { [Float](repeating: 0, count: $0) }
        self.apBufR = apLens.map { [Float](repeating: 0, count: $0 + 13) }
        self.apPosL = [Int](repeating: 0, count: apLens.count)
        self.apPosR = [Int](repeating: 0, count: apLens.count)

        self.flangerCap = max(Int(sr * 0.02), 64)
        self.flangerL = [Float](repeating: 0, count: flangerCap)
        self.flangerR = [Float](repeating: 0, count: flangerCap)
    }

    func set(_ newParams: CrossmixFxParams?) {
        params = newParams
        if newParams == nil {
            deckMode = .live
            deckLastMark = -1
            smoothGain = 1
        }
    }

    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int, step: Int) {
        guard let p = params else {
            // Fast bypass when inactive and tails have settled.
            guard echoEnergy > 1e-5 || reverbEnergy > 1e-5 else { return }
            drainTails(left, right, count: count, step: step)
            return
        }

        let beatSec = max(p.beatMs / 1_000.0, 0.15)
        let samplesPerBeat = beatSec * rate
        let echoDelaySamples = min(max(Int((p.echoBeats * samplesPerBeat).rounded()), 1), echoCap - 1)
        let echoFb = min(max(p.echoFeedback, 0), 0.92)
        let echoAlpha = min(max(0.08 + 0.85 * p.echoTone, 0.05), 0.98)

        let revFeedback = p.reverbFreeze > 0.01
            ? min(0.84 + 0.15 * p.reverbFreeze, 0.995)
            : min(max(0.55 + 0.38 * p.reverbSize, 0.5), 0.95)
        let revDamp: Float = p.reverbFreeze > 0.01 ? 0.08 : 0.28

        let flangerInc = (2 * Float.pi * p.flangerRateHz) / rate
        let useHP = p.lowCutHz > 22
        let useLP = p.highCutHz < CrossmixFxParams.openHz - 50
        let useBassCut = p.bassCut > 0.005
        let useEQ = abs(p.lowBand - 1) > 0.005 || abs(p.midBand - 1) > 0.005 || abs(p.highBand - 1) > 0.005
        let hpC = useHP ? SVF.coeffs(hz: min(p.lowCutHz, rate * 0.42), q: max(p.resonance, 0.5), rate: rate) : SVF.identity
        let lpC = useLP ? SVF.coeffs(hz: min(max(p.highCutHz, 60), rate * 0.45), q: max(p.resonance, 0.5), rate: rate) : SVF.identity
        let bassC = useBassCut ? SVF.coeffs(hz: 200, q: 0.707, rate: rate) : SVF.identity
        let noiseC = p.noiseLevel > 0.001 ? SVF.coeffs(hz: min(max(p.noiseHz, 80), rate * 0.42), q: 1.8, rate: rate) : SVF.identity
        let eqLowCoeff = OnePole.coeff(hz: 250, rate: rate)
        let eqHighCoeff = OnePole.coeff(hz: 3_200, rate: rate)

        // Update deck mode state transitions.
        if p.deck != deckMode {
            deckMode = p.deck
            deckReadPos = Double(deckWrite)
            if p.deck == .loop {
                deckLoopLen = max(min(Int(p.deckAmount * samplesPerBeat), deckCap - 1), 64)
                deckLoopStart = (deckWrite - deckLoopLen + deckCap) % deckCap
                deckReadPos = 0
                deckLastMark = p.deckMark
            }
        } else if p.deck == .loop && p.deckMark != deckLastMark {
            deckLoopLen = max(min(Int(p.deckAmount * samplesPerBeat), deckCap - 1), 64)
            deckLoopStart = (deckWrite - deckLoopLen + deckCap) % deckCap
            deckReadPos = 0
            deckLastMark = p.deckMark
        }

        // Compute effective pan including spatial orbit rotation.
        var panVal = p.pan
        if p.orbit > 0.005 {
            let orbitAngle = 2 * Float.pi * (p.beat / max(p.orbitBeats, 1))
            panVal = min(max(panVal + sin(orbitAngle) * p.orbit * 0.85, -1), 1)
        }
        let panRad = (panVal + 1) * 0.25 * Float.pi
        let panL = cos(panRad) * 1.4142135
        let panR = sin(panRad) * 1.4142135

        var maxEcho: Float = 0
        var maxRev: Float = 0

        for i in 0..<count {
            let idx = i * step
            var l = left[idx]
            var r = right[idx]
            if !l.isFinite { l = 0 }
            if !r.isFinite { r = 0 }

            // Always feed live capture ring so SpinBack/TapeStop/Loop have fresh audio.
            deckL[deckWrite] = l
            deckR[deckWrite] = r

            switch p.deck {
            case .live:
                break
            case .spinBack:
                let speed = 1.0 + Double(p.deckAmount) * 4.5
                deckReadPos -= speed
                while deckReadPos < 0 { deckReadPos += Double(deckCap) }
                let (sl, srSample) = readDeckInterpolated(deckReadPos)
                l = sl; r = srSample
            case .tapeStop:
                let speed = max(0.0, 1.0 - Double(p.deckAmount) * 1.15)
                deckReadPos += speed
                while deckReadPos >= Double(deckCap) { deckReadPos -= Double(deckCap) }
                let (sl, srSample) = readDeckInterpolated(deckReadPos)
                let fade = Float(min(speed * 6.0, 1.0))
                l = sl * fade; r = srSample * fade
            case .loop:
                let pos = (Double(deckLoopStart) + deckReadPos).truncatingRemainder(dividingBy: Double(deckCap))
                let (sl, srSample) = readDeckInterpolated(pos)
                deckReadPos += 1.0
                if deckReadPos >= Double(deckLoopLen) { deckReadPos -= Double(deckLoopLen) }
                l = sl; r = srSample
            }
            deckWrite = (deckWrite + 1) % deckCap

            // Bit/sample-rate crush (Lo-fi melt).
            if p.crush > 0.01 {
                let decimate = 1.0 + p.crush * 14.0
                crushCount += 1
                if crushCount >= decimate {
                    crushCount -= decimate
                    let levels = max(4.0, pow(2.0, 12.0 - p.crush * 8.0))
                    crushHoldL = (l * levels).rounded() / levels
                    crushHoldR = (r * levels).rounded() / levels
                }
                let wet = min(p.crush, 1)
                l = l * (1 - wet) + crushHoldL * wet
                r = r * (1 - wet) + crushHoldR * wet
            }

            // Flanger / phaser glide.
            if p.flangerMix > 0.005 {
                flangerL[flangerPos] = l
                flangerR[flangerPos] = r
                let delay = (0.5 + 0.5 * sin(flangerPhase)) * Float(flangerCap - 4) + 2
                flangerPhase += flangerInc
                if flangerPhase > 2 * Float.pi { flangerPhase -= 2 * Float.pi }
                let dInt = Int(delay)
                let frac = delay - Float(dInt)
                let p0 = (flangerPos - dInt + flangerCap) % flangerCap
                let p1 = (p0 - 1 + flangerCap) % flangerCap
                let fl = flangerL[p0] * (1 - frac) + flangerL[p1] * frac
                let fr = flangerR[p0] * (1 - frac) + flangerR[p1] * frac
                l = l * (1 - p.flangerMix * 0.5) + fl * (p.flangerMix * 0.5)
                r = r * (1 - p.flangerMix * 0.5) + fr * (p.flangerMix * 0.5)
                flangerPos = (flangerPos + 1) % flangerCap
            }

            // Filters (HP, LP, steep Bass Cut).
            if useHP {
                l = hp1L.process(l, coeffs: hpC).hp
                r = hp1R.process(r, coeffs: hpC).hp
            }
            if useLP {
                l = lp1L.process(l, coeffs: lpC).lp
                r = lp1R.process(r, coeffs: lpC).lp
            }
            if useBassCut {
                let cutL = bass2L.process(bass1L.process(l, coeffs: bassC).hp, coeffs: bassC).hp
                let cutR = bass2R.process(bass1R.process(r, coeffs: bassC).hp, coeffs: bassC).hp
                l = l * (1 - p.bassCut) + cutL * p.bassCut
                r = r * (1 - p.bassCut) + cutR * p.bassCut
            }

            // 3-band shelf EQ.
            if useEQ {
                let lowL = eqLowL.lp(l, coeff: eqLowCoeff)
                let lowR = eqLowR.lp(r, coeff: eqLowCoeff)
                let highL = l - eqHighL.lp(l, coeff: eqHighCoeff)
                let highR = r - eqHighR.lp(r, coeff: eqHighCoeff)
                let midL = l - lowL - highL
                let midR = r - lowR - highR
                l = lowL * p.lowBand + midL * p.midBand + highL * p.highBand
                r = lowR * p.lowBand + midR * p.midBand + highR * p.highBand
            }

            // Mid/side width & vocal/side carve.
            var mid = (l + r) * 0.5
            var side = (l - r) * 0.5
            if p.vocalCenterCut > 0.005 { mid *= (1 - 0.7 * p.vocalCenterCut) }
            if p.sideCut > 0.005 { side *= (1 - 0.8 * p.sideCut) }
            side *= p.width
            l = (mid + side) * panL
            r = (mid - side) * panR

            // Beat-synced stutter gate.
            if p.gateDepth > 0.005 {
                let curBeat = p.beat + Float(i) / max(samplesPerBeat, 1)
                let phase = (curBeat * p.gateDivision).truncatingRemainder(dividingBy: 1.0)
                let normPhase = phase < 0 ? phase + 1 : phase
                let open: Float = normPhase < p.gateDuty ? 1.0 : (1.0 - p.gateDepth)
                l *= open
                r *= open
            }

            // Echo send + return (tails keep ringing even after dry gain reaches 0).
            let echoRead = (echoPos - echoDelaySamples + echoCap) % echoCap
            let tapL = echoL[echoRead]
            let tapR = echoR[echoRead]
            echoFiltL += echoAlpha * (tapL - echoFiltL)
            echoFiltR += echoAlpha * (tapR - echoFiltR)
            let sendL = l * p.echoSend
            let sendR = r * p.echoSend
            if p.echoPingPong {
                echoL[echoPos] = sendL + echoFiltR * echoFb
                echoR[echoPos] = sendR + echoFiltL * echoFb
            } else {
                echoL[echoPos] = sendL + echoFiltL * echoFb
                echoR[echoPos] = sendR + echoFiltR * echoFb
            }
            echoPos = (echoPos + 1) % echoCap
            maxEcho = max(maxEcho, max(abs(tapL), abs(tapR)))

            // Reverb send + return.
            let revInL = l * p.reverbSend
            let revInR = r * p.reverbSend
            let (revOutL, revOutR) = processReverb(inL: revInL, inR: revInR, feedback: revFeedback, damp: revDamp)
            maxRev = max(maxRev, max(abs(revOutL), abs(revOutR)))

            // Noise riser / downlifter.
            var noise: Float = 0
            if p.noiseLevel > 0.001 {
                let white = nextNoise()
                noise = noiseFilter.process(white, coeffs: noiseC).bp * p.noiseLevel * 0.45
            }

            // Smooth dry gain so abrupt transitions never click.
            smoothGain += 0.015 * (p.gain - smoothGain)
            let outL = l * smoothGain + tapL * 0.65 + revOutL * 0.45 + noise
            let outR = r * smoothGain + tapR * 0.65 + revOutR * 0.45 + noise

            left[idx] = softClip(outL)
            right[idx] = softClip(outR)
        }

        echoEnergy = max(maxEcho, echoEnergy * 0.92)
        reverbEnergy = max(maxRev, reverbEnergy * 0.92)
    }

    private func drainTails(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int, step: Int) {
        var maxE: Float = 0
        var maxR: Float = 0
        let delay = min(Int(0.35 * rate), echoCap - 1)
        for i in 0..<count {
            let idx = i * step
            let echoRead = (echoPos - delay + echoCap) % echoCap
            let tapL = echoL[echoRead]
            let tapR = echoR[echoRead]
            echoL[echoPos] = tapL * 0.35
            echoR[echoPos] = tapR * 0.35
            echoPos = (echoPos + 1) % echoCap
            maxE = max(maxE, max(abs(tapL), abs(tapR)))

            let (revL, revR) = processReverb(inL: 0, inR: 0, feedback: 0.72, damp: 0.35)
            maxR = max(maxR, max(abs(revL), abs(revR)))

            left[idx] = softClip(left[idx] + tapL * 0.65 + revL * 0.45)
            right[idx] = softClip(right[idx] + tapR * 0.65 + revR * 0.45)
        }
        echoEnergy = maxE
        reverbEnergy = maxR
    }

    private func readDeckInterpolated(_ pos: Double) -> (Float, Float) {
        let p = pos < 0 ? pos + Double(deckCap) : pos
        let i0 = Int(p) % deckCap
        let i1 = (i0 + 1) % deckCap
        let frac = Float(p - floor(p))
        let l = deckL[i0] * (1 - frac) + deckL[i1] * frac
        let r = deckR[i0] * (1 - frac) + deckR[i1] * frac
        return (l, r)
    }

    private func processReverb(inL: Float, inR: Float, feedback: Float, damp: Float) -> (Float, Float) {
        var sumL: Float = 0
        var sumR: Float = 0
        let dampInv = 1 - damp
        for c in 0..<combBufL.count {
            let pL = combPosL[c]
            let pR = combPosR[c]
            let outL = combBufL[c][pL]
            let outR = combBufR[c][pR]
            combFiltL[c] = outL * dampInv + combFiltL[c] * damp
            combFiltR[c] = outR * dampInv + combFiltR[c] * damp
            combBufL[c][pL] = inL + combFiltL[c] * feedback
            combBufR[c][pR] = inR + combFiltR[c] * feedback
            combPosL[c] = (pL + 1) % combBufL[c].count
            combPosR[c] = (pR + 1) % combBufR[c].count
            sumL += outL
            sumR += outR
        }
        var yL = sumL * 0.25
        var yR = sumR * 0.25
        for a in 0..<apBufL.count {
            let pL = apPosL[a]
            let pR = apPosR[a]
            let bL = apBufL[a][pL]
            let bR = apBufR[a][pR]
            apBufL[a][pL] = yL + bL * 0.5
            apBufR[a][pR] = yR + bR * 0.5
            yL = bL - yL * 0.5
            yR = bR - yR * 0.5
            apPosL[a] = (pL + 1) % apBufL[a].count
            apPosR[a] = (pR + 1) % apBufR[a].count
        }
        return (yL, yR)
    }

    @inline(__always)
    private func nextNoise() -> Float {
        var x = rngState
        x ^= x << 13
        x ^= x >> 17
        x ^= x << 5
        rngState = x
        return Float(Int32(bitPattern: x)) / Float(Int32.max)
    }

    @inline(__always)
    private func softClip(_ x: Float) -> Float {
        if !x.isFinite { return 0 }
        if x > 1.2 { return 1.2 + 0.25 * tanh((x - 1.2) * 4) }
        if x < -1.2 { return -1.2 + 0.25 * tanh((x + 1.2) * 4) }
        return x
    }

    private struct SVFCoeffs {
        let g: Float
        let k: Float
        let a1: Float
        let a2: Float
        let a3: Float
    }

    private struct SVF {
        var ic1eq: Float = 0
        var ic2eq: Float = 0

        static let identity = SVFCoeffs(g: 0, k: 1.414, a1: 1, a2: 0, a3: 0)

        static func coeffs(hz: Float, q: Float, rate: Float) -> SVFCoeffs {
            let clampedHz = min(max(hz, 20), rate * 0.45)
            let g = tan(Float.pi * clampedHz / rate)
            let k = 1.0 / max(q, 0.5)
            let a1 = 1.0 / (1.0 + g * (g + k))
            let a2 = g * a1
            let a3 = g * a2
            return SVFCoeffs(g: g, k: k, a1: a1, a2: a2, a3: a3)
        }

        mutating func process(_ v0: Float, coeffs c: SVFCoeffs) -> (lp: Float, bp: Float, hp: Float) {
            let v3 = v0 - ic2eq
            let v1 = c.a1 * ic1eq + c.a2 * v3
            let v2 = ic2eq + c.a2 * ic1eq + c.a3 * v3
            ic1eq = 2 * v1 - ic1eq
            ic2eq = 2 * v2 - ic2eq
            let hp = v0 - c.k * v1 - v2
            return (v2, v1, hp)
        }
    }

    private struct OnePole {
        var z: Float = 0

        static func coeff(hz: Float, rate: Float) -> Float {
            1.0 - exp(-2 * Float.pi * hz / rate)
        }

        mutating func lp(_ x: Float, coeff: Float) -> Float {
            z += coeff * (x - z)
            return z
        }
    }
}
