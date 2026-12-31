import AVFoundation
import Foundation

/// High-level musical mood and groove summary for a track. Source: crossmix/CrossmixAnalysis.kt.
struct Vibe: Codable, Equatable, Sendable {
    let energy: Float
    let danceability: Float
    let brightness: Float
    let bassWeight: Float
    let minor: Bool
}

/// Locally fitted linear beat grid around a point in a track.
struct LocalGrid: Equatable, Sendable {
    let firstBeatMs: Double
    let periodMs: Double
    let firstIndex: Int
    let wobble: Float

    func beatAt(_ index: Int) -> Double {
        firstBeatMs + Double(index - firstIndex) * periodMs
    }

    func snap(_ ms: Int64) -> Int64 {
        let n = Int((Double(ms) - firstBeatMs) / periodMs + ((Double(ms) - firstBeatMs) >= 0 ? 0.5 : -0.5))
        return Int64((firstBeatMs + Double(n) * periodMs).rounded())
    }
}

/// Complete beat, bar, section, key, loudness, and vocal analysis of a song.
/// Source: crossmix/CrossmixAnalysis.kt.
struct TrackAnalysis: Codable, Equatable, Sendable {
    static let waveformRateHz: Float = 32
    static let minBeatConfidence: Float = 0.5
    static let minBeats = 16
    private static let audibleEnergy: Float = 0.35
    private static let maxReachBeats = 8.0
    private static let maxWobble: Float = 0.045
    private static let minClarity: Float = 0.65

    let analyzedMs: Int64
    let complete: Bool
    let bpm: Float?
    let bpmConfidence: Float
    let beatsMs: [Int64]
    let barBeats: [Int]
    let sectionBars: [Int]
    let key: String?
    let keyConfidence: Float
    let leadingSilenceEndMs: Int64
    let trailingSilenceStartMs: Int64
    let energy: [Float]
    let bass: [Float]
    let brightness: [Float]
    let vibe: Vibe
    let vocal: [Float]
    let waveform: [Float]
    let beatStrength: [Float]

    var beatMs: Float? { bpm.map { 60_000.0 / $0 } }

    var isBeatReliable: Bool {
        bpm != nil && bpmConfidence >= Self.minBeatConfidence && beatsMs.count >= Self.minBeats
    }

    func waveformAt(_ ms: Int64) -> Float {
        guard ms >= 0 else { return 0 }
        if !waveform.isEmpty {
            let pos = (Float(ms) / 1_000.0) * Self.waveformRateHz
            let idx = Int(pos)
            if idx >= waveform.count - 1 { return waveform.last ?? 0 }
            let frac = pos - Float(idx)
            return waveform[idx] + (waveform[idx + 1] - waveform[idx]) * frac
        }
        if !energy.isEmpty {
            let sec = min(max(Float(ms) / 1_000.0, 0), Float(energy.count - 1))
            let idx = Int(sec)
            if idx >= energy.count - 1 { return energy.last ?? 0 }
            let frac = sec - Float(idx)
            return energy[idx] + (energy[idx + 1] - energy[idx]) * frac
        }
        return 0
    }

    func barStartsMs() -> [Int64] {
        barBeats.compactMap { $0 >= 0 && $0 < beatsMs.count ? beatsMs[$0] : nil }
    }

    func phraseLevel(_ index: Int) -> Int {
        var previous = 0
        var next = -1
        for bar in sectionBars {
            if bar <= index { previous = bar } else { next = bar; break }
        }
        let fromPrev = phraseLevelOf(index - previous)
        return next < 0 ? fromPrev : max(fromPrev, phraseLevelOf(next - index))
    }

    private func phraseLevelOf(_ bars: Int) -> Int {
        if bars % 8 == 0 { return 8 }
        if bars % 4 == 0 { return 4 }
        if bars % 2 == 0 { return 2 }
        return 1
    }

    func energyAround(_ ms: Int64, windowMs: Int64 = 4_000) -> Float {
        averageOver(energy, ms: ms, windowMs: windowMs)
    }

    func bassAround(_ ms: Int64, windowMs: Int64 = 4_000) -> Float {
        averageOver(bass, ms: ms, windowMs: windowMs)
    }

    func audibleSeconds(fromMs: Int64, toMs: Int64) -> Float {
        guard toMs > fromMs, !energy.isEmpty else { return 0 }
        let from = min(max(Int(fromMs / 1_000), 0), energy.count)
        let to = min(max(Int(toMs / 1_000), from), energy.count)
        var seconds = 0
        for s in from..<to where energy[s] >= Self.audibleEnergy { seconds += 1 }
        return Float(seconds)
    }

    func localGrid(_ ms: Int64, span: Int = 12) -> LocalGrid? {
        guard beatsMs.count >= 4 else { return nil }
        let nearest = nearestBeat(ms)
        let from = max(nearest - span, 0)
        let to = min(nearest + span, beatsMs.count - 1)
        guard to - from >= 3 else { return nil }
        let typical = Double(beatsMs[to] - beatsMs[from]) / Double(to - from)
        guard abs(Double(beatsMs[nearest] - ms)) <= typical * Self.maxReachBeats else { return nil }
        guard let rough = fit(from: from, to: to, earlier: nil) else { return nil }
        let grid = fit(from: from, to: to, earlier: rough) ?? rough
        return (grid.periodMs > 200.0 && grid.periodMs < 1_500.0) ? grid : nil
    }

    func beatClarity(_ ms: Int64, span: Int = 12) -> Float {
        guard beatStrength.count == beatsMs.count, !beatsMs.isEmpty else { return bpmConfidence }
        let nearest = nearestBeat(ms)
        let lo = max(nearest - span, 0)
        let hi = min(nearest + span, beatsMs.count - 1)
        var sum: Float = 0
        for i in lo...hi { sum += beatStrength[i] }
        return sum / Float(hi - lo + 1)
    }

    func lockableGrid(_ ms: Int64) -> LocalGrid? {
        guard let grid = localGrid(ms), grid.wobble <= Self.maxWobble, beatClarity(ms) >= Self.minClarity else { return nil }
        return grid
    }

