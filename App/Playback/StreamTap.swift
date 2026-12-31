import AVFoundation
import MediaToolbox

/// Sits between a song and the speaker: it applies the Audio Lab's settings and keeps the last moment for the bars around Poster's cover.
final class StreamTap: @unchecked Sendable {
    private let lock = NSLock()
    private var recent = [Float](repeating: 0, count: Spectrum.size)
    private var place = 0
    private var rate: Float = 44_100
    private var readable = false
    private var shaper: SoundShaper?
    private var sound = Sound.stored()
    private var changed = true
    private var stageHandle: UnsafeMutableRawPointer?
    private var stageVersion: UInt64 = 0
    private var mixerHandle: UnsafeMutableRawPointer?
    private var crossmixDSP: CrossmixDSP?
    private var spareSide: UnsafeMutablePointer<Float>?
    private var spareSize = 0
    private var kept: Float?
    /// How long the song has been silent, in samples.
    private var hush = 0

    deinit {
        spareSide?.deallocate()
        if let stageHandle { mochy_stage_destroy(stageHandle) }
        if let mixerHandle { mochy_fx_destroy(mixerHandle) }
    }

    func stageLevels() -> [Float]? {
        lock.lock(); defer { lock.unlock() }
        guard let stageHandle else { return nil }
        var out = [Float](repeating: 0, count: Int(MOCHY_STAGE_KIND_COUNT))
        mochy_stage_levels(stageHandle, &out)
        return out
    }

    /// Sets live per-deck CrossMix EQ/filter/echo/gain parameters during a CrossMix transition.
    func setCrossmix(_ params: CrossmixFxParams?) {
        lock.lock()
        crossmixDSP?.set(params)
        lock.unlock()
    }

    /// The song has made no sound for a second.
    var quiet: Bool { lock.lock(); defer { lock.unlock() }; return Float(hush) > rate }

    /// The song's own rate. Nil before it is known.
    var sampleRate: Double? { lock.lock(); defer { lock.unlock() }; return readable ? Double(rate) : nil }

    /// How much louder this song is played than it is.
    var gain: Float? { lock.lock(); defer { lock.unlock() }; return shaper?.even }
    /// Plays with the gain of the song before.
    func keep(_ gain: Float?) { lock.lock(); kept = gain; shaper?.kept = gain; lock.unlock() }

    /// Lays an effect over the fade that starts now. False when there is none, so the volume has to do it.
    func fade(_ effect: FadeEffect, over seconds: TimeInterval, leaving: Bool) -> Bool {
        lock.lock()
        let rate = rate, usable = readable && shaper != nil && effect != .none && (leaving || effect.opens)
        lock.unlock()
        // Made outside of the lock: the audio thread must not wait for memory.
        let run = usable ? FadeRun(effect, seconds: seconds, rate: rate, leaving: leaving) : nil
        lock.lock()
        shaper?.fade = run
        lock.unlock()
        return usable
    }

    func set(_ sound: Sound) {
        lock.lock()
        defer { lock.unlock() }
        guard sound != self.sound else { return }
        self.sound = sound
        changed = true
    }

    /// The newest sound in order, and its sample rate. Nil before the first sound.
    func latest() -> (mono: [Float], rate: Float)? {
        lock.lock()
        defer { lock.unlock() }
        guard readable else { return nil }
        return (Array(recent[place...] + recent[..<place]), rate)
    }

    @MainActor func attach(to item: AVPlayerItem) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first, let tap = make() else { return }
        let input = AVMutableAudioMixInputParameters(track: track)
        input.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [input]
        item.audioMix = mix
    }

    private func make() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<StreamTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, most, format in
                Unmanaged<StreamTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee, most: Int(most))
            },
            unprepare: nil,
            process: { tap, count, _, buffers, countOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, count, buffers, flagsOut, nil, countOut) == noErr else { return }
                Unmanaged<StreamTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().pass(buffers, Int(countOut.pointee))
            })
        // Xcode 26 hands the tap over already managed.
        #if compiler(>=6.2)
        var tap: MTAudioProcessingTap?
        #else
        var tap: Unmanaged<MTAudioProcessingTap>?
        #endif
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr else {
            Unmanaged.passUnretained(self).release()
            return nil
        }
        #if compiler(>=6.2)
        return tap
        #else
        return tap?.takeRetainedValue()
        #endif
    }

    private func prepare(_ format: AudioStreamBasicDescription, most: Int) {
        lock.lock()
        defer { lock.unlock() }
        rate = Float(format.mSampleRate)
        readable = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        shaper = SoundShaper(rate: max(rate, 8000))
        shaper?.kept = kept
        if let old = stageHandle { mochy_stage_destroy(old) }
        if let old = mixerHandle { mochy_fx_destroy(old) }
        let sr = Int32(max(rate, 8000))
        stageHandle = mochy_stage_create(sr, 2)
        stageVersion = 0
        mixerHandle = mochy_fx_create(sr, 2)
        crossmixDSP = CrossmixDSP(rate: max(rate, 8000))
        changed = true
        spareSide?.deallocate()
        spareSide = .allocate(capacity: max(most, 1))
        spareSize = most
    }

    private func pass(_ list: UnsafeMutablePointer<AudioBufferList>, _ count: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        lock.lock()
        defer { lock.unlock() }
        guard readable, count > 0 else { return }
        shape(buffers, count)
        var peak: Float = 0
        for frame in max(count - recent.count, 0)..<max(count, 0) {
            var sum: Float = 0
            var channels = 0
            for buffer in buffers {
                guard let sound = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let width = Int(buffer.mNumberChannels)
                for channel in 0..<width { sum += sound[frame * width + channel] }
                channels += width
            }
            recent[place] = sum / Float(max(channels, 1))
            peak = max(peak, abs(recent[place]))
            place = (place + 1) % recent.count
        }
        hush = peak < 0.001 ? hush + count : 0
    }

    private func shape(_ buffers: UnsafeMutableAudioBufferListPointer, _ count: Int) {
        guard let shaper else { return }
        if changed { shaper.set(sound); changed = false }
        guard let first = buffers.first, let left = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        if first.mNumberChannels >= 2 {
            let step = Int(first.mNumberChannels)
            processStereo(left, left + 1, count: count, step: step, shaper: shaper)
        } else if buffers.count >= 2, let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) {
            processStereo(left, right, count: count, step: 1, shaper: shaper)
        } else if let right = spareSide, count <= spareSize {
            // One channel: shape a copy as the other side and play the middle of both.
            right.update(from: left, count: count)
            processStereo(left, right, count: count, step: 1, shaper: shaper)
            for i in 0..<count { left[i] = (left[i] + right[i]) * 0.5 }
        }
    }

    private func processStereo(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, count: Int, step: Int, shaper: SoundShaper) {
        shaper.run(left, right, count: count, step: step)
        if let mixerHandle {
            _ = mochy_fx_process_float(mixerHandle, left, right, Int32(count), Int32(step))
        }
        if let stageHandle {
            let snap = StageAudioSnapshot.shared.read()
            if snap.version != stageVersion {
                stageVersion = snap.version
                snap.params.withUnsafeBufferPointer { buf in
                    if let base = buf.baseAddress { mochy_stage_set_params(stageHandle, base, Int32(buf.count)) }
                }
            }
            if snap.enabled {
                _ = mochy_stage_process_float(stageHandle, left, right, Int32(count), Int32(step))
            }
        }
        crossmixDSP?.run(left, right, count: count, step: step)
    }
}
