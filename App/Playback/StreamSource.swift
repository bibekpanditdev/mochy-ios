import AVFoundation
import Network

/// Plays the user's own files, and full songs from YouTube Music and the open catalogue Audius. All keep playing in the background.
@MainActor
final class StreamSource: MusicSource {
    let playsInBackground = true
    var onEvent: ((SourceEvent) -> Void)?
    /// How one song makes room for the next.
    enum Change: Equatable {
        case cut
        /// Both play together for so many seconds.
        case cross(TimeInterval)
        /// The old one fades out, then the new one fades in.
        case dip(TimeInterval)
        /// Beat- and phrase-aligned DJ transition evaluated through CrossmixDSP on both decks.
        case crossmix(CrossmixPlan)
    }

    private var deck: Deck?
    /// The songs that come next, loading while this one plays.
    private var spares: [Deck] = []
    /// The song that fades out under or before the new one.
    private var leaving: Deck?
    private var fades: Task<Void, Never>?
    /// Pause was pressed and the song is still fading out.
    private var parting = false
    private var rate: Float = 1

    /// The sound itself, for the bars around Poster's cover.
    var tap: StreamTap { deck?.tap ?? Self.silence }
    private static let silence = StreamTap()

    var time: TimeInterval { deck?.time ?? 0 }

    func load(_ track: Track) { load(track, by: .cut) }