    private func nearestBeat(_ ms: Int64) -> Int {
        var lo = 0
        var hi = beatsMs.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if beatsMs[mid] == ms { return mid }
            if beatsMs[mid] < ms { lo = mid + 1 } else { hi = mid - 1 }
        }
        let after = min(lo, beatsMs.count - 1)
        let before = max(after - 1, 0)
        return (ms - beatsMs[before] <= beatsMs[after] - ms) ? before : after
    }

    private func fit(from: Int, to: Int, earlier: LocalGrid?) -> LocalGrid? {
        var n = 0
        var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0
        for i in from...to {
            if let earlier, abs(earlier.beatAt(i) - Double(beatsMs[i])) >= earlier.periodMs * 0.12 { continue }
            let x = Double(i - from)
            let y = Double(beatsMs[i])
            n += 1; sx += x; sy += y; sxx += x * x; sxy += x * y
        }
        let spread = Double(n) * sxx - sx * sx
        guard n >= 4, spread != 0 else { return nil }
        let period = (Double(n) * sxy - sx * sy) / spread
        let first = (sy - period * sx) / Double(n)
        var off = 0.0
        for i in from...to {
            let d = first + Double(i - from) * period - Double(beatsMs[i])
            off += d * d
        }
        let wobble = Float(sqrt(off / Double(to - from + 1)) / period)
        return LocalGrid(firstBeatMs: first, periodMs: period, firstIndex: from, wobble: wobble)
    }

    private func averageOver(_ values: [Float], ms: Int64, windowMs: Int64) -> Float {
        guard !values.isEmpty else { return 0.5 }
        let from = min(max(Int((ms - windowMs / 2) / 1_000), 0), values.count - 1)
        let to = min(max(Int((ms + windowMs / 2) / 1_000), from), values.count - 1)
        var sum: Float = 0
        for i in from...to { sum += values[i] }
        return sum / Float(to - from + 1)
    }
}

/// Dynamic-programming beat tracker turning BeatNet activation probabilities into a smooth pulse train.
/// Source: crossmix/BeatTracker.kt.
enum BeatTracker {
    struct Found {
        let frames: [Float]
        let strength: [Float]
        let ones: [Float]
        let confidence: Float
    }

    static let none = Found(frames: [], strength: [], ones: [], confidence: 0)

    private static let fine = 2
    private static let minBpm: Float = 55
    private static let maxBpm: Float = 215
    private static let floorVal: Float = 0.002
    private static let quietShare: Float = 1.0
    private static let everydayBpm: Float = 110
    private static let tempoLean: Float = 0.2
    private static let maxDrift: Float = 0.08
    private static let driftCost: Float = 60
    private static let startSentinel: Int16 = -1
    private static let settleFloor: Float = 0.05

    static func find(heard: BeatNet.Heard, framesPerSecond: Float) -> Found {
        let beatPos = trackBeats(heard.beat, framesPerSecond: framesPerSecond)
        guard beatPos.count >= 8 else { return none }
        let strength = beatPos.map { peakNear(heard.beat, at: $0, reach: 2) }
        let placed = beatPos.map { settle(heard.beat, at: $0) }
        let ones = beatPos.map { peakNear(heard.bar, at: $0, reach: 2) }
        let confidence = strength.reduce(0, +) / Float(max(strength.count, 1))
        return Found(frames: placed, strength: strength, ones: ones, confidence: confidence)
    }

    private static func trackBeats(_ heard: [Float], framesPerSecond: Float) -> [Int] {
        guard !heard.isEmpty else { return [] }
        let frames = heard.count * fine
        let lastIdx = heard.count - 1
        var fineArr = [Float](repeating: 0, count: frames)
        for i in 0..<frames {
            let at = i / fine
            let part = Float(i % fine) / Float(fine)
            fineArr[i] = heard[at] * (1 - part) + heard[min(at + 1, lastIdx)] * part
        }
        let rate = framesPerSecond * Float(fine)
        let shortest = Int((60.0 / maxBpm * rate).rounded())
        let longest = Int((60.0 / minBpm * rate).rounded())
        let gaps = longest - shortest + 1
        guard gaps > 0, frames >= longest * 4 else { return [] }

        var on = [Float](repeating: 0, count: frames)
        var off = [Double](repeating: 0, count: frames + 1)
        for t in 0..<frames {
            let p = min(max(fineArr[t], floorVal), 1 - floorVal)
            on[t] = log(p)
            off[t + 1] = off[t] + Double(log(max(1 - fineArr[t], floorVal) / quietShare))
        }

        var drift: [[Float]] = []
        drift.reserveCapacity(gaps)
        for to in 0..<gaps {
            let reach = max(Int((Float(shortest + to) * maxDrift).rounded()), 1)
            var row = [Float](repeating: 0, count: 2 * reach + 1)
            for k in 0..<(2 * reach + 1) {
                let from = shortest + to + k - reach
                row[k] = -driftCost * abs(Float(shortest + to) / Float(max(from, 1)) - 1)
            }
            drift.append(row)
        }

        let log2Val = log(Float(2))
        let lean: [Float] = (0..<gaps).map { g in
            let octaves = log(60 * rate / Float(shortest + g) / everydayBpm) / log2Val
            return tempoLean * octaves * octaves
        }

        let ringLen = longest + 1
        var score = Array(repeating: [Float](repeating: 0, count: gaps), count: ringLen)
        var cameFrom = [Int16](repeating: startSentinel, count: frames * gaps)

        for t in 0..<frames {
            let nowIdx = t % ringLen
            for g in 0..<gaps {
                let gap = shortest + g
                let before = t - gap
                if before < 0 {
                    score[nowIdx][g] = Float(off[t]) + on[t]
                    cameFrom[t * gaps + g] = startSentinel
                    continue
                }
                let prevIdx = before % ringLen
                let costs = drift[g]
                let reach = costs.count / 2
                var best = -Float.infinity
                var from = g
                let lo = max(0, g - reach)
                let hi = min(gaps - 1, g + reach)
                for k in lo...hi {
                    let value = score[prevIdx][k] + costs[k - g + reach]
                    if value > best { best = value; from = k }
                }
                score[nowIdx][g] = best + Float(off[t] - off[before + 1]) + on[t] - lean[g]
                cameFrom[t * gaps + g] = Int16(from)
            }
        }

        var end = frames - 1
        var bestGap = 0
        var best = -Float.infinity
        for t in (frames - longest)..<frames {
            let tail = Float(off[frames] - off[t + 1])
            let rowIdx = t % ringLen
            for g in 0..<gaps {
                let val = score[rowIdx][g] + tail
                if val > best { best = val; end = t; bestGap = g }
            }
        }

        var found: [Int] = []
        var at = end
        var gap = bestGap
        while at >= 0 {
            found.append(at)
            let from = cameFrom[at * gaps + gap]
            if from == startSentinel { break }
            at -= shortest + gap
            gap = Int(from)
        }
        found.reverse()
        return found
    }

