import Foundation

/// CrossMix overlap duration preference. Source: constants/PreferenceKeys.kt.
enum CrossmixLength: String, CaseIterable, Sendable {
    case short = "Short"
    case medium = "Medium"
    case long = "Long"

    var scale: Float {
        switch self {
        case .short: 0.6
        case .medium: 1.0
        case .long: 1.5
        }
    }
}

/// How far the slower song may be sped up to lock beats. Source: constants/PreferenceKeys.kt.
enum CrossmixTempoMatch: String, CaseIterable, Sendable {
    case off = "Off"
    case gentle = "Gentle"
    case full = "Full"

    var maxSpeedUp: Float {
        switch self {
        case .off: 0.006
        case .gentle: 0.04
        case .full: 0.10
        }
    }
}

/// User CrossMix settings read by the planner. Source: crossmix/CrossmixSettings.kt.
struct CrossmixSettings: Equatable, Sendable {
    var length: CrossmixLength = .medium
    var tempoMatch: CrossmixTempoMatch = .full
    var style: CrossmixStyle? = nil
    var stunts: Bool = true
    var alwaysMix: Bool = true
    var stretches: Bool = true

    static let `default` = CrossmixSettings()

    static func stored() -> CrossmixSettings {
        let len = CrossmixLength(rawValue: Pref.crossmixLength.text) ?? .medium
        let tempo = CrossmixTempoMatch(rawValue: Pref.crossmixTempo.text) ?? .full
        let styleName = Pref.crossmixStyle.text
        let style = (styleName.isEmpty || styleName == "Auto" || styleName == "Let Mochy choose") ? nil : CrossmixStyle(rawValue: styleName)
        return CrossmixSettings(
            length: len,
            tempoMatch: tempo,
            style: style,
            stunts: Pref.crossmixStunts.on,
            alwaysMix: Pref.crossmixAlwaysMix.on,
            stretches: true
        )
    }
}

/// One planned hand-over between two songs on a beat clock. Source: crossmix/CrossmixPlanner.kt.
struct CrossmixPlan: Equatable, Sendable {
    let style: CrossmixStyle
    let variation: Int
    let lengthBeats: Int
    let swapBeat: Int
    let outStartMs: Int64
    let outBeatMs: Double
    let inCueMs: Int64
    let inMediaPerBeat: Double
    let inSpeed: Float
    let outSpeed: Float
    let beatMatched: Bool
    let inStartBeat: Float
    let yieldAmount: Float

    var effectiveLengthBeats: Float { Float(lengthBeats) }
    var effectiveSwapBeat: Float { Float(swapBeat) }
    var effectiveTailBeats: Int { style.tailBeats }

    func inMediaAt(_ beat: Float) -> Double {
        Double(inCueMs) + Double(beat - effectiveSwapBeat) * inMediaPerBeat
    }

    var inStartMs: Int64 { max(Int64(inMediaAt(inStartBeat)), 0) }

    func outMediaAt(_ beat: Float) -> Double {
        Double(outStartMs) + Double(beat) * outBeatMs
    }

    var outReleaseMs: Int64 { Int64(outMediaAt(effectiveLengthBeats + Float(effectiveTailBeats) + 1)) }

    var inSettledBeat: Float { effectiveLengthBeats + 8 }

    func withMaxPreRollBeats(_ maxPreRollBeats: Float) -> CrossmixPlan {
        let clamped = max(inStartBeat, -max(maxPreRollBeats, 0))
        guard clamped != inStartBeat else { return self }
        return CrossmixPlan(
            style: style, variation: variation, lengthBeats: lengthBeats, swapBeat: swapBeat,
            outStartMs: outStartMs, outBeatMs: outBeatMs, inCueMs: inCueMs, inMediaPerBeat: inMediaPerBeat,
            inSpeed: inSpeed, outSpeed: outSpeed, beatMatched: beatMatched, inStartBeat: clamped, yieldAmount: yieldAmount
        )
    }
}

struct CrossmixTrackInput: Sendable {
    let mediaId: String
    let durationMs: Int64
    let analysis: TrackAnalysis?
    let lyrics: String?
}

/// Deterministic DJ transition planner matching Mochy's CrossmixPlanner.kt.
enum CrossmixPlanner {
    static let maxLeadMs: Int64 = 30_000
    static let maxEntryMs: Int64 = 120_000

