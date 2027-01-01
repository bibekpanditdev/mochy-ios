import AVFoundation
import Observation

/// What is playing and what comes next. Owns the queue and hands tracks to a `MusicSource`.
@MainActor @Observable
final class PlayerModel {
    private(set) var queue = PlayQueue()
    private(set) var isPlaying = false
    private(set) var time: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var rate = Float(Pref.speed.number)
    /// The speed while a finger holds a skip button.
    private(set) var boost: Float?
    private(set) var sleepAt: Date?
    var problem: String?
    /// Told in passing, without stopping the user.
    var notice: String?
    /// Live YouTube Music Up Next mood/discovery filter chips (`All`, `Popular`, `Discover`, `Deep cuts`, `Chill`, etc.).
    var radioChips: [YouTubeMusic.QueueChip] = []
    /// Title of the currently selected YouTube Music mood chip, if any.
    var activeChip: String?
    /// True while Up Next radio or a mood chip is refreshing in the background.
    var radioLoading = false
    let lyrics: LyricsModel

    /// The full player is open.
    var expanded = false {
        didSet { if !expanded { pauseIfHidden() } }
    }
    /// The app is on screen.
    var active = true {
        didSet {
            if !active { pauseIfHidden() }
            else if interrupted, !isPlaying, current != nil, source?.playsInBackground == true,
                    !AVAudioSession.sharedInstance().isOtherAudioPlaying {
                resume()
            }
            tick()
            updateTicker()
        }
    }

    @ObservationIgnored let youTube = YouTubeSource()
    @ObservationIgnored let stream = StreamSource()
    @ObservationIgnored private let sources: [SourceKind: MusicSource]
    @ObservationIgnored private var source: MusicSource?
    @ObservationIgnored private let library: Library
    @ObservationIgnored let nowPlaying = NowPlaying()
    @ObservationIgnored private let island = Island()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var sleep: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// A phone call or another app (Reels, YouTube, etc.) paused the music, so it can resume automatically afterwards.
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var resumeTask: Task<Void, Never>?
    /// Turning the volume all the way down paused the music.
    @ObservationIgnored private var muted = false
    @ObservationIgnored private var volume: NSKeyValueObservation?
    @ObservationIgnored private var failures = 0
    /// How long the current song has been heard, for the listening stats.
    @ObservationIgnored private var heard: TimeInterval = 0
    @ObservationIgnored private var heardFrom: Date?
    /// Active CrossMix plan prepared for the outgoing → incoming transition.
    @ObservationIgnored private var crossmixPlan: CrossmixPlan?
    @ObservationIgnored private var crossmixPairID: String?
    @ObservationIgnored private var crossmixTriggered = false
    @ObservationIgnored private var crossmixTask: Task<Void, Never>?
    /// Active YouTube Music radio pagination & background population tasks.
    @ObservationIgnored var radioContinuation: String?
    @ObservationIgnored var radioSeedVideoId: String?
    @ObservationIgnored var radioTask: Task<Void, Never>?
    @ObservationIgnored var extendTask: Task<Void, Never>?
    @ObservationIgnored var radioGeneration = 0
    @ObservationIgnored var extendGeneration = 0
    /// Exposed to `Radio.swift` extension inside the same module.
    var tasteLibrary: Library { library }

    var current: Track? { queue.current?.track }
    var isYouTube: Bool {
        guard let current else { return false }
        return current.source == .youtube && Downloads.shared.files[current.id] == nil
    }
    /// The exact position, for things drawn every frame. `time` moves ten times a second.
    var now: TimeInterval { isPlaying ? source?.time ?? time : time }

    /// How much of the song has played, 0 to 1.
    var played: CGFloat { duration > 0 ? CGFloat(min(max(time / duration, 0), 1)) : 0 }