    private static func settle(_ heard: [Float], at: Int) -> Float {
        let near = Int((Float(at) / Float(fine)).rounded())
        let last = heard.count - 1
        var top = min(max(near, 0), last)
        for f in max(0, near - 1)...min(last, near + 1) where heard[f] > heard[top] { top = f }
        if heard[top] < settleFloor || top == 0 || top == last { return Float(at) / Float(fine) }
        let before = log(heard[top - 1] + 1e-4)
        let peak = log(heard[top] + 1e-4)
        let after = log(heard[top + 1] + 1e-4)
        let bend = before - 2 * peak + after
        let shift: Float = bend < 0 ? min(max(0.5 * (before - after) / bend, -0.5), 0.5) : 0
        return Float(top) + shift
    }

    private static func peakNear(_ heard: [Float], at: Int, reach: Int) -> Float {
        let near = Int((Float(at) / Float(fine)).rounded())
        let last = heard.count - 1
        guard last >= 0 else { return 0 }
        var best: Float = 0
        for f in max(0, near - reach)...min(last, near + reach) { best = max(best, heard[f]) }
        return best
    }
}

/// Bar downbeat and musical section detector. Source: crossmix/CrossmixBars.kt.
enum CrossmixBars {
    struct Frames {
        let onset: [Float]
        let kick: [Float]
        let snap: [Float]
        let chroma: [Float]
        let rms: [Float]
        let lowShare: [Float]
        let centroidHz: [Float]
    }

    struct Found {
        let bars: [Int]
        let sections: [Int]
    }

    static let none = Found(bars: [], sections: [])

    private static let harmonyWeight: Float = 1
    private static let threeShare: Float = 0.35
    private static let backbeatWeight: Float = 0.6
    private static let textureWeight: Float = 0.5
    private static let accentWeight: Float = 0.3
    private static let cueWeight: Float = 0.8
    private static let heardFloor: Float = 0.01
    private static let places = 7
    private static let jumpCost: Float = 9
    private static let meterCost: Float = 6
    private static let minSectionChange: Float = 2.5
    private static let spreadFloors: [Float] = [1, 0.02, 150, 0.02]

    static func find(beatFrames: [Int], heard: [Float], frames: Frames) -> Found {
        guard beatFrames.count >= 8, !frames.rms.isEmpty else { return none }
        let period = medianGap(beatFrames)
        let beats = BeatSound(beatFrames: beatFrames, period: period, frames: frames)
        let bars = barStarts(heard: heard, beats: beats)
        return Found(bars: bars, sections: sectionStarts(bars: bars, beats: beats))
    }

    private static func barStarts(heard: [Float], beats: BeatSound) -> [Int] {
        let n = beats.size
        let fit = placeFit(heard: heard, beats: beats)
        var score = (0..<places).map { fit[$0] }
        var next = [Float](repeating: 0, count: places)
        var back = [Int](repeating: 0, count: n * places)

        for i in 1..<n {
            let leader = (0..<places).max(by: { score[$0] < score[$1] }) ?? 0
            for k in 0..<places {
                var from = k == 0 ? 3 : (k == 4 ? 6 : k - 1)
                var value = score[from]
                let otherMeter = k == 0 ? 6 : (k == 4 ? 3 : -1)
                if otherMeter >= 0 && score[otherMeter] - meterCost > value {
                    from = otherMeter
                    value = score[otherMeter] - meterCost
                }
                if score[leader] - jumpCost > value {
                    from = leader
                    value = score[leader] - jumpCost
                }
                next[k] = value + fit[i * places + k]
                back[i * places + k] = from
            }
            score = next
        }

        var starts: [Int] = []
        var place = (0..<places).max(by: { score[$0] < score[$1] }) ?? 0
        for i in stride(from: n - 1, through: 0, by: -1) {
            if place == 0 || place == 4 { starts.append(i) }
            place = back[i * places + place]
        }
        starts.reverse()
        return starts
    }

    private static func placeFit(heard: [Float], beats: BeatSound) -> [Float] {
        let harmony = harmonyChange(beats)
        let texture = textureChange(beats)
        let avgKick = beats.kick.reduce(0, +) / Float(max(beats.kick.count, 1))
        let avgSnap = beats.snap.reduce(0, +) / Float(max(beats.snap.count, 1))
        let avgAccent = beats.accent.reduce(0, +) / Float(max(beats.accent.count, 1))
        let drumScale = 2.0 / max(avgKick + avgSnap, 1e-6)
        let accentScale = 1.0 / max(avgAccent, 1e-9)
        var fit = [Float](repeating: 0, count: beats.size * places)
        for i in 0..<beats.size {
            let clear = min(max(heard[i], heardFloor), 1 - heardFloor)
            let one = log(clear) + cueWeight * (harmonyWeight * harmony[i] + textureWeight * texture[i] + accentWeight * beats.accent[i] * accentScale)
            let other = log(1 - clear)
            let backbeat = cueWeight * min(max((beats.kick[i] - beats.snap[i]) * drumScale, -2), 2) * backbeatWeight
            let at = i * places
            fit[at] = one + backbeat
            fit[at + 1] = other - backbeat
            fit[at + 2] = other + cueWeight * harmonyWeight * threeShare * harmony[i] + backbeat
            fit[at + 3] = other - backbeat
            fit[at + 4] = one + backbeat
            fit[at + 5] = other - backbeat / 2
            fit[at + 6] = other - backbeat / 2
        }
        return fit
    }