    private static let clashPerBeat: Float = 0.35
    private static let yieldCost: Float = 0.3
    private static let maxOverlapMs = 16_000.0
    private static let maxCalmOverlapMs = 24_000.0
    private static let maxUnmatchedOverlapMs = 8_500.0
    private static let minOverlapMs = 3_500.0
    private static let minFastOverlapMs = 6_000.0
    private static let maxSkippedMusicS: Float = 12
    private static let sharpEnergyChange: Float = 0.3
    private static let calmEnergy: Float = 0.45
    private static let gestureBonus: Float = 0.3
    private static let alwaysMixMinOverlapMs = 6_000.0
    private static let noStretchSpeedUp: Float = 0.0029
    private static let unmatchedGestures: [CrossmixStyle] = [.filterSweep, .silkBlend, .echoOut]

    private struct Tempo { let factor: Float; let inBeatMs: Double }
    private struct Match { let inBeatMs: Double; let inSpeed: Float; let outSpeed: Float }
    private struct Exit { let swapMs: Int64; let grid: LocalGrid; let steady: Bool }
    private struct Landing { let timeMs: Int64; let score: Float }
    private struct Line { let start: Int64; let end: Int64 }
    private struct Clash { let beats: Float; let sharedShare: Float }
    private struct Candidate { let plan: CrossmixPlan; let score: Float }

    private struct Voice {
        let lines: [Line]
        let curve: [Float]?

        func at(_ ms: Double) -> Float {
            if !lines.isEmpty {
                return lines.contains(where: { ms >= Double($0.start - 200) && ms <= Double($0.end) }) ? 1 : 0
            }
            guard let curve, !curve.isEmpty else { return 0.35 }
            let sec = Int(ms / 1_000.0)
            return (sec >= 0 && sec < curve.count) ? curve[sec] * 0.85 : 0
        }

        func average(fromMs: Double, toMs: Double) -> Float {
            if toMs <= fromMs { return at(fromMs) }
            var sum: Float = 0
            var count = 0
            var t = fromMs
            while t <= toMs { sum += at(t); count += 1; t += 500.0 }
            return sum / Float(max(count, 1))
        }
    }