    func load(_ track: Track, by change: Change) {
        // A song that is already on its way out just ends.
        let change = parting ? .cut : change
        settle(at: deck?.level ?? 1)
        let before = deck
        if change != .cut, let deck, deck.playing { leaving = deck; deck.onEvent = nil } else { deck?.end() }
        deck = nil
        let ready = spares.first { $0.track.id == track.id && $0.canReuse }
        spares.removeAll { spare in
            // Skips that blend keep the songs after this one ready too.
            if spare !== ready, !Pref.fadeSkips.on { spare.end() }
            return spare === ready || !Pref.fadeSkips.on
        }
        guard let next = ready ?? Deck(track) else {
            leaving?.end(); leaving = nil
            onEvent?(.failed("“\(track.title)” has no valid address."))
            return
        }
        deck = next
        do {
            try applyAudioSession()
        } catch {
            stop()
            onEvent?(.failed("“\(track.title)” could not be played. \(error.localizedDescription)"))
            return
        }
        next.onEvent = { [weak self, weak next] event in
            guard let self, let next, self.deck === next else { return }
            switch event {
            case .failed, .refused: self.stop()
            default: break
            }
            // The song ran out while it was fading into a pause: it stays paused.
            if case .ended = event, self.parting { return self.pause() }
            self.onEvent?(event)
        }
        // In Album mode songs of one album keep the loudness they have next to each other.
        let same = Pref.normalizeMode.text == "Album" && !track.album.isEmpty && before?.track.album == track.album
        next.tap.keep(same ? before?.tap.gain : nil)
        next.setRate(rate)
        onEvent?(.playing(true))
        guard let old = leaving else { return next.start() }
        let from = old.level
        next.level = 0
        switch change {
        case .cut, .cross:
            next.start()
            guard case .cross(let seconds) = change else { return }
            fades = Task { [weak self] in
                guard await Self.over(seconds, { next.level = Self.level($0); old.level = from * Self.level(1 - $0) }) else { return }
                self?.dropLeaving()
            }
        case .dip(let seconds):
            let out = min(seconds / 2, 1.5), into = max(seconds / 2, 0.3)
            old.covered = old.tap.fade(.chosen, over: out, leaving: true)
            fades = Task { [weak self] in
                guard await Self.over(out, { old.level = from * (1 - Self.ease($0)) }) else { return }
                self?.dropLeaving()
                next.start()
                next.covered = next.tap.fade(.chosen, over: into, leaving: false)
                _ = await Self.over(into) { next.level = Self.ease($0) }
            }
        case .crossmix(let plan):
            let baseRate = rate
            let outRate = baseRate * plan.outSpeed
            let inRate = baseRate * plan.inSpeed
            old.level = 1
            next.level = 1
            if plan.inStartMs > 0 { next.seek(to: Double(plan.inStartMs) / 1000.0) }
            old.setRate(outRate)
            next.setRate(inRate)
            // Prime incoming deck DSP before start so silence pre-roll stays muted until entry.
            let initialBeat = plan.inStartBeat
            var initIn = plan.style.evaluate(role: .incoming, beat: initialBeat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, variation: plan.variation)
            initIn.beat = initialBeat
            initIn.beatMs = Float(plan.inMediaPerBeat)
            next.tap.setCrossmix(initIn)
            next.start()
            fades = Task { [weak self] in
                let startWall = Date()
                let beatSec = max(plan.outBeatMs / 1000.0, 0.15) / Double(max(outRate, 0.5))
                let releaseBeat = plan.effectiveLengthBeats + Float(plan.effectiveTailBeats) + 1
                let settleBeat = max(plan.inSettledBeat, releaseBeat)
                var dropped = false
                while !Task.isCancelled {
                    let elapsedBeats = Float(-startWall.timeIntervalSinceNow / beatSec)
                    let beat = plan.inStartBeat + elapsedBeats
                    if !dropped {
                        var outFx = plan.style.evaluate(role: .outgoing, beat: beat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, variation: plan.variation)
                        var inFx = plan.style.evaluate(role: .incoming, beat: beat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, variation: plan.variation)
                        if plan.yieldAmount > 0 {
                            plan.style.yieldVocals(role: .outgoing, beat: beat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, amount: plan.yieldAmount, into: &outFx)
                            plan.style.yieldVocals(role: .incoming, beat: beat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, amount: plan.yieldAmount, into: &inFx)
                        }
                        let hr = CrossmixStyle.headroom(outFx.gain, inFx.gain)
                        outFx.gain *= hr
                        inFx.gain *= hr
                        outFx.beat = beat
                        outFx.beatMs = Float(plan.outBeatMs)
                        inFx.beat = beat
                        inFx.beatMs = Float(plan.inMediaPerBeat)
                        old.tap.setCrossmix(outFx)
                        next.tap.setCrossmix(inFx)
                        if beat >= releaseBeat {
                            dropped = true
                            self?.dropLeaving()
                        }
                    } else {
                        var inFx = plan.style.evaluate(role: .incoming, beat: beat, length: plan.effectiveLengthBeats, swap: plan.effectiveSwapBeat, variation: plan.variation)
                        inFx.beat = beat
                        inFx.beatMs = Float(plan.inMediaPerBeat)
                        next.tap.setCrossmix(inFx)
                    }
                    // Smoothly ease incoming deck tempo back to listener's chosen speed after handover.
                    if beat >= plan.effectiveLengthBeats && abs(inRate - baseRate) > 0.001 {
                        let t = min(max((beat - plan.effectiveLengthBeats) / 4.0, 0), 1)
                        next.setRate(inRate + (baseRate - inRate) * t)
                    }
                    if beat >= settleBeat { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard !Task.isCancelled else { return }
                self?.dropLeaving()
                next.tap.setCrossmix(nil)
                next.setRate(baseRate)
            }
        }
    }

    /// Calls back about 60 times a second with 0 to 1. False when something else took over.
    private static func over(_ seconds: TimeInterval, _ step: @MainActor (Float) -> Void) async -> Bool {
        let start = Date()
        while !Task.isCancelled {
            let t = min(-start.timeIntervalSinceNow / max(seconds, 0.01), 1)
            step(Float(t))
            if t == 1 { return true }
            try? await Task.sleep(for: .milliseconds(16))
        }
        return false
    }

    /// How loud a song is part of the way through a crossfade. Two songs together stay as loud as one.
    static func level(_ t: Float) -> Float { sin(t * .pi / 2) }
    private static func ease(_ t: Float) -> Float { t * t * (3 - 2 * t) }

    /// Gets the next songs ready so they start without a gap.
    func prepare(_ tracks: [Track]) {
        let wanted = tracks.filter { $0.id != deck?.track.id }
        spares.removeAll { spare in
            if wanted.contains(where: { $0.id == spare.track.id }) { return false }
            spare.end()
            return true
        }
        for track in wanted where !spares.contains(where: { $0.track.id == track.id }) {
            if let spare = Deck(track) { spares.append(spare) }
        }
    }

    func applyAudioSession() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: Pref.mixWithOthers.on ? .mixWithOthers : [])
        try AVAudioSession.sharedInstance().setActive(true)
    }