    private static func harmonyChange(_ beats: BeatSound) -> [Float] {
        let n = beats.size
        let rooted = beats.chroma.map { sqrt(max($0, 0)) }
        var change = [Float](repeating: 0, count: n)
        var before = [Float](repeating: 0, count: 12)
        var after = [Float](repeating: 0, count: 12)
        if n > 3 {
            for i in 2..<(n - 1) {
                for k in 0..<12 {
                    before[k] = rooted[(i - 2) * 12 + k] + rooted[(i - 1) * 12 + k]
                    after[k] = rooted[i * 12 + k] + rooted[(i + 1) * 12 + k]
                }
                change[i] = 1 - cosine(before, after)
            }
        }
        let usual = max(change.reduce(0, +) / Float(max(change.count, 1)), 0.03)
        for i in change.indices { change[i] /= usual }
        return change
    }

    private static func textureChange(_ beats: BeatSound) -> [Float] {
        let change = soundChange([beats.decibels(), beats.low, beats.bright, beats.density], window: 4)
        return change.indices.map { i in
            (change[i] >= minSectionChange && isPeak(change, at: i, reach: 2)) ? min(change[i] - 1.5, 6) : 0
        }
    }

    private static func sectionStarts(bars: [Int], beats: BeatSound) -> [Int] {
        let count = bars.count
        guard count >= 8 else { return [] }
        var power = [Float](repeating: 0, count: count)
        var low = [Float](repeating: 0, count: count)
        var bright = [Float](repeating: 0, count: count)
        var density = [Float](repeating: 0, count: count)
        for b in 0..<count {
            let from = bars[b]
            let to = b + 1 < count ? bars[b + 1] : min(beats.size, from + 4)
            if from < to {
                for i in from..<to {
                    power[b] += beats.power[i]; low[b] += beats.low[i]; bright[b] += beats.bright[i]; density[b] += beats.density[i]
                }
            }
            let c = Float(max(to - from, 1))
            power[b] /= c; low[b] /= c; bright[b] /= c; density[b] /= c
        }
        let db = power.map { Float(10.0 * log10(Double($0) + 1e-12)) }
        let change = soundChange([db, low, bright, density], window: 4)
        let order = (2...(count - 2)).sorted { change[$0] > change[$1] }
        var picked: [Int] = []
        for b in order {
            if change[b] < minSectionChange { break }
            if isPeak(change, at: b, reach: 2) && picked.allSatisfy({ abs($0 - b) >= 4 }) {
                picked.append(b)
            }
        }
        return picked.sorted()
    }

    private static func soundChange(_ series: [[Float]], window: Int) -> [Float] {
        let n = series[0].count
        var change = [Float](repeating: 0, count: n)
        for (idx, values) in series.enumerated() {
            let spread = max(stdDev(values), spreadFloors[idx])
            var prefix = [Double](repeating: 0, count: n + 1)
            for i in 0..<n { prefix[i + 1] = prefix[i] + Double(values[i]) }
            for i in 0..<n {
                let w = min(window, min(i, n - i))
                if w < 2 { continue }
                let before = (prefix[i] - prefix[i - w]) / Double(w)
                let after = (prefix[i + w] - prefix[i]) / Double(w)
                change[i] += Float(abs(after - before)) / spread
            }
        }
        return change
    }

    private struct BeatSound {
        let size: Int
        let kick: [Float]
        let snap: [Float]
        let accent: [Float]
        let power: [Float]
        let low: [Float]
        let bright: [Float]
        let density: [Float]
        let chroma: [Float]

        init(beatFrames: [Int], period: Float, frames: Frames) {
            let n = beatFrames.count
            self.size = n
            var kick = [Float](repeating: 0, count: n)
            var snap = [Float](repeating: 0, count: n)
            var accent = [Float](repeating: 0, count: n)
            var power = [Float](repeating: 0, count: n)
            var low = [Float](repeating: 0, count: n)
            var bright = [Float](repeating: 0, count: n)
            var density = [Float](repeating: 0, count: n)
            var chroma = [Float](repeating: 0, count: n * 12)
            let last = frames.rms.count - 1
            for i in 0..<n {
                let at = min(max(beatFrames[i], 0), last)
                kick[i] = Self.peakNear(frames.kick, at: at)
                snap[i] = Self.peakNear(frames.snap, at: at)
                for f in max(0, at - 1)...min(last, at + 4) {
                    accent[i] = max(accent[i], frames.rms[f] * sqrt(max(frames.lowShare[f], 0)))
                }
                let rawUntil = i + 1 < n ? beatFrames[i + 1] : Int((Float(at) + period).rounded())
                let until = min(max(rawUntil, at + 1), last + 1)
                for f in at..<until {
                    power[i] += frames.rms[f] * frames.rms[f]
                    low[i] += frames.lowShare[f]
                    bright[i] += frames.centroidHz[f]
                    density[i] += frames.onset[f]
                    for k in 0..<12 { chroma[i * 12 + k] += frames.chroma[f * 12 + k] }
                }
                let c = Float(max(until - at, 1))
                power[i] /= c; low[i] /= c; bright[i] /= c; density[i] /= c
            }
            self.kick = kick; self.snap = snap; self.accent = accent; self.power = power
            self.low = low; self.bright = bright; self.density = density; self.chroma = chroma
        }

        func decibels() -> [Float] {
            power.map { Float(10.0 * log10(Double($0) + 1e-12)) }
        }

        private static func peakNear(_ values: [Float], at: Int) -> Float {
            guard !values.isEmpty else { return 0 }
            var best: Float = 0
            for f in max(0, at - 2)...min(values.count - 1, at + 2) { best = max(best, values[f]) }
            return best
        }
    }

    private static func medianGap(_ beatFrames: [Int]) -> Float {
        let gaps = (0..<(beatFrames.count - 1)).map { beatFrames[$0 + 1] - beatFrames[$0] }.sorted()
        return Float(max(gaps[gaps.count / 2], 1))
    }