    static func plan(outgoing: CrossmixTrackInput, incoming: CrossmixTrackInput, settings: CrossmixSettings = .default) -> CrossmixPlan {
        let out = outgoing.analysis
        let inc = incoming.analysis
        let natEnd = naturalEnd(outgoing)
        let windowStart = max(outgoing.durationMs - maxLeadMs, 0)

        func noPlan() -> CrossmixPlan {
            let cap = min(Double(max(natEnd, 1)), maxUnmatchedOverlapMs * Double(settings.length.scale))
            return settings.alwaysMix
                ? forcedBlend(outgoing: outgoing, incoming: incoming, naturalEnd: natEnd, out: out, capMs: cap)
                : smoothFade(outgoing: outgoing, incoming: incoming, naturalEnd: natEnd, fadeMs: Int64(cap))
        }

        guard let out, out.isBeatReliable, let outGrid = endGrid(out, fromMs: windowStart, toMs: natEnd) else {
            return noPlan()
        }

        let maxSpeedUp = settings.stretches ? settings.tempoMatch.maxSpeedUp : noStretchSpeedUp
        let tempo = tempoFactor(out: out, inc: inc, maxSpeedUp: maxSpeedUp)
        let keyDistance: Int? = (out.keyConfidence > 0.3 && (inc?.keyConfidence ?? 0) > 0.3)
            ? Harmony.camelotDistance(out.key, inc?.key) : nil
        let keyClash = (keyDistance ?? 0) >= 3
        let outLines = parseLines(outgoing.lyrics)
        let inLines = parseLines(incoming.lyrics)
        let bars = out.barStartsMs()
        let exits = exitPoints(out: out, bars: bars, grid: outGrid, fromMs: windowStart, toMs: natEnd)
        let outVoice = Voice(lines: outLines, curve: out.vocal)
        let inVoice = Voice(lines: inLines, curve: inc?.vocal)
        let vocalPair = outVoice.average(fromMs: Double(windowStart), toMs: Double(natEnd)) * inVoice.average(fromMs: 0, toMs: 60_000)
        let calmMatch = tempo != nil && max(out.vibe.energy, inc?.vibe.energy ?? 0.5) < calmEnergy
        let latestLanding = incoming.durationMs > 0 ? min(maxEntryMs, incoming.durationMs / 4) : maxEntryMs
        let gesture = pairGesture(out: out, inc: inc)
        let variation = (60_000.0 / outGrid.periodMs >= 118.0) ? 1 : 0

        var candidates: [Candidate] = []

        func consider(_ style: CrossmixStyle, picked: Bool) {
            if style.needsBeatMatch && tempo == nil { return }
            if settings.alwaysMix && !picked && !style.blendsBoth { return }
            var fit = styleFit(style: style, out: out, inc: inc, beatMatchable: tempo != nil, keyDistance: keyDistance, outLines: outLines, naturalEnd: natEnd, vocalPair: vocalPair)
            if picked { fit = max(fit, 0) } else if fit <= -5 { return }
            let bonus: Float = (tempo == nil && style == gesture) ? gestureBonus : 0
            let locked = tempo != nil && (style.needsBeatMatch || !style.entersAtEnd)

            for length in style.lengths {
                if !style.entersAtEnd && !overlapFits(length: length, lengthMs: Double(length) * outGrid.periodMs, matched: tempo != nil, calmMatch: calmMatch, settings: settings) { continue }
                let swap = style.swapAt(length)
                for exit in exits {
                    let period = exit.grid.periodMs
                    let start = exit.swapMs - Int64(Double(swap) * period)
                    let end = start + Int64(Double(length) * period)
                    if start < windowStart || end > natEnd - 150 { continue }
                    guard let eScore = exitScore(out: out, bars: bars, grid: exit.grid, swapMs: exit.swapMs, endMs: end, naturalEnd: natEnd, lines: outLines, style: style) else { continue }
                    guard let landing = pickLanding(style: style, out: out, inc: inc, swapMs: exit.swapMs, swapBeat: swap, outBeatMs: period, tempo: tempo, locked: locked, outVoice: outVoice, inVoice: inVoice, latestMs: latestLanding) else { continue }
                    let match: Match? = (locked && exit.steady && inc != nil && tempo != nil)
                        ? beatMatch(inc: inc!, landingMs: landing.timeMs, tempo: tempo!, outBeatMs: period, maxSpeedUp: maxSpeedUp) : nil
                    if style.needsBeatMatch && match == nil { continue }
                    if !style.entersAtEnd && !overlapFits(length: length, lengthMs: Double(length) * period, matched: match != nil, calmMatch: calmMatch, settings: settings) { continue }
                    let inBeat = match?.inBeatMs ?? period
                    let heardFrom: Float = style.entersAtEnd ? Float(length) : 0
                    let heardMs = Double(landing.timeMs) + Double(heardFrom - Float(swap)) * inBeat
                    if heardMs < -1.0 { continue }
                    let preRoll = max(min(Float(4), Float(heardMs / inBeat)), 0)
                    let basePlan = CrossmixPlan(
                        style: style, variation: variation, lengthBeats: length, swapBeat: swap,
                        outStartMs: start, outBeatMs: period, inCueMs: landing.timeMs, inMediaPerBeat: inBeat,
                        inSpeed: match?.inSpeed ?? 1, outSpeed: match?.outSpeed ?? 1, beatMatched: match != nil,
                        inStartBeat: heardFrom - preRoll, yieldAmount: 0
                    )
                    let lFit = lengthFit(style: style, length: length, out: out, inc: inc, keyClash: keyClash)
                    var chosen = basePlan
                    let found = vocalClash(basePlan, outVoice: outVoice, inVoice: inVoice)
                    var clash = found.beats * clashPerBeat
                    if clash > 0.08 && !style.entersAtEnd && style != .farAway && style != .dampen {
                        let yAmt = min(max(found.sharedShare / 0.5, 0.35), 1)
                        let yielding = CrossmixPlan(
                            style: basePlan.style, variation: basePlan.variation, lengthBeats: basePlan.lengthBeats,
                            swapBeat: basePlan.swapBeat, outStartMs: basePlan.outStartMs, outBeatMs: basePlan.outBeatMs,
                            inCueMs: basePlan.inCueMs, inMediaPerBeat: basePlan.inMediaPerBeat, inSpeed: basePlan.inSpeed,
                            outSpeed: basePlan.outSpeed, beatMatched: basePlan.beatMatched, inStartBeat: basePlan.inStartBeat,
                            yieldAmount: yAmt
                        )
                        let yieldClash = vocalClash(yielding, outVoice: outVoice, inVoice: inVoice).beats * clashPerBeat + yieldCost
                        if yieldClash < clash {
                            chosen = yielding
                            clash = yieldClash
                        }
                    }
                    candidates.append(Candidate(plan: chosen, score: fit + bonus + eScore + landing.score + lFit - clash))
                }
            }
        }

        if let picked = settings.style { consider(picked, picked: true) }
        if candidates.isEmpty {
            for style in CrossmixStyle.allCases {
                if style.use == .flavour { continue }
                if !settings.stunts && style.use != .everyday { continue }
                consider(style, picked: false)
            }
        }

        guard let best = candidates.max(by: { a, b in
            if a.score != b.score { return a.score < b.score }
            if a.plan.lengthBeats != b.plan.lengthBeats { return a.plan.lengthBeats < b.plan.lengthBeats }
            if a.plan.style.ordinal != b.plan.style.ordinal { return a.plan.style.ordinal > b.plan.style.ordinal }
            return a.plan.outStartMs < b.plan.outStartMs
        }) else {
            return noPlan()
        }
        return best.plan
    }