    init(library: Library) {
        self.library = library
        lyrics = LyricsModel(library: library)
        sources = [.file: stream, .youtube: youTube, .audius: stream, .tube: stream, .monochrome: stream, .jioSaavn: stream, .navidrome: stream, .webModule: stream, .demo: DemoSource()]
        for source in sources.values {
            source.onEvent = { [weak self, weak source] event in
                guard let self, let source, self.source === source else { return }
                self.handle(event)
            }
        }
        nowPlaying.connect(play: { [weak self] in self?.resume() }, pause: { [weak self] in self?.pause() },
                           next: { [weak self] in self?.next() }, previous: { [weak self] in self?.previous() },
                           seek: { [weak self] in self?.seek(to: $0) })
        lyrics.changed = { [weak self] _ in if let self, Pref.notificationLyrics.on || Pref.islandLyrics.on { self.nowPlaying.update(self) } }
        FloatingLyrics.shared.bind(player: self)
        watchAudioSession()
        restore()
    }

    // MARK: Commands

    func play(_ tracks: [Track], at index: Int = 0, title: String, keepShuffle: Bool = false) {
        guard !tracks.isEmpty else { return }
        resumeTask?.cancel(); interrupted = false
        radioTask?.cancel(); radioTask = nil; radioGeneration &+= 1
        extendTask?.cancel(); extendTask = nil; extendGeneration &+= 1
        radioChips = []; activeChip = nil; radioContinuation = nil; radioSeedVideoId = nil; radioLoading = false
        if queue.shuffled, !keepShuffle, !Pref.keepShuffle.on { queue.toggleShuffle() }
        queue.start(tracks, at: index, title: title)
        start(by: skip)
    }

    /// Plays a standalone song (from Search, Home, Quick Picks, or Speed Dial) immediately and fills Up Next
    /// with YouTube Music's real related radio (`RDAMVM`) + mood chips in the background — just like YouTube Music & Mochy.
    func playSong(_ track: Track, title: String? = nil) {
        resumeTask?.cancel(); interrupted = false
        radioTask?.cancel(); radioTask = nil; radioGeneration &+= 1
        extendTask?.cancel(); extendTask = nil; extendGeneration &+= 1
        radioChips = []; activeChip = nil; radioContinuation = nil; radioSeedVideoId = nil
        if queue.shuffled, !Pref.keepShuffle.on { queue.toggleShuffle() }
        let queueTitle = title ?? "\(track.title) radio"
        queue.start([track], at: 0, title: queueTitle)
        start(by: skip, autoExtend: false)
        guard Pref.autoplayRadio.on, !Pref.offline.on, track.source != .demo else { return }
        populateRadio(around: track, title: queueTitle)
    }