    private static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var dot: Float = 0, aa: Float = 0, bb: Float = 0
        for k in a.indices { dot += a[k] * b[k]; aa += a[k] * a[k]; bb += b[k] * b[k] }
        return (aa <= 0 || bb <= 0) ? 1 : dot / sqrt(aa * bb)
    }

    private static func isPeak(_ values: [Float], at: Int, reach: Int) -> Bool {
        for i in max(0, at - reach)...min(values.count - 1, at + reach) where values[i] > values[at] { return false }
        return true
    }

    private static func stdDev(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0.0) { $0 + Double($1) } / Double(values.count)
        let variance = values.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) } / Double(values.count)
        return Float(sqrt(variance))
    }
}

/// Streaming mono 22050 Hz spectral, BeatNet, key, vocal, and loudness analyzer.
/// Source: crossmix/CrossmixAnalysis.kt.
final class StreamingTrackAnalyzer {
    static let sampleRate = 22_050
    private static let frameSize = 1_024
    private static let hopSize = 256
    private static let listenEvery = 2
    private static let bins = frameSize / 2 + 1
    private static let framesPerSecondF: Float = 22_050.0 / 256.0
    private static let firstFrameMs: Float = (Float(hopSize - 1) + Float(frameSize) / 2.0) * 1_000.0 / Float(sampleRate)
    private static let onsetLagSamples: Float = Float(frameSize) * 0.27
    private static let lowBins = Int((150.0 * Float(frameSize) / Float(sampleRate)).rounded())
    private static let voiceFromBin = Int((1_000.0 * Float(frameSize) / Float(sampleRate)).rounded())
    private static let voiceToBin = Int((4_000.0 * Float(frameSize) / Float(sampleRate)).rounded())
    private static let harmonyFromBin = Int((300.0 * Float(frameSize) / Float(sampleRate)).rounded())
    private static let bandEdgesHz: [Float] = [160, 600, 3_000]
    private static let bandWeights: [Float] = [1, 0.8, 0.55, 0.2]

    private static let pitchClassOf: [Int] = (0..<bins).map { bin in
        let freq = Float(bin) * Float(sampleRate) / Float(frameSize)
        if bin == 0 || freq > 5_000 { return -1 }
        return floorMod(Int((69.0 + 12.0 * (log(freq / 440.0) / log(Float(2)))).rounded()), 12)
    }
    private static let bandOf: [Int] = (0..<bins).map { bin in
        let hz = Float(bin) * Float(sampleRate) / Float(frameSize)
        return bandEdgesHz.firstIndex(where: { hz < $0 }) ?? bandEdgesHz.count
    }
    private static let bandBins: [Float] = (0..<bandWeights.count).map { band in
        Float(max((1..<bins).filter { bandOf[$0] == band }.count, 1))
    }

    private let listener: BeatNet
    private var ring = [Float](repeating: 0, count: frameSize)
    private var writeIndex = 0
    private var sinceHop = 0
    private var totalSamples: Int64 = 0

    private let spectrum = CrossmixSpectrum(frameSize: frameSize)
    private var magnitudes = [Float](repeating: 0, count: bins)
    private var frameChroma = [Float](repeating: 0, count: 12)
    private var previousLog = [Float](repeating: 0, count: bins)
    private var bandRise = [Float](repeating: 0, count: bandWeights.count)
    private let beatBands = BeatBands(frameSize: frameSize, sampleRate: sampleRate)
    private let keyFinder = KeyFinder(sampleRate: sampleRate)
    private var frames = 0

    private var flux: [Float] = []
    private var rms: [Float] = []
    private var low: [Float] = []
    private var centroid: [Float] = []
    private var lead: [Float] = []
    private var leadShare: [Float] = []
    private var tonality: [Float] = []
    private var kick: [Float] = []
    private var snap: [Float] = []
    private var harmony: [Float] = []
    private var heardBands: [Float] = []

    init(listener: BeatNet) {
        self.listener = listener
    }

    var analyzedMs: Int64 { totalSamples * 1_000 / Int64(Self.sampleRate) }

    func feed(_ samples: UnsafeBufferPointer<Float>) {
        for sample in samples {
            ring[writeIndex] = sample
            keyFinder.feed(sample)
            writeIndex = (writeIndex + 1) & (Self.frameSize - 1)
            totalSamples += 1
            if totalSamples >= Self.frameSize {
                sinceHop += 1
                if sinceHop >= Self.hopSize {
                    sinceHop = 0
                    analyzeFrame()
                }
            }
        }
    }

    func feed(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { feed($0) }
    }

    func finish(complete: Bool) -> TrackAnalysis? {
        guard Float(flux.count) >= Self.framesPerSecondF * 8 else { return nil }

        let onset = onsetEnvelope(flux)
        let heard = listener.listen(bands: heardBands, frames: heardBands.count / BeatNet.bands)
        let netFps = Self.framesPerSecondF / Float(Self.listenEvery)
        let found = BeatTracker.find(heard: heard, framesPerSecond: netFps)
        let beats: [Int64] = found.frames.map { Int64((Self.firstFrameMs + $0 * 1_000.0 / netFps).rounded()) }
        let bars = CrossmixBars.find(
            beatFrames: beats.map { msToFrame($0) },
            heard: found.ones,
            frames: CrossmixBars.Frames(onset: onset, kick: kick, snap: snap, chroma: harmony, rms: rms, lowShare: low, centroidHz: centroid)
        )
        let bpm = tempoOf(beats)
        let confidence = bpm == nil ? 0 : found.confidence
        let keyResult = keyFinder.find()
        let silence = silenceBounds(rms)
        let curves = perSecondCurves(rms: rms, lowShare: low, centroidHz: centroid)
        let vocal = vocalCurve(lead: lead, share: leadShare, tonal: tonality, rms: rms)
        let waveform = waveformEnvelope(rms)

        let vibe = Vibe(
            energy: overallEnergy(rms: rms, onset: onset),
            danceability: min(max(confidence * 0.7 + pulseStrength(beats: beats, onset: onset) * 0.3, 0), 1),
            brightness: averageOfLoud(curves.brightness, loudness: curves.loudness),
            bassWeight: averageOfLoud(curves.bass, loudness: curves.loudness),
            minor: keyResult.key?.hasSuffix("minor") == true
        )

        return TrackAnalysis(
            analyzedMs: analyzedMs,
            complete: complete,
            bpm: bpm,
            bpmConfidence: confidence,
            beatsMs: beats,
            barBeats: bars.bars,
            sectionBars: bars.sections,
            key: keyResult.key,
            keyConfidence: keyResult.confidence,
            leadingSilenceEndMs: silence.start,
            trailingSilenceStartMs: silence.end,
            energy: curves.loudness,
            bass: curves.bass,
            brightness: curves.brightness,
            vibe: vibe,
            vocal: vocal,
            waveform: waveform,
            beatStrength: found.strength
        )
    }