    static func continuity(out: TrackAnalysis, inc: TrackAnalysis?, beatMatchable: Bool, keyDistance: Int?) -> Float {
        guard let inc, beatMatchable else { return 0 }
        let energy = 1 - min(max(abs(inc.vibe.energy - out.vibe.energy) / 0.35, 0), 1)
        let groove = min(max(min(out.vibe.danceability, inc.vibe.danceability), 0), 1)
        let key: Float = switch keyDistance {
        case nil: 0.6
        case let d? where d <= 1: 1.0
        case 2: 0.5
        default: 0.0
        }
        let bass = 1 - min(max(abs(inc.vibe.bassWeight - out.vibe.bassWeight), 0), 1)
        return min(max(energy * 0.35 + groove * 0.3 + key * 0.25 + bass * 0.1, 0), 1)
    }

    private static func clarity(_ p: CrossmixFxParams) -> Float {
        let words = min(max(log(max(p.highCutHz, 1) / 400) / log(Float(3_500.0 / 400.0)), 0), 1)
        let body = 1 - min(max(log(max(p.lowCutHz, 20) / 900) / log(Float(3_200.0 / 900.0)), 0), 1)
        return max(p.gain * min(max(p.midBand, 0), 1.2) * words * body * (1 - 0.5 * p.gateDepth), 0)
    }

    private static func vocalClash(_ plan: CrossmixPlan, outVoice: Voice, inVoice: Voice) -> Clash {
        let style = plan.style
        let length = Float(plan.lengthBeats)
        let swap = Float(plan.swapBeat)
        let last = length + Float(style.tailBeats)
        var clash: Float = 0
        var shared = 0
        var beat: Float = 0
        while beat <= last {
            var a = style.evaluate(role: .outgoing, beat: beat, length: length, swap: swap, variation: plan.variation)
            var b = style.evaluate(role: .incoming, beat: beat, length: length, swap: swap, variation: plan.variation)
            if plan.yieldAmount > 0 {
                style.yieldVocals(role: .outgoing, beat: beat, length: length, swap: swap, amount: plan.yieldAmount, into: &a)
                style.yieldVocals(role: .incoming, beat: beat, length: length, swap: swap, amount: plan.yieldAmount, into: &b)
            }
            let outSings = outVoice.at(plan.outMediaAt(beat))
            let inSings = inVoice.at(plan.inMediaAt(beat))
            if beat < length && outSings > 0.5 && inSings > 0.5 { shared += 1 }
            let both = clarity(a) * clarity(b)
            if both > 0.02 { clash += both * outSings * inSings }
            beat += 1
        }
        return Clash(beats: clash, sharedShare: Float(shared) / max(length, 1))
    }