    func shufflePlay(_ tracks: [Track], title: String) {
        guard !tracks.isEmpty else { return }
        if !queue.shuffled { queue.toggleShuffle() }
        play(tracks, at: Int.random(in: tracks.indices), title: title, keepShuffle: true)
    }

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        resumeTask?.cancel(); interrupted = false
        guard let source else { return start() }
        if !source.playsInBackground {
            guard active else { return }
            expanded = true
        }
        // At the end of the list, Play starts the last song again.
        if duration > 0, time >= duration - 0.3 { seek(to: 0) }
        source.play()
    }

    /// `now` is for calls and pulled-out headphones: there is no time for a fade.
    func pause(now: Bool = false) {
        if !now { resumeTask?.cancel(); interrupted = false }
        if !now, let stream = source as? StreamSource { stream.pauseSoftly() } else { source?.pause() }
    }

    /// How a song that the user picks takes over.
    private var skip: StreamSource.Change {
        let seconds = Pref.fadeSeconds.number
        return Pref.fadeSkips.on ? .cross(seconds) : Pref.fade.on ? .dip(seconds) : .cut
    }

    /// The songs after this one, as many as skips that blend need.
    private var upcoming: [Track] {
        var peek = queue, found: [Track] = []
        let most = Pref.fadeSkips.on && !Connection.shared.saving ? Int(min(max(Pref.fadeAhead.number, 1), 4)) : 1
        while found.count < most, peek.advance(ended: true), let next = peek.current?.track, sources[next.source] === stream, !found.contains(where: { $0.id == next.id }) { found.append(next) }
        return found
    }

    func next() {
        // Record an early manual skip so the recommendation engine learns what you don't want right now.
        if let skipped = current, !library.inMemory, time > 1.5, time < 25, (duration <= 0 || time < duration * 0.25) {
            TasteSignals.shared.recordSkip(skipped)
        }
        guard queue.advance(ended: false) else { return }
        start(by: skip)
    }

    /// Goes back to the start of the song first, then to the song before it.
    func previous() {
        if time > 3 || !queue.back() { seek(to: 0) } else { start(by: skip) }
    }

    func jump(to item: QueueItem) {
        queue.jump(to: item.id)
        start(by: skip)
    }

    func seek(to seconds: TimeInterval) {
        let target = min(max(seconds, 0), max(duration, 0))
        source?.seek(to: target)
        time = target
        lyrics.follow(target)
        publish()
    }

    func setRate(_ rate: Float) {
        self.rate = rate
        Prefs.shared.set(.speed, Double(rate))
        source?.setRate(rate)
        publish()
    }

    /// Plays slower or faster for a moment. Nil goes back to the speed from the menu.
    func setBoost(_ boost: Float?) {
        self.boost = boost
        source?.setRate(boost ?? rate)
    }

    func cycleRepeat() { queue.repeatMode = queue.repeatMode.next }
    func toggleShuffle() { queue.toggleShuffle() }
    func editQueue(_ change: (inout PlayQueue) -> Void) { change(&queue) }

    func playNext(_ track: Track) {
        if current == nil { play([track], title: track.title) } else { queue.playNext(track) }
    }

    func enqueue(_ track: Track) {
        if current == nil { play([track], title: track.title) } else { queue.enqueue(track) }
    }

    /// A song about to be deleted from the library.
    func forget(_ track: Track) {
        queue.removeAll(trackID: track.id)
        guard current?.id == track.id else { return }
        source?.stop()
        source = nil
        isPlaying = false
        if queue.advance(ended: false), current?.id != track.id {
            queue.removeAll(trackID: track.id)
        } else {
            queue = PlayQueue()
            expanded = false
        }
        time = 0
        duration = current?.duration ?? 0
        lyrics.load(current)
        updateTicker()
        publish()
    }

    /// Pauses after a number of minutes; nil turns the timer off.
    func sleep(after minutes: Int?) {
        sleep?.cancel()
        sleepAt = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        guard let minutes else { return }
        sleep = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled, let self else { return }
            self.sleepAt = nil
            self.pause()
        }
    }

    // MARK: Playing

    private func start(by change: StreamSource.Change = .cut, autoExtend: Bool = true) {
        noteListening()
        guard let track = current else { return }
        let next = (track.source == .youtube && Downloads.shared.files[track.id] != nil) ? stream : sources[track.source]
        if source !== next { source?.stop() }
        source = next
        time = 0
        duration = track.duration
        lyrics.load(track)
        guard let next else { return }
        if !next.playsInBackground {
            // Reached while the app is in the background: wait here until the user comes back.
            guard active else {
                source?.stop()
                source = nil
                isPlaying = false
                updateTicker()
                publish()
                return
            }
            expanded = true
        }
        next.setRate(rate)
        if let stream = next as? StreamSource {
            stream.load(track, by: change)
            if Pref.fadeSkips.on, Pref.preloadNext.on { stream.prepare(upcoming) }
        } else { next.load(track) }
        library.recordPlay(track)
        if !library.inMemory { TasteSignals.shared.recordStarted(track) }
        ScrobbleManager.shared.updateNowPlaying(track)
        Log.write("Playing \(track.source.rawValue) song, \(track.format.isEmpty ? "stream" : track.format)")
        prepareCrossmix()
        if autoExtend { autoExtendQueueIfNeeded() }
        publish()
        saveQueue()
    }

    private func prepareCrossmix() {
        crossmixTask?.cancel()
        crossmixPlan = nil
        crossmixPairID = nil
        crossmixTriggered = false
        guard Pref.transition.text == "CrossMix", let outTrack = current, source === stream else { return }
        var peek = queue
        guard peek.advance(ended: true), let inTrack = peek.current?.track, sources[inTrack.source] === stream else { return }
        if Pref.gaplessAlbums.on, !outTrack.album.isEmpty, outTrack.album == inTrack.album, outTrack.artist == inTrack.artist { return }
        let pairKey = "\(outTrack.id)->\(inTrack.id)"
        crossmixPairID = pairKey
        let outLyrics = library.lyrics(for: outTrack.id)
        let inLyrics = library.lyrics(for: inTrack.id)
        let settings = CrossmixSettings.stored()
        let outDurMs = Int64(max(duration, outTrack.duration) * 1000)
        let inDurMs = Int64(inTrack.duration * 1000)
        crossmixTask = Task { [weak self] in
            async let outA = CrossmixAnalyzer.shared.analyze(outTrack)
            async let inA = CrossmixAnalyzer.shared.analyze(inTrack)
            let (oa, ia) = await (outA, inA)
            guard !Task.isCancelled else { return }
            let plan = CrossmixPlanner.plan(
                outgoing: CrossmixTrackInput(mediaId: outTrack.id, durationMs: outDurMs, analysis: oa, lyrics: outLyrics),
                incoming: CrossmixTrackInput(mediaId: inTrack.id, durationMs: inDurMs, analysis: ia, lyrics: inLyrics),
                settings: settings
            )
            await MainActor.run {
                guard let self, self.crossmixPairID == pairKey else { return }
                self.crossmixPlan = plan
            }
        }
    }

    private func checkCrossmixTrigger() {
        guard Pref.transition.text == "CrossMix", isPlaying, !crossmixTriggered, source === stream,
              let outTrack = current, duration > 20 else { return }
        var peek = queue
        guard peek.advance(ended: true), let inTrack = peek.current?.track, sources[inTrack.source] === stream else { return }
        if Pref.gaplessAlbums.on, !outTrack.album.isEmpty, outTrack.album == inTrack.album, outTrack.artist == inTrack.artist { return }
        let currentMs = Int64(now * 1000)
        let durMs = Int64(duration * 1000)
        let pairKey = "\(outTrack.id)->\(inTrack.id)"
        let plan: CrossmixPlan
        if let ready = crossmixPlan, crossmixPairID == pairKey {
            plan = ready
        } else if durMs - currentMs <= 10_000 {
            // Analysis still running or skipped under Data Saver: fall back to lyrics/envelope blend.
            plan = CrossmixPlanner.plan(
                outgoing: CrossmixTrackInput(mediaId: outTrack.id, durationMs: durMs, analysis: nil, lyrics: library.lyrics(for: outTrack.id)),
                incoming: CrossmixTrackInput(mediaId: inTrack.id, durationMs: Int64(inTrack.duration * 1000), analysis: nil, lyrics: library.lyrics(for: inTrack.id)),
                settings: CrossmixSettings.stored()
            )
        } else {
            return
        }
        let triggerMs = plan.outStartMs + Int64(Double(plan.inStartBeat) * plan.outBeatMs)
        guard currentMs >= max(triggerMs, 0), durMs - currentMs <= CrossmixPlanner.maxLeadMs + 5_000 else { return }
        crossmixTriggered = true
        let remainingPreRoll = max(Float(Double(plan.outStartMs - currentMs) / max(plan.outBeatMs, 100.0)), 0)
        let adjusted = plan.withMaxPreRollBeats(remainingPreRoll)
        Log.write("CrossMix: \(adjusted.style.label)\(adjusted.beatMatched ? " (beat-matched)" : "")")
        queue = peek
        start(by: .crossmix(adjusted))
    }

    /// Writes down how long the last song was heard.
    private func noteListening() {
        if let from = heardFrom { heard -= from.timeIntervalSinceNow; heardFrom = isPlaying ? Date() : nil }
        if heard >= 5, let last = heardTrack {
            let started = Date(timeIntervalSinceNow: -heard)
            library.recordListening(last, seconds: min(heard, 4 * 3600))
            if !library.inMemory, heard >= max(last.duration * 0.45, 30) {
                TasteSignals.shared.recordCompleted(last)
            }
            ListenBrainz.submit(last, seconds: heard, at: started)
            ScrobbleManager.shared.scrobble(last, heard: heard, startedAt: started)
        }
        heard = 0
        heardTrack = current
    }
    @ObservationIgnored private var heardTrack: Track?

    // MARK: Between two starts of the app

    private func saveQueue() {
        guard Pref.saveQueue.on, !library.inMemory else { return }
        let near = queue.items.dropFirst(max(queue.index - 20, 0)).prefix(200)
        UserDefaults.standard.set(near.map(\.track.id), forKey: "lastQueue")
        UserDefaults.standard.set(min(queue.index, 20), forKey: "lastIndex")
        UserDefaults.standard.set(queue.title, forKey: "lastTitle")
        library.add(near.map(\.track))
    }

    /// Brings back the last queue, paused at the start of its song.
    private func restore() {
        guard Pref.saveQueue.on, !library.inMemory, let ids = UserDefaults.standard.stringArray(forKey: "lastQueue") else { return }
        let index = UserDefaults.standard.integer(forKey: "lastIndex")
        guard ids.indices.contains(index), let now = library.track(ids[index]) else { return }
        let songs = ids.compactMap(library.track)
        queue.start(songs, at: songs.firstIndex(of: now) ?? 0, title: UserDefaults.standard.string(forKey: "lastTitle") ?? "")
        duration = now.duration
        lyrics.load(now)
    }

    /// A setting changed that the player must follow at once.
    func follow(_ pref: Pref) {
        switch pref {
        case .speed:
            let new = Float(pref.number)
            if new != rate { rate = new; source?.setRate(new); publish() }
        case .mixWithOthers:
            try? stream.applyAudioSession()
        case _ where Pref.sound.contains(pref): stream.soundChanged()
        case .notificationLyrics: nowPlaying.update(self)
        case .islandLyrics, .lockScreenStyle:
            island.update(self)
            nowPlaying.update(self)
            if pref == .islandLyrics, pref.on, !Island.allowed { notice = "Turn on Live Activities for Mochy in the iPhone's Settings, so the lyrics can show on the island." }
        case .floatingLyrics:
            FloatingLyrics.shared.preferenceChanged()
        case .transition, .crossmixStyle, .crossmixLength, .crossmixTempo, .crossmixAlwaysMix, .crossmixStunts:
            prepareCrossmix()
        case .romanize, .romanizeMain: lyrics.load(current)
        case .lyricsPack, .lyricsOff, .offline: if lyrics.state == .none || lyrics.state == .failed { lyrics.load(current) }
        default: break
        }
    }

    private func pauseIfHidden() {
        if let source, !source.playsInBackground { source.pause() }
    }

    private func handle(_ event: SourceEvent) {
        switch event {
        case .playing(let playing):
            // A slow embed may start after its view was closed.
            if playing, let source, !source.playsInBackground, !(expanded && active) { return source.pause() }
            isPlaying = playing
            if playing { failures = 0; if heardFrom == nil { heardFrom = Date() }; if heardTrack == nil { heardTrack = current } }
            else if let from = heardFrom { heard -= from.timeIntervalSinceNow; heardFrom = nil }
        case .duration(let seconds):
            duration = seconds
            if let current { library.setDuration(seconds, for: current) }
        case .ended:
            isPlaying = false
            if queue.advance(ended: true) {
                start()
            } else {
                let finished = current
                noteListening()
                if let finished, queue.repeatMode == .off, Pref.autoplayRadio.on, !Pref.offline.on, finished.source != .demo {
                    let lib = library
                    Task { [weak self] in
                        guard let self else { return }
                        if await self.autoQueueUpNext(after: finished, library: lib), self.current?.id != finished.id {
                            self.start()
                        }
                    }
                }
            }
        case .soon:
            if Pref.preloadNext.on { stream.prepare(upcoming) }
        case .nearEnd:
            var peek = queue
            guard peek.advance(ended: true), let next = peek.current?.track, sources[next.source] === stream else { break }
            // An album without gaps stays whole.
            if Pref.gaplessAlbums.on, let now = current, !now.album.isEmpty, now.album == next.album, now.artist == next.artist { break }
            queue = peek
            return start(by: .cross(Pref.crossfade))
        case .moved:
            if !active, Pref.notificationLyrics.on || Pref.islandLyrics.on || Pref.floatingLyrics.on, let source {
                lyrics.follow(source.time)
                island.update(self)
                FloatingLyrics.shared.update(self)
            }
            checkCrossmixTrigger()
            return
        case .refused(let message):
            guard let track = current, track.source == .tube else { return handle(.failed(message)) }
            Log.write("\(message) Trying YouTube's own player")
            queue.replaceCurrent(with: track.video)
            return start()
        case .failed(let message):
            isPlaying = false
            failures += 1
            Log.write("Could not play: \(message)")
            // Skips a song that won't play, but not through a whole list when the connection is gone.
            if !Pref.dontSkipOnFailure.on, failures < 3, queue.index + 1 < queue.items.count, queue.advance(ended: false) {
                notice = message + " Playing the next one."
                return start()
            }
            failures = 0
            problem = message
        }
        updateTicker()
        publish()
    }

    /// Tells the lock screen, the island, PiP floating lyrics, and Discord Rich Presence.
    private func publish() {
        nowPlaying.update(self)
        island.update(self)
        FloatingLyrics.shared.update(self)
        DiscordRPC.shared.update(track: current, isPlaying: isPlaying, position: time, rate: rate)
    }

    private func tick() {
        guard let source else { return }
        time = source.time
        lyrics.follow(time)
        island.update(self)
        FloatingLyrics.shared.update(self)
        checkCrossmixTrigger()
    }

    /// Moves the seek bar and the lyrics, only while someone can see them.
    private func updateTicker() {
        ticker?.cancel()
        guard isPlaying, active else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func watchAudioSession() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                let reason = (note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt).flatMap(AVAudioSession.InterruptionReason.init(rawValue:))
                MainActor.assumeIsolated {
                    guard let self, self.source?.playsInBackground == true else { return }
                    if type == .began {
                        self.resumeTask?.cancel()
                        guard reason != .appWasSuspended else { return }
                        if self.isPlaying { self.interrupted = true }
                        self.pause(now: true)
                    } else if type == .ended, self.interrupted {
                        self.resumeTask?.cancel()
                        if options.contains(.shouldResume) {
                            self.resume()
                        } else {
                            // Apps like Instagram Reels and YouTube often end an interruption without setting .shouldResume.
                            self.resumeTask = Task { [weak self] in
                                try? await Task.sleep(for: .milliseconds(350))
                                guard !Task.isCancelled, let self, self.interrupted, !self.isPlaying,
                                      !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }
                                self.resume()
                            }
                        }
                    }
                }
            },
            center.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt)
                    .flatMap(AVAudioSession.SilenceSecondaryAudioHintType.init(rawValue:))
                MainActor.assumeIsolated {
                    guard let self, self.source?.playsInBackground == true else { return }
                    if type == .begin {
                        self.resumeTask?.cancel()
                        if self.isPlaying { self.interrupted = true; self.pause(now: true) }
                    } else if type == .end, self.interrupted, !self.isPlaying, !AVAudioSession.sharedInstance().isOtherAudioPlaying {
                        self.resume()
                    }
                }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
                MainActor.assumeIsolated {
                    StageStore.shared.refreshRoute()
                    // Headphones pulled out: stop before the speaker takes over.
                    if reason == .oldDeviceUnavailable { self?.pause(now: true) }
                    let wireless: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .carAudio]
                    if reason == .newDeviceAvailable, Pref.resumeOnBluetooth.on, let self, self.current != nil, !self.isPlaying, !self.isYouTube,
                       AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { wireless.contains($0.portType) }) { self.resume() }
                }
            },
        ]
        volume = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let level = change.newValue else { return }
            Task { @MainActor in
                guard let self, Pref.pauseWhenMuted.on, !self.isYouTube else { return }
                if level == 0, self.isPlaying { self.muted = true; self.pause(now: true) }
                else if level > 0, self.muted { self.muted = false; self.resume() }
            }
        }
    }
}