    private func analyzeFrame() {
        var energy = 0.0
        for v in ring { energy += Double(v) * Double(v) }
        spectrum.read(ring: ring, start: writeIndex, into: &magnitudes)

        for i in bandRise.indices { bandRise[i] = 0 }
        for i in frameChroma.indices { frameChroma[i] = 0 }

        var lowEnergy: Float = 0
        var totalEnergy: Float = 0
        var weighted: Float = 0
        var voiceEnergy: Float = 0
        var voiceLogSum: Float = 0
        var voiceBins = 0

        for bin in 1..<Self.bins {
            let mag = magnitudes[bin]
            let compressed = log(1 + 1_000 * mag)
            let rise = compressed - previousLog[bin]
            if rise > 0 { bandRise[Self.bandOf[bin]] += rise }
            previousLog[bin] = compressed
            let power = mag * mag
            totalEnergy += power
            weighted += power * Float(bin)
            if bin <= Self.lowBins { lowEnergy += power }
            if bin >= Self.voiceFromBin && bin <= Self.voiceToBin {
                voiceEnergy += power
                voiceLogSum += log(power + 1e-10)
                voiceBins += 1
            }
            if bin >= Self.harmonyFromBin {
                let pc = Self.pitchClassOf[bin]
                if pc >= 0 { frameChroma[pc] += mag }
            }
        }

        if frames % Self.listenEvery == 0 {
            beatBands.write(magnitudes: magnitudes, into: &heardBands)
        }
        frames += 1

        var onsetVal: Float = 0
        for b in Self.bandWeights.indices { onsetVal += Self.bandWeights[b] * bandRise[b] / Self.bandBins[b] }
        flux.append(onsetVal)
        kick.append(bandRise[0] / Self.bandBins[0])
        snap.append(0.5 * (bandRise[2] / Self.bandBins[2] + bandRise[3] / Self.bandBins[3]))
        harmony.append(contentsOf: frameChroma)
        rms.append(Float(sqrt(energy / Double(Self.frameSize))))
        low.append(totalEnergy > 0 ? lowEnergy / totalEnergy : 0)
        centroid.append(totalEnergy > 0 ? (weighted / totalEnergy) * Float(Self.sampleRate) / Float(Self.frameSize) : 0)
        lead.append(voiceEnergy)
        leadShare.append(totalEnergy > 0 ? voiceEnergy / totalEnergy : 0)
        let flatness: Float
        if voiceBins > 0 && voiceEnergy > 0 {
            flatness = min(max(exp(voiceLogSum / Float(voiceBins)) / (voiceEnergy / Float(voiceBins)), 0), 1)
        } else {
            flatness = 1
        }
        tonality.append(1 - flatness)
    }

    private func tempoOf(_ beats: [Int64]) -> Float? {
        guard beats.count >= 8 else { return nil }
        let gaps = (0..<(beats.count - 1)).map { beats[$0 + 1] - beats[$0] }.sorted()
        let lo = gaps.count / 4
        let hi = gaps.count - lo
        guard hi > lo else { return nil }
        let avg = Double(gaps[lo..<hi].reduce(0, +)) / Double(hi - lo)
        guard avg > 0 else { return nil }
        return Float(60_000.0 / avg)
    }

    private func onsetEnvelope(_ raw: [Float]) -> [Float] {
        let half = Int((Self.framesPerSecondF / 2).rounded())
        var prefix = [Double](repeating: 0, count: raw.count + 1)
        for i in raw.indices { prefix[i + 1] = prefix[i] + Double(raw[i]) }
        var out = [Float](repeating: 0, count: raw.count)
        var peak: Float = 0
        for i in raw.indices {
            let from = max(i - half, 0)
            let to = min(i + half, raw.count)
            let mean = Float((prefix[to] - prefix[from]) / Double(max(to - from, 1)))
            let value = max(0, raw[i] - mean)
            out[i] = value
            if value > peak { peak = value }
        }
        if peak > 0 { for i in out.indices { out[i] /= peak } }
        return out
    }

    private func pulseStrength(beats: [Int64], onset: [Float]) -> Float {
        guard !beats.isEmpty, !onset.isEmpty else { return 0 }
        var sum: Float = 0
        for beat in beats { sum += onset[min(max(msToFrame(beat), 0), onset.count - 1)] }
        let onBeat = sum / Float(beats.count)
        let overall = max(onset.reduce(0, +) / Float(onset.count), 1e-4)
        return min(max((onBeat / overall - 1) / 3, 0), 1)
    }

    private func silenceBounds(_ rms: [Float]) -> (start: Int64, end: Int64) {
        let threshold = (rms.max() ?? 0) * 0.0056
        let first = rms.firstIndex(where: { $0 > threshold }) ?? 0
        let last = rms.lastIndex(where: { $0 > threshold }) ?? first
        return (frameToMs(Float(first)), min(frameToMs(Float(last + 1)), analyzedMs))
    }

