import AVFoundation
import MediaToolbox

/// Keeps the last moment of a streamed song, taken on its way to the speaker, for the bars around Poster's cover.
final class StreamTap: @unchecked Sendable {
    private let lock = NSLock()
    private var recent = [Float](repeating: 0, count: Spectrum.size)
    private var place = 0
    private var rate: Float = 44_100
    private var readable = false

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
            prepare: { tap, _, format in
                Unmanaged<StreamTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: nil,
            process: { tap, count, _, buffers, countOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, count, buffers, flagsOut, nil, countOut) == noErr else { return }
                Unmanaged<StreamTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().keep(buffers, Int(countOut.pointee))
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

    private func prepare(_ format: AudioStreamBasicDescription) {
        lock.lock()
        defer { lock.unlock() }
        rate = Float(format.mSampleRate)
        readable = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
    }

    private func keep(_ list: UnsafeMutablePointer<AudioBufferList>, _ count: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        lock.lock()
        defer { lock.unlock() }
        guard readable else { return }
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
            place = (place + 1) % recent.count
        }
    }
}