    private static func tempoFactor(out: TrackAnalysis, inc: TrackAnalysis?, maxSpeedUp: Float) -> Tempo? {
        guard let inc, inc.isBeatReliable, let outBpm = out.bpm, let inBpm = inc.bpm else { return nil }
        for factor: Float in [1, 2, 0.5] {
            let ratio = outBpm / (inBpm * factor)
            if ratio >= 1 / (1 + maxSpeedUp) && ratio <= (1 + maxSpeedUp) {
                return Tempo(factor: factor, inBeatMs: 60_000.0 / Double(inBpm * factor))
            }
        }
        return nil
    }

    private static func beatMatch(inc: TrackAnalysis, landingMs: Int64, tempo: Tempo, outBeatMs: Double, maxSpeedUp: Float) -> Match? {
        guard let local = inc.lockableGrid(landingMs)?.periodMs else { return nil }
        let inBeat = local / Double(tempo.factor)
        let ratio = Float(inBeat / outBeatMs)
        if abs(ratio - 1) < 0.003 { return Match(inBeatMs: inBeat, inSpeed: 1, outSpeed: 1) }
        if ratio > 1 { return ratio - 1 > maxSpeedUp ? nil : Match(inBeatMs: inBeat, inSpeed: ratio, outSpeed: 1) }
        let outUp = 1 / ratio
        return outUp - 1 > maxSpeedUp ? nil : Match(inBeatMs: inBeat, inSpeed: 1, outSpeed: outUp)
    }

    private static func pairGesture(out: TrackAnalysis, inc: TrackAnalysis?) -> CrossmixStyle {
        var hash: Int64 = 17
        hash = hash &* 31 &+ Int64(((out.bpm ?? 0) * 10).rounded())
        hash = hash &* 31 &+ Int64(((inc?.bpm ?? 0) * 10).rounded())
        for b in (out.key ?? "").utf8 { hash = hash &* 31 &+ Int64(b) }
        for b in (inc?.key ?? "").utf8 { hash = hash &* 31 &+ Int64(b) }
        return unmatchedGestures[floorMod(Int(truncatingIfNeeded: hash), unmatchedGestures.count)]
    }

    private static func styleFit(
        style: CrossmixStyle, out: TrackAnalysis, inc: TrackAnalysis?,
        beatMatchable: Bool, keyDistance: Int?, outLines: [Line], naturalEnd: Int64, vocalPair: Float
    ) -> Float {
        let outEnergy = out.energyAround(naturalEnd - 10_000, windowMs: 16_000)
        let inEnergy = inc?.vibe.energy ?? 0.5
        let delta = inEnergy - out.vibe.energy
        if style.use == .lift && delta < sharpEnergyChange { return -10 }
        if style.use == .fall && -delta < sharpEnergyChange { return -10 }
        let dance = min(out.vibe.danceability, inc?.vibe.danceability ?? 0.4)
        let calm = 1 - max(out.vibe.energy, inEnergy)
        let clash = (keyDistance ?? 0) >= 3
        let harmonic = keyDistance != nil && (keyDistance ?? 9) <= 1
        let vocalsNearEnd = outLines.contains { $0.end > naturalEnd - 8_000 }
        let outro = outEnergy < 0.45
        let overlaps = !style.entersAtEnd
        let continuous = continuity(out: out, inc: inc, beatMatchable: beatMatchable, keyDistance: keyDistance)

        var score: Float = switch style {
        case .silkBlend: 0.55 + dance * 0.3 + calm * 0.2 + (!beatMatchable ? 0.25 : 0)
        case .bassSwap: 0.4 + dance * 1.4 + out.vibe.bassWeight * 0.4
        case .filterSweep: 0.5 + dance * 0.2 + (!beatMatchable ? 0.3 : 0) + (clash ? 0.3 : 0)
        case .echoOut: 0.38 + (!beatMatchable ? 0.3 : 0) + max(0, -delta) * 0.4 + (vocalsNearEnd ? 0.15 : 0)
        case .vocalHandoff: 0.1 + (vocalsNearEnd ? 0.9 : -0.6) + (!beatMatchable ? 0.3 : 0)
        case .dropCut: 0.1 + dance * 0.9 + inEnergy * 0.5 + max(0, delta) * 0.4
        case .harmonicGlide: 0.2 + (harmonic ? 1.1 : -0.8) + dance * 0.3
        case .farAway: 0.05 + vocalPair * 1.5 + calm * 0.5 + (1 - dance) * 0.2
        case .dampen: 0.05 + vocalPair * 1.4 + dance * 0.1
        case .highPassLift: 0.3 + delta * 1.4 + dance * 0.3
        case .backspin: 0.2 + out.vibe.energy * 0.5 + delta * 0.6
        case .loopRoll: 0.2 + dance * 0.9 + delta * 0.6
        case .riserBuild: 0.1 + delta * 1.6 + dance * 0.4
        case .thunderDrop: 0.1 + delta * 1.3 + out.vibe.bassWeight * 0.4
        case .tapeStop: 0.2 - delta * 0.6 + out.vibe.energy * 0.3
        case .powerDown: 0.15 - delta * 0.9 + (out.vibe.minor ? 0.2 : 0)
        case .downlifter: 0.15 - delta * 1.3
        default: -10
        }
        if overlaps && clash && style != .filterSweep { score -= 0.6 }
        if outro && style.entersAtEnd && style != .vocalHandoff && style != .echoOut { score -= 0.3 }
        switch style {
        case .bassSwap, .harmonicGlide: score += continuous * 1.6
        case .silkBlend: score += continuous * 1.0
        case .filterSweep: score += continuous * 0.5
        case .backspin, .tapeStop, .powerDown, .dropCut, .thunderDrop, .loopRoll, .riserBuild, .highPassLift, .downlifter:
            score -= continuous * 1.3
        default:
            score -= continuous * 0.4
        }
        return score
    }