    private func perSecondCurves(rms: [Float], lowShare: [Float], centroidHz: [Float]) -> (loudness: [Float], bass: [Float], brightness: [Float]) {
        let seconds = max(Int(Float(rms.count) / Self.framesPerSecondF), 1)
        var db = [Float](repeating: 0, count: seconds)
        var bass = [Float](repeating: 0, count: seconds)
        var bright = [Float](repeating: 0, count: seconds)
        for s in 0..<seconds {
            let from = min(Int(Float(s) * Self.framesPerSecondF), rms.count)
            let to = min(rms.count, Int(Float(s + 1) * Self.framesPerSecondF))
            var e = 0.0, lSum: Float = 0, cSum: Float = 0
            if from < to {
                for f in from..<to { e += Double(rms[f] * rms[f]); lSum += lowShare[f]; cSum += centroidHz[f] }
            }
            let c = Float(max(to - from, 1))
            db[s] = Float(10.0 * log10(e / Double(c) + 1e-12))
            bass[s] = min(max(lSum / c * 2.5, 0), 1)
            bright[s] = min(max((cSum / c - 600) / 3_400, 0), 1)
        }
        let peak = db.max() ?? 0
        let loudness = db.map { min(max(($0 - (peak - 24)) / 24, 0), 1) }
        return (loudness, bass, bright)
    }

    private func vocalCurve(lead: [Float], share: [Float], tonal: [Float], rms: [Float]) -> [Float] {
        let seconds = max(Int(Float(lead.count) / Self.framesPerSecondF), 1)
        var leadDb = [Float](repeating: 0, count: seconds)
        var shareMean = [Float](repeating: 0, count: seconds)
        var tonalMean = [Float](repeating: 0, count: seconds)
        var quiet = [Float](repeating: 0, count: seconds)
        let peakRms = max(rms.max() ?? 0, 1e-6)
        for s in 0..<seconds {
            let from = min(Int(Float(s) * Self.framesPerSecondF), lead.count)
            let to = min(lead.count, Int(Float(s + 1) * Self.framesPerSecondF))
            var power = 0.0, sSum: Float = 0, tSum: Float = 0, level: Float = 0
            if from < to {
                for f in from..<to { power += Double(lead[f]); sSum += share[f]; tSum += tonal[f]; level = max(level, rms[f]) }
            }
            let c = Float(max(to - from, 1))
            leadDb[s] = Float(10.0 * log10(power / Double(c) + 1e-12))
            shareMean[s] = sSum / c
            tonalMean[s] = tSum / c
            quiet[s] = level < peakRms * 0.03 ? 0 : 1
        }
        let lN = normalized(leadDb), sN = normalized(shareMean), tN = normalized(tonalMean)
        var raw = [Float](repeating: 0, count: seconds)
        for s in 0..<seconds {
            let mix: Float = 0.45 * lN[s] + 0.35 * sN[s] + 0.2 * tN[s]
            raw[s] = mix * quiet[s]
        }
        return (0..<seconds).map { s in
            let a = raw[max(0, s - 1)], b = raw[s], c = raw[min(seconds - 1, s + 1)]
            return min(max((a + 2 * b + c) / 4, 0), 1)
        }
    }

    private func normalized(_ values: [Float]) -> [Float] {
        guard !values.isEmpty else { return [] }
        let sorted = values.sorted()
        let low = sorted[min(Int(Float(sorted.count) * 0.2), sorted.count - 1)]
        let high = sorted[min(Int(Float(sorted.count) * 0.95), sorted.count - 1)]
        let span = high - low
        guard span > 1e-6 else { return [Float](repeating: 0, count: values.count) }
        return values.map { min(max(($0 - low) / span, 0), 1) }
    }

    private func waveformEnvelope(_ rms: [Float]) -> [Float] {
        guard !rms.isEmpty else { return [] }
        let buckets = max(Int((Float(rms.count) / Self.framesPerSecondF) * TrackAnalysis.waveformRateHz), 1)
        let framesPerBucket = Self.framesPerSecondF / TrackAnalysis.waveformRateHz
        var raw = [Float](repeating: 0, count: buckets)
        var maxVal: Float = 0
        for b in 0..<buckets {
            let from = min(max(Int(Float(b) * framesPerBucket), 0), rms.count - 1)
            let to = min(max(Int(Float(b + 1) * framesPerBucket), from + 1), rms.count)
            var peak: Float = 0
            var sumSq = 0.0
            for f in from..<to {
                let v = rms[f]
                if v > peak { peak = v }
                sumSq += Double(v) * Double(v)
            }
            let avg = Float(sqrt(sumSq / Double(max(to - from, 1))))
            let blended = peak * 0.85 + avg * 0.15
            raw[b] = blended
            if blended > maxVal { maxVal = blended }
        }
        guard maxVal > 1e-6 else { return [Float](repeating: 0, count: buckets) }
        let sorted = raw.sorted()
        let floorV = sorted[min(Int(Float(sorted.count) * 0.05), sorted.count - 1)]
        let ceiling = max(sorted[min(Int(Float(sorted.count) * 0.985), sorted.count - 1)], maxVal * 0.4)
        let span = max(ceiling - floorV, 1e-6)
        return raw.map { v in
            let norm = min(max((v - floorV) / span, 0), 1)
            return norm < 0.015 ? 0 : min(max(pow(norm, 0.85), 0), 1)
        }
    }

    private func overallEnergy(rms: [Float], onset: [Float]) -> Float {
        let sorted = rms.sorted()
        let lo = Int(Float(sorted.count) * 0.4)
        let loud = sorted[lo..<sorted.count]
        let meanSq = loud.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(loud.count, 1))
        let db = 10.0 * log10(meanSq + 1e-12)
        let loudness = min(max(Float((db + 30.0) / 22.0), 0), 1)
        let hot = onset.filter { $0 > 0.3 }.count
        let density = min(max((Float(hot) / (Float(onset.count) / Self.framesPerSecondF)) / 6.0, 0), 1)
        return min(max(loudness * 0.65 + density * 0.35, 0), 1)
    }

    private func averageOfLoud(_ values: [Float], loudness: [Float]) -> Float {
        var sum: Float = 0, count = 0
        for i in values.indices where i < loudness.count && loudness[i] > 0.5 {
            sum += values[i]; count += 1
        }
        if count > 0 { return sum / Float(count) }
        return values.isEmpty ? 0.5 : values.reduce(0, +) / Float(values.count)
    }

    private func frameToMs(_ frame: Float) -> Int64 {
        Int64((frame * Float(Self.hopSize) + Float(Self.frameSize) / 2.0 + Self.onsetLagSamples) * 1_000.0 / Float(Self.sampleRate))
    }

    private func msToFrame(_ ms: Int64) -> Int {
        Int(((Float(ms) * Float(Self.sampleRate) / 1_000.0 - Float(Self.frameSize) / 2.0 - Self.onsetLagSamples) / Float(Self.hopSize)).rounded())
    }
}