    func play() {
        guard let deck else { return }
        // A call or another app may have taken the session since the last play.
        try? applyAudioSession()
        let from = parting ? deck.level : 0, soft = Pref.fade.on && (parting || !deck.playing)
        settle(at: soft ? from : 1)
        deck.play()
        onEvent?(.playing(true))
        guard soft else { return }
        let length = max(Pref.fadeSeconds.number * Double(1 - from), 0.2)
        if from == 0 { deck.covered = deck.tap.fade(.chosen, over: length, leaving: false) }
        fades = Task { [weak self] in
            if await Self.over(length, { deck.level = from + (1 - from) * Self.ease($0) }) { self?.settle() }
        }
    }

    /// Stops at once.
    func pause() {
        deck?.pause()
        settle()
        onEvent?(.playing(false))
    }

    /// Lets the sound fade away first. The song then waits where it was when Pause was pressed.
    func pauseSoftly() {
        guard Pref.fade.on, let deck, deck.playing, leaving == nil, !parting else { return pause() }
        let back = deck.time, from = deck.level, length = Pref.fadeSeconds.number
        settle(at: from)
        parting = true
        deck.wanted = false
        deck.covered = from > 0.99 && deck.tap.fade(.chosen, over: length, leaving: true)
        onEvent?(.playing(false))
        fades = Task { [weak self] in
            guard await Self.over(length, { deck.level = from * (1 - Self.ease($0)) }) else { return }
            self?.pause()
            deck.seek(to: back)
        }
    }

    func stop() {
        settle()
        deck?.end(); deck = nil
        spares.forEach { $0.end() }; spares = []
    }

    /// Ends every fade that is under way.
    private func settle(at level: Float = 1) {
        fades?.cancel()
        parting = false
        dropLeaving()
        guard let deck else { return }
        _ = deck.tap.fade(.none, over: 0, leaving: true)
        deck.tap.setCrossmix(nil)
        deck.covered = false
        deck.level = level
    }

    private func dropLeaving() {
        leaving?.tap.setCrossmix(nil)
        leaving?.end()
        leaving = nil
    }

    func seek(to seconds: TimeInterval) { deck?.seek(to: seconds) }

    func setRate(_ rate: Float) {
        self.rate = rate
        deck?.setRate(rate)
    }

    /// Takes over changed sound settings while a song plays.
    func soundChanged() {
        let sound = Sound.stored()
        for deck in [deck, leaving].compactMap({ $0 }) + spares { deck.soundChanged(sound) }
    }
}

/// One song in its own player.
@MainActor
private final class Deck {
    let track: Track
    let player: AVPlayer
    let tap = StreamTap()
    var onEvent: ((SourceEvent) -> Void)?
    /// Nil while YouTube is asked where a song is.
    private var item: AVPlayerItem?
    private var finding: Task<Void, Never>?
    /// How long a YouTube song is. An iPhone reads twice that from its file.
    private var length: TimeInterval = 0
    /// What went wrong before the song was needed.
    private var trouble: SourceEvent?
    private var rate: Float = 1
    private var status: NSKeyValueObservation?
    private var endings: [NSObjectProtocol] = []
    private var watch: Any?
    /// Where a seek is heading, shown until the player gets there.
    private var target: TimeInterval?
    fileprivate var wanted = false
    private var told: Set<String> = []
    /// Prevents looping infinitely if both the primary stream and fallback stream fail.
    private var recoveryCount = 0
    private static let maxRecoveries = 2
    private var itemIsHLS = false
    /// Retained 1 MB byte-range loader for `googlevideo.com` streams (prevents mid-song throttling/cutoffs).
    private var chunkedLoader: ChunkedAudioLoader?