    private static func overlapFits(length: Int, lengthMs: Double, matched: Bool, calmMatch: Bool, settings: CrossmixSettings) -> Bool {
        let baseLongest = !matched ? maxUnmatchedOverlapMs : (calmMatch ? maxCalmOverlapMs : maxOverlapMs)
        let longest = baseLongest * Double(settings.length.scale)
        let counted = (60_000.0 * Double(length) / max(lengthMs, 1) >= 140.0) ? minFastOverlapMs : minOverlapMs
        let shortest = settings.alwaysMix ? max(counted, alwaysMixMinOverlapMs) : counted
        return lengthMs >= shortest && lengthMs <= max(shortest * 1.35, longest) && (length < 32 || calmMatch || settings.length == .long)
    }

    private static func endGrid(_ out: TrackAnalysis, fromMs: Int64, toMs: Int64) -> LocalGrid? {
        var at = toMs - 12_000
        while at >= fromMs {
            if let g = out.lockableGrid(at) { return g }
            at -= 4_000
        }
        return out.localGrid(max(toMs - 12_000, 0))
    }

    private static func exitPoints(out: TrackAnalysis, bars: [Int64], grid: LocalGrid, fromMs: Int64, toMs: Int64) -> [Exit] {
        let inWindow = bars.filter { $0 >= fromMs && $0 <= toMs }
        if !inWindow.isEmpty {
            return inWindow.map { bar in
                let steady = out.lockableGrid(bar)
                let local = steady ?? out.localGrid(bar) ?? grid
                return Exit(swapMs: local.snap(bar), grid: local, steady: steady != nil)
            }
        }
        var points: [Exit] = []
        var t = Double(grid.snap(fromMs))
        while t <= Double(toMs) {
            if t >= Double(fromMs) { points.append(Exit(swapMs: Int64(t), grid: grid, steady: false)) }
            t += 4 * grid.periodMs
        }
        return points
    }

    private static func exitScore(
        out: TrackAnalysis, bars: [Int64], grid: LocalGrid, swapMs: Int64, endMs: Int64,
        naturalEnd: Int64, lines: [Line], style: CrossmixStyle
    ) -> Float? {
        let skipped = out.audibleSeconds(fromMs: endMs, toMs: naturalEnd)
        if skipped > maxSkippedMusicS { return nil }
        let lateness = -max(0, skipped - 4) * 0.06
        let barIndex = bars.firstIndex(where: { Double(abs($0 - swapMs)) < grid.periodMs / 3 })
        let phrase: Float = barIndex.map { idx in
            switch out.phraseLevel(idx) {
            case 8: 1.0
            case 4: 0.6
            case 2: 0.25
            default: 0.0
            }
        } ?? 0
        let drop = min(max(out.energyAround(swapMs - 3_000, windowMs: 4_000) - out.energyAround(swapMs + 3_000, windowMs: 4_000), -0.3), 0.5)
        let midLine = lines.contains { swapMs > $0.start + 300 && swapMs < $0.end - 200 }
        let afterLine = lines.contains { swapMs - $0.end >= 0 && swapMs - $0.end <= 2_500 }
        var lyric: Float = (midLine ? -0.35 : 0) + (afterLine ? 0.15 : 0)
        if style == .vocalHandoff { lyric *= 2 }
        return phrase * 0.9 + lateness + drop * 0.6 + lyric
    }