/// Decodes local or cached audio tracks to 22050 Hz mono PCM, runs BeatNet + KeyFinder, and caches TrackAnalysis JSON on disk.
actor CrossmixAnalyzer {
    static let shared = CrossmixAnalyzer()

    private var memory: [String: TrackAnalysis] = [:]
    private var inFlight: [String: Task<TrackAnalysis?, Never>] = [:]

    private var cacheFolder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appending(path: "crossmix_analysis", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func cached(for trackID: String) -> TrackAnalysis? {
        if let hit = memory[trackID] { return hit }
        let file = cacheFile(for: trackID)
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode(TrackAnalysis.self, from: data) else { return nil }
        memory[trackID] = decoded
        return decoded
    }

    func warm(_ tracks: [Track]) {
        for track in tracks {
            guard cached(for: track.id) == nil, inFlight[track.id] == nil else { continue }
            let task = Task<TrackAnalysis?, Never> { await self.analyze(track) }
            inFlight[track.id] = task
        }
    }

    func analyze(_ track: Track) async -> TrackAnalysis? {
        if let hit = cached(for: track.id) { return hit }
        if let existing = inFlight[track.id] { return await existing.value }

        let task = Task<TrackAnalysis?, Never> { [weak self] in
            guard let self else { return nil }
            let result = await self.compute(track)
            if let result { await self.store(result, for: track.id) }
            await self.clearFlight(for: track.id)
            return result
        }
        inFlight[track.id] = task
        return await task.value
    }

    private func store(_ analysis: TrackAnalysis, for id: String) {
        memory[id] = analysis
        if let data = try? JSONEncoder().encode(analysis) {
            try? data.write(to: cacheFile(for: id), options: .atomic)
        }
    }

    private func clearFlight(for id: String) {
        inFlight[id] = nil
    }

    private func cacheFile(for id: String) -> URL {
        let safe = id.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }
        return cacheFolder.appending(path: String(safe) + ".json")
    }

    private func compute(_ track: Track) async -> TrackAnalysis? {
        guard let net = BeatNet.shared else { return nil }
        let localFile: URL? = await MainActor.run {
            if let dl = Downloads.shared.files[track.id] { return dl }
            if track.source == .file { return ImportedMusic.folder.appending(path: track.location) }
            return nil
        }

        if let localFile {
            return await decodeAndAnalyze(fileURL: localFile, net: net)
        }

        // For remote streams, skip downloading for analysis when Data Saver or Offline mode is active.
        guard !Connection.shared.saving, !Pref.offline.on else { return nil }
        guard let remote = await resolveRemoteURL(track) else { return nil }
        return await downloadAndAnalyze(remoteURL: remote.url, headers: remote.headers, net: net)
    }

    private func resolveRemoteURL(_ track: Track) async -> (url: URL, headers: [String: String])? {
        switch track.source {
        case .audius:
            guard let url = Audius.stream(track.location) else { return nil }
            return (url, [:])
        case .monochrome:
            guard let stream = try? await Monochrome.stream(for: track) else { return nil }
            return (stream.url, [:])
        case .tube:
            guard let sound = try? await YouTubeMusic.sound(for: track, allowHLS: false) else { return nil }
            return (sound.url, sound.headers)
        case .jioSaavn:
            guard let stream = try? await JioSaavn.stream(for: track) else { return nil }
            return (stream.url, stream.headers)
        case .navidrome:
            guard let url = try? Navidrome.streamURL(for: track.location) else { return nil }
            return (url, [:])
        case .webModule:
            guard let stream = try? await CustomModules.shared.stream(for: track) else { return nil }
            return (stream.url, stream.headers)
        default:
            return nil
        }
    }

    private func downloadAndAnalyze(remoteURL: URL, headers: [String: String], net: BeatNet) async -> TrackAnalysis? {
        var req = URLRequest(url: remoteURL, timeoutInterval: 20)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (tmp, resp) = try? await URLSession.shared.download(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        let ext = remoteURL.pathExtension.isEmpty ? "m4a" : remoteURL.pathExtension
        let copy = FileManager.default.temporaryDirectory.appending(path: "cm_\(UUID().uuidString).\(ext)")
        defer { try? FileManager.default.removeItem(at: copy) }
        do {
            try FileManager.default.moveItem(at: tmp, to: copy)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: copy.path)
        if let size = attrs?[.size] as? NSNumber, size.int64Value > 60 * 1024 * 1024 { return nil }
        return await decodeAndAnalyze(fileURL: copy, net: net)
    }

    /// Decodes a local audio file at 22050 Hz mono float PCM using AVAssetReader and runs StreamingTrackAnalyzer.
    func decodeAndAnalyze(fileURL: URL, net: BeatNet) async -> TrackAnalysis? {
        let asset = AVURLAsset(url: fileURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: StreamingTrackAnalyzer.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        let analyzer = StreamingTrackAnalyzer(listener: net)
        // Cap analysis at 12 minutes so huge DJ sets don't exhaust memory.
        let maxSamples: Int64 = Int64(StreamingTrackAnalyzer.sampleRate) * 720
        var fed: Int64 = 0

        while reader.status == .reading && fed < maxSamples {
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var length = 0
            var dataPtr: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPtr)
            if status == kCMBlockBufferNoErr, let ptr = dataPtr, length >= MemoryLayout<Float>.size {
                let count = length / MemoryLayout<Float>.size
                ptr.withMemoryRebound(to: Float.self, capacity: count) { floats in
                    analyzer.feed(UnsafeBufferPointer(start: floats, count: count))
                }
                fed += Int64(count)
            }
        }
        let finished = reader.status == .completed
        reader.cancelReading()
        return analyzer.finish(complete: finished)
    }
}