    var canReuse: Bool { trouble == nil && item?.status != .failed }
    var playing: Bool { player.rate != 0 }
    /// How far a fade is, 0 to 1.
    var level: Float = 1 { didSet { turn() } }
    /// An effect brings the sound down itself, so the volume only closes the very end.
    var covered = false { didSet { turn() } }
    private func turn() {
        let shown = covered ? min(level * 12, 1) : level
        player.volume = Pref.volumeCurve.on ? pow(shown, Float(Pref.volumeExponent.number)) : shown
    }
    var time: TimeInterval {
        let seconds = target ?? player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    init?(_ track: Track) {
        let downloaded = Downloads.shared.files[track.id]
        let url: URL? = switch track.source {
        case .file: ImportedMusic.folder.appending(path: track.location)
        case .tube, .monochrome, .jioSaavn, .navidrome, .webModule: downloaded
        default: downloaded ?? Audius.stream(track.location)
        }
        let resolvesAsync = track.source == .tube || track.source == .monochrome || track.source == .jioSaavn || track.source == .navidrome || track.source == .webModule
        guard url != nil || resolvesAsync else { return nil }
        self.track = track
        player = AVPlayer()
        // Runs in the background too, unlike the screen's own clock.
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        if let url {
            let item = AVPlayerItem(url: url)
            if track.source == .tube, track.duration > 0 {
                length = track.duration
                item.forwardPlaybackEndTime = CMTime(seconds: track.duration, preferredTimescale: 600)
            }
            use(item)
        } else {
            finding = Task { [weak self] in await self?.find() }
        }
    }

    /// Resolves a streaming URL asynchronously for YouTube Music, JioSaavn, Monochrome FLAC, Navidrome, and custom modules.
    private func find() async {
        do {
            switch track.source {
            case .tube:
                // Optional automatic swap to Monochrome FLAC when Monochrome is ready & ahead in streaming order.
                if Pref.monochromeAutoSwap.on,
                   Pref.sourceOrder.list.first == "Monochrome",
                   Monochrome.isReadyToPlay,
                   let match = try? await Monochrome.bestMatch(for: track),
                   let flac = try? await Monochrome.stream(for: match) {
                    guard !Task.isCancelled else { return }
                    use(makeItem(url: flac.url, headers: [:], length: track.duration, isHLS: false))
                    return
                }
                do {
                    let sound = try await YouTubeMusic.sound(for: track)
                    guard !Task.isCancelled else { return }
                    use(makeItem(url: sound.url, headers: sound.headers, length: sound.length, isHLS: sound.isHLS, contentLength: sound.contentLength), isHLS: sound.isHLS)
                } catch let ytError {
                    guard !Task.isCancelled else { return }
                    // Before falling back to YouTube's embed player, walk other enabled audio providers (JioSaavn -> Monochrome -> Navidrome -> Audius).
                    if let alt = await Self.crossProviderFallback(for: track, excluding: .tube) {
                        guard !Task.isCancelled else { return }
                        Log.write("YouTube unavailable for “\(track.title)” (\(ytError.localizedDescription)); playing via \(alt.source)")
                        use(makeItem(url: alt.url, headers: alt.headers, length: alt.length, isHLS: alt.isHLS, contentLength: alt.contentLength), isHLS: alt.isHLS)
                        return
                    }
                    throw ytError
                }
            case .jioSaavn:
                do {
                    let res = try await JioSaavn.stream(for: track)
                    guard !Task.isCancelled else { return }
                    use(makeItem(url: res.url, headers: res.headers, length: track.duration, isHLS: false))
                } catch let jsError {
                    guard !Task.isCancelled else { return }
                    if let alt = await Self.crossProviderFallback(for: track, excluding: .jioSaavn) {
                        guard !Task.isCancelled else { return }
                        Log.write("JioSaavn unavailable for “\(track.title)” (\(jsError.localizedDescription)); playing via \(alt.source)")
                        use(makeItem(url: alt.url, headers: alt.headers, length: alt.length, isHLS: alt.isHLS, contentLength: alt.contentLength), isHLS: alt.isHLS)
                        return
                    }
                    throw jsError
                }
            case .navidrome:
                let url = try Navidrome.streamURL(for: track.location)
                guard !Task.isCancelled else { return }
                use(makeItem(url: url, headers: [:], length: track.duration, isHLS: false))
            case .monochrome:
                if !Monochrome.isReadyToPlay {
                    if let fallback = await Monochrome.fallbackSound(for: track) {
                        guard !Task.isCancelled else { return }
                        Log.write("Monochrome check not completed; playing “\(track.title)” via \(fallback.source)")
                        use(makeItem(url: fallback.url, headers: fallback.headers, length: fallback.length, isHLS: fallback.isHLS, contentLength: fallback.contentLength), isHLS: fallback.isHLS)
                        return
                    }
                    throw Monochrome.Failure.needsCheck
                }
                do {
                    let stream = try await Monochrome.stream(for: track)
                    guard !Task.isCancelled else { return }
                    use(makeItem(url: stream.url, headers: [:], length: track.duration, isHLS: false))
                } catch let mcError {
                    guard !Task.isCancelled else { return }
                    if let fallback = await Monochrome.fallbackSound(for: track) {
                        guard !Task.isCancelled else { return }
                        Log.write("Monochrome unavailable (\(mcError.localizedDescription)); playing via \(fallback.source)")
                        use(makeItem(url: fallback.url, headers: fallback.headers, length: fallback.length, isHLS: fallback.isHLS, contentLength: fallback.contentLength), isHLS: fallback.isHLS)
                    } else {
                        throw mcError
                    }
                }
            case .webModule:
                let stream = try await CustomModules.shared.stream(for: track)
                guard !Task.isCancelled else { return }
                use(makeItem(url: stream.url, headers: stream.headers, length: track.duration, isHLS: false))
            default:
                break
            }
        } catch let refusal as YouTubeMusic.Refused {
            tell(.refused(refusal.localizedDescription))
        } catch {
            guard !Task.isCancelled else { return }
            fail("“\(track.title)” could not be loaded. \(error.localizedDescription)")
        }
    }

    private func makeItem(url: URL, headers: [String: String], length: TimeInterval, isHLS: Bool, contentLength: Int64? = nil) -> AVPlayerItem {
        chunkedLoader?.cancel()
        chunkedLoader = nil
        let item: AVPlayerItem
        if !isHLS && ChunkedAudioLoader.shouldUseChunked(for: url) {
            let loader = ChunkedAudioLoader(url: url, headers: headers, contentLength: contentLength)
            chunkedLoader = loader
            item = AVPlayerItem(asset: loader.makeAsset())
        } else if headers.isEmpty {
            item = AVPlayerItem(url: url)
        } else {
            item = AVPlayerItem(asset: AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers]))
        }
        self.length = length
        itemIsHLS = isHLS
        if !isHLS, length > 1 {
            item.forwardPlaybackEndTime = CMTime(seconds: length, preferredTimescale: 600)
        }
        if length > 0 {
            onEvent?(.duration(length))
        }
        return item
    }

    private struct FallbackAudio {
        let url: URL
        let headers: [String: String]
        let length: TimeInterval
        let isHLS: Bool
        let contentLength: Int64?
        let source: String
    }

    private static func crossProviderFallback(for track: Track, excluding: SourceKind) async -> FallbackAudio? {
        if excluding != .jioSaavn, let js = await JioSaavn.fallbackStream(for: track) {
            return FallbackAudio(url: js.url, headers: js.headers, length: js.length, isHLS: false, contentLength: nil, source: "JioSaavn")
        }
        if excluding != .tube, YouTubeMusic.allowed, let yt = try? await YouTubeMusic.sound(for: track) {
            return FallbackAudio(url: yt.url, headers: yt.headers, length: yt.length > 0 ? yt.length : track.duration, isHLS: yt.isHLS, contentLength: yt.contentLength, source: "YouTube Music")
        }
        if excluding != .monochrome, Monochrome.isReadyToPlay,
           let match = try? await Monochrome.bestMatch(for: track),
           let flac = try? await Monochrome.stream(for: match) {
            return FallbackAudio(url: flac.url, headers: [:], length: match.duration > 0 ? match.duration : track.duration, isHLS: false, contentLength: nil, source: "Monochrome FLAC")
        }
        if excluding != .navidrome, let nd = await Navidrome.fallbackStream(for: track) {
            return FallbackAudio(url: nd.url, headers: [:], length: nd.length > 0 ? nd.length : track.duration, isHLS: false, contentLength: nil, source: "Navidrome")
        }
        if excluding != .audius, Audius.allowed, let audiusURL = await audiusFallback(for: track) {
            return FallbackAudio(url: audiusURL, headers: [:], length: track.duration, isHLS: false, contentLength: nil, source: "Audius")
        }
        return nil
    }

    private static func audiusFallback(for track: Track) async -> URL? {
        let firstArtist = track.artist == "Unknown artist" ? "" : (track.artist.split(separator: ",").first.map(String.init) ?? track.artist)
        let q = "\(track.title) \(firstArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let hits = try? await Audius.songs(q) else { return nil }
        let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
        guard let pick = SongList.match(wanted, in: hits) ?? hits.first else { return nil }
        return Audius.stream(pick.location)
    }

    /// Retries with an alternate client / provider if AVPlayer fails or drops mid-stream, resuming from `resumeAt` when possible.
    private func handleItemFailure(_ reason: String, eventDetail: String, resumeAt: TimeInterval = 0) {
        Log.write("Stream item failed for “\(track.title)” (\(track.source.rawValue)) at \(Int(resumeAt))s: \(reason)\(eventDetail.isEmpty ? "" : " [\(eventDetail)]")")
        let recoverable: Set<SourceKind> = [.tube, .audius, .monochrome, .jioSaavn, .navidrome]
        guard recoveryCount < Self.maxRecoveries, recoverable.contains(track.source) else {
            fail("“\(track.title)” could not be played. \(reason)")
            return
        }
        recoveryCount += 1
        let attempt = recoveryCount
        if resumeAt > 2 { target = resumeAt }
        status = nil
        endings.forEach { NotificationCenter.default.removeObserver($0) }
        endings = []
        finding?.cancel()
        finding = Task { [weak self] in
            guard let self else { return }
            switch self.track.source {
            case .tube:
                if attempt == 1 {
                    YouTubeMusic.resetVisitor()
                    if let alt = try? await YouTubeMusic.sound(for: self.track, skipPrimaryClient: true) {
                        guard !Task.isCancelled else { return }
                        Log.write("Retrying “\(self.track.title)” via fallback YouTube client\(alt.isHLS ? " (HLS)" : "")")
                        self.use(self.makeItem(url: alt.url, headers: alt.headers, length: alt.length, isHLS: alt.isHLS, contentLength: alt.contentLength), isHLS: alt.isHLS)
                        return
                    }
                }
                if let fallback = await Self.crossProviderFallback(for: self.track, excluding: .tube) {
                    guard !Task.isCancelled else { return }
                    Log.write("Retrying “\(self.track.title)” via \(fallback.source) fallback")
                    self.use(self.makeItem(url: fallback.url, headers: fallback.headers, length: fallback.length, isHLS: fallback.isHLS, contentLength: fallback.contentLength), isHLS: fallback.isHLS)
                    return
                }
            case .audius, .jioSaavn, .navidrome:
                if let fallback = await Self.crossProviderFallback(for: self.track, excluding: self.track.source) {
                    guard !Task.isCancelled else { return }
                    Log.write("\(self.track.source.rawValue) stream failed for “\(self.track.title)”; switched to \(fallback.source)")
                    self.use(self.makeItem(url: fallback.url, headers: fallback.headers, length: fallback.length, isHLS: fallback.isHLS, contentLength: fallback.contentLength), isHLS: fallback.isHLS)
                    return
                }
            case .monochrome:
                if let fallback = await Monochrome.fallbackSound(for: self.track) {
                    guard !Task.isCancelled else { return }
                    Log.write("Monochrome stream failed for “\(self.track.title)”; switched to \(fallback.source)")
                    self.use(self.makeItem(url: fallback.url, headers: fallback.headers, length: fallback.length, isHLS: fallback.isHLS, contentLength: fallback.contentLength), isHLS: fallback.isHLS)
                    return
                }
            default:
                break
            }
            guard !Task.isCancelled else { return }
            self.fail("“\(self.track.title)” could not be played. \(reason)")
        }
    }

    private func use(_ item: AVPlayerItem, isHLS: Bool = false) {
        self.item = item
        self.itemIsHLS = isHLS
        let track = track
        let whole = Connection.shared.saving ? "Off" : Pref.preloadWhole.text
        if !isHLS, whole == "Always" || whole == "Wi-Fi" && !Connection.shared.metered { item.preferredForwardBufferDuration = track.duration }
        if !isHLS {
            let attach = tap
            let song = item
            Task { await attach.attach(to: song) }
        }
        status = item.observe(\.status) { [weak self] item, _ in
            let itemID = ObjectIdentifier(item)
            let failed = item.status == .failed
            let reason = item.error?.localizedDescription ?? ""
            let length = item.duration.seconds
            let logEvent = item.errorLog()?.events.last
            let eventDetail = logEvent.map { "code=\($0.errorStatusCode) \($0.errorDomain) \($0.errorComment ?? "")" } ?? ""
            Task { @MainActor in
                guard let self, self.item.map(ObjectIdentifier.init) == itemID else { return }
                if failed { self.handleItemFailure(reason, eventDetail: eventDetail, resumeAt: self.time) }
                else if (track.source == .file || isHLS), length.isFinite, length > 0 { self.onEvent?(.duration(length)) }
            }
        }
        let center = NotificationCenter.default
        endings.forEach { center.removeObserver($0) }
        endings = [
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent?(.ended) }
            },
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
                let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "The connection was lost."
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // Recover both initial failures and mid-song stream drops (e.g., googlevideo cutoff) by renewing from current position.
                    if self.recoveryCount < Self.maxRecoveries {
                        self.handleItemFailure(err, eventDetail: "failedToPlayToEnd", resumeAt: self.time)
                    } else {
                        self.fail("The connection was lost while playing “\(track.title)”.")
                    }
                }
            },
        ]
        dress()
        player.replaceCurrentItem(with: item)
        // The song was started, or moved, before it was found.
        if let target { seek(to: target) }
        if wanted { play() }
    }

    private func fail(_ message: String) { tell(.failed(message)) }

    private func tell(_ event: SourceEvent) {
        guard told.insert("failed").inserted else { return }
        trouble = event
        onEvent?(event)
    }

    private func check() {
        let read = item?.duration.seconds ?? 0
        let length = self.length > 0 ? self.length : read.isFinite && read > 0 ? read : track.duration
        guard wanted, length > 0 else { return }
        onEvent?(.moved)
        let left = (length - time) / Double(max(rate, 0.1))
        if left > 0, left < max(Pref.preloadSeconds.number, Pref.crossfade + 5), told.insert("soon").inserted { onEvent?(.soon) }
        if Pref.crossfade > 0, length > 30, left > 0, left <= Pref.crossfade, told.insert("nearEnd").inserted { onEvent?(.nearEnd) }
        // A silent stretch runs by fast.
        if Pref.skipSilence.on, player.rate != 0 {
            let fast = tap.quiet && left > 3 && time > 0.5
            let next = fast ? 6 : rate
            if player.rate != next { player.rate = next }
        }
    }

    func start() {
        soundChanged(.stored())
        if length > 0 { onEvent?(.duration(length)) }
        play()
        // After this call, because the player may move on to another song.
        if let trouble { Task { onEvent?(trouble) }; return }
        let limit = Pref.skipTimeout.number
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(limit))
            guard let self, self.wanted, self.time == 0, self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            if self.recoveryCount < Self.maxRecoveries, self.item != nil,
               [SourceKind.tube, .audius, .monochrome, .jioSaavn, .navidrome].contains(self.track.source) {
                self.handleItemFailure("Timed out loading stream.", eventDetail: "skipTimeout", resumeAt: self.time)
                try? await Task.sleep(for: .seconds(limit))
                guard self.wanted, self.time == 0, self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            }
            self.fail("“\(self.track.title)” took too long to load.")
        }
    }

    func play() { wanted = true; player.defaultRate = rate; player.play() }
    func pause() { wanted = false; player.pause() }

    func end() {
        onEvent = nil
        wanted = false
        finding?.cancel()
        chunkedLoader?.cancel()
        chunkedLoader = nil
        status = nil
        endings.forEach { NotificationCenter.default.removeObserver($0) }
        endings = []
        if let watch { player.removeTimeObserver(watch); self.watch = nil }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: TimeInterval) {
        target = seconds
        told.subtract(["soon", "nearEnd"])
        guard item != nil else { return }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in
                if let self, self.target == seconds { self.target = nil }
            }
        }
    }

    func setRate(_ rate: Float) {
        self.rate = rate
        player.defaultRate = rate
        if player.rate != 0 { player.rate = rate }
    }

    func soundChanged(_ sound: Sound) {
        tap.set(sound)
        dress()
    }

    private func dress() {
        item?.audioTimePitchAlgorithm = Pref.keepPitch.on ? .timeDomain : .varispeed
        // The iPhone's own spatializer, for surround files and, when asked, for stereo too.
        item?.allowedAudioSpatializationFormats = Pref.surround.on ? .monoStereoAndMultichannel : .multichannel
    }
}

/// Whether the phone is on mobile data, for Data saver and loading ahead.
final class Connection: @unchecked Sendable {
    static let shared = Connection()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var path: NWPath?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock(); self.path = path; self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "connection"))
    }

    var metered: Bool { lock.lock(); defer { lock.unlock() }; return path?.isExpensive ?? false }
    /// Data saver is on and counts right now.
    var saving: Bool { Pref.dataSaver.on && (!Pref.dataSaverMobileOnly.on || metered) }
}