    private static func pickLanding(
        style: CrossmixStyle, out: TrackAnalysis, inc: TrackAnalysis?, swapMs: Int64, swapBeat: Int,
        outBeatMs: Double, tempo: Tempo?, locked: Bool, outVoice: Voice, inVoice: Voice, latestMs: Int64
    ) -> Landing? {
        let inBeat = tempo?.inBeatMs ?? outBeatMs
        let runUpMs = style.entersAtEnd ? 0.0 : Double(swapBeat) * inBeat
        guard let inc else { return Landing(timeMs: Int64(runUpMs), score: 0) }
        let start = inc.leadingSilenceEndMs
        let bars = inc.barStartsMs()
        let outEnergy = out.energyAround(swapMs - 4_000)
        let needsGrid = !style.entersAtEnd && tempo != nil
        let outSinging: Float = style.entersAtEnd ? 0 : outVoice.average(fromMs: Double(swapMs) - Double(swapBeat) * outBeatMs, toMs: Double(swapMs))
        let fromTop = start + Int64(runUpMs)
        var rawCandidates: [Int64] = []
        if style.entersAtEnd { rawCandidates.append(start) }
        if !style.entersAtEnd && fromTop <= latestMs { rawCandidates.append(fromTop) }
        for bar in bars where bar >= start && bar <= latestMs && Double(bar) - runUpMs >= 0 { rawCandidates.append(bar) }
        var seen: Set<Int64> = []
        let candidates = rawCandidates.filter { seen.insert($0).inserted }

        var best: Landing?
        for time in candidates {
            let barIndex = bars.firstIndex(where: { abs($0 - time) < 60 })
            let phrase: Float
            if style.entersAtEnd && time == start { phrase = 0.7 }
            else if let idx = barIndex {
                switch inc.phraseLevel(idx) {
                case 8: phrase = 1.0
                case 4: phrase = 0.5
                default: phrase = 0.1
                }
            } else { phrase = 0 }
            let section: Float = (barIndex != nil && inc.sectionBars.contains(barIndex!)) ? 0.3 : 0
            let before = inc.energyAround(time - 3_000, windowMs: 4_000)
            let after = inc.energyAround(time + 3_000, windowMs: 4_000)
            let energyFit: Float
            if style.entersAtEnd {
                energyFit = min(max(after - before, -0.2), 0.5) + (1 - abs(after - max(outEnergy, 0.6))) * 0.5
            } else {
                let bassRise = inc.bassAround(time + 3_000, windowMs: 4_000) - inc.bassAround(time - 3_000, windowMs: 4_000)
                energyFit = min(max((after - before) + 0.5 * bassRise, -0.2), 0.6) * 1.2 + (1 - abs(after - max(outEnergy, 0.55))) * 0.3
            }
            let heardFrom = max(Double(time) - runUpMs, 0)
            let skipPenalty = Float(max(heardFrom - Double(start), 0)) / 60_000 * 0.45
            let inSinging: Float = style.entersAtEnd ? 0 : inVoice.average(fromMs: heardFrom, toMs: Double(time))
            let grid = inc.lockableGrid(time)
            let gridless = needsGrid && grid == nil
            let score = phrase * 0.8 + section + energyFit - skipPenalty - inSinging * (0.25 + outSinging * 0.9) - (gridless ? 2 : 0)
            let landing = (locked && grid != nil) ? grid!.snap(time) : time
            if best == nil || score > best!.score { best = Landing(timeMs: landing, score: score) }
        }
        return best
    }

    private static func lengthFit(style: CrossmixStyle, length: Int, out: TrackAnalysis, inc: TrackAnalysis?, keyClash: Bool) -> Float {
        let calm = 1 - max(out.vibe.energy, inc?.vibe.energy ?? 0.5)
        let longest = Float(style.lengths.last ?? length)
        var fit = (Float(length) / max(longest, 1) - 0.5) * (calm - 0.4) * 0.6
        if keyClash && !style.entersAtEnd && length > 8 { fit -= 0.3 }
        return fit
    }

    private static func smoothFade(outgoing: CrossmixTrackInput, incoming: CrossmixTrackInput, naturalEnd: Int64, fadeMs: Int64) -> CrossmixPlan {
        let lines = parseLines(outgoing.lyrics)
        let latestStart = max(naturalEnd - fadeMs, 0)
        let earliestStart = max(outgoing.durationMs - maxLeadMs, 0)
        let afterLyrics = lines.last(where: { $0.end >= earliestStart && $0.end <= latestStart })?.end
        let hi = max(latestStart, earliestStart)
        let start = min(max(afterLyrics ?? latestStart, earliestStart), hi)
        let beatMs = max(Double(fadeMs), 1_000) / 16.0
        let style = CrossmixStyle.dampen
        let swap = style.swapAt(16)
        let cue = min(incoming.analysis?.leadingSilenceEndMs ?? 0, maxEntryMs)
        return CrossmixPlan(
            style: style, variation: 0, lengthBeats: 16, swapBeat: swap,
            outStartMs: start, outBeatMs: beatMs,
            inCueMs: cue + Int64(Double(swap) * beatMs), inMediaPerBeat: beatMs,
            inSpeed: 1, outSpeed: 1, beatMatched: false, inStartBeat: 0, yieldAmount: 0
        )
    }

    private static func forcedBlend(outgoing: CrossmixTrackInput, incoming: CrossmixTrackInput, naturalEnd: Int64, out: TrackAnalysis?, capMs: Double) -> CrossmixPlan {
        let style = CrossmixStyle.filterSweep
        let beats = 16
        let detected = out?.bpm.flatMap { ($0 >= 70 && $0 <= 180) ? 60_000.0 / Double($0) : nil }
        let beatMs = max(min(detected ?? (capMs / Double(beats)), capMs / Double(beats)), 100)
        let lengthMs = Int64(ceil(beatMs * Double(beats)))
        let lines = parseLines(outgoing.lyrics)
        let latestStart = max(naturalEnd - lengthMs, 0)
        let earliestStart = max(outgoing.durationMs - maxLeadMs, 0)
        let afterLyrics = lines.last(where: { $0.end >= earliestStart && $0.end <= latestStart })?.end
        let hi = max(latestStart, earliestStart)
        let start = min(max(afterLyrics ?? latestStart, earliestStart), hi)
        let swap = style.swapAt(beats)
        let cue = min(incoming.analysis?.leadingSilenceEndMs ?? 0, maxEntryMs)
        return CrossmixPlan(
            style: style, variation: 0, lengthBeats: beats, swapBeat: swap,
            outStartMs: start, outBeatMs: beatMs,
            inCueMs: cue + Int64(Double(swap) * beatMs), inMediaPerBeat: beatMs,
            inSpeed: 1, outSpeed: 1, beatMatched: false, inStartBeat: 0, yieldAmount: 0
        )
    }

    private static func naturalEnd(_ track: CrossmixTrackInput) -> Int64 {
        if let a = track.analysis, a.complete, a.trailingSilenceStartMs > track.durationMs / 2 {
            return min(track.durationMs, a.trailingSilenceStartMs)
        }
        return track.durationMs
    }

    private static func parseLines(_ lyrics: String?) -> [Line] {
        guard let lyrics, !lyrics.isEmpty else { return [] }
        let raw = LyricsCredit.split(lyrics).words
        let parsed = LRC.parse(raw)
        let timed = parsed.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard timed.count >= 2 else { return [] }
        return timed.indices.map { i in
            let start = Int64(timed[i].time * 1_000)
            let next = (i + 1 < timed.count) ? Int64(timed[i + 1].time * 1_000) : (start + 4_000)
            return Line(start: start, end: min(next, start + 8_000))
        }
    }
}
