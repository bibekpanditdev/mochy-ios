import Foundation

extension PlayerModel {
    /// Starts an endless YouTube Music radio around one or more seed songs, ranked through `TasteEngine`
    /// with live mood chips and continuation pagination.
    func startRadio(_ seeds: [Track], name: String, library: Library) async {
        guard let first = seeds.first else { return }
        radioTask?.cancel(); radioTask = nil; radioGeneration &+= 1
        extendTask?.cancel(); extendTask = nil; extendGeneration &+= 1
        let gen = radioGeneration
        radioLoading = true
        defer { if radioGeneration == gen { radioLoading = false } }

        let seedTitle = "\(name) radio"
        let (ranked, chips, continuation, seedVid) = await buildRelatedQueue(around: first, extraSeeds: Array(seeds.dropFirst()), library: library, limit: 45)
        guard radioGeneration == gen else { return }
        var seen = Set(seeds.count == 1 ? [first.id] : [])
        let mix = Array((ranked + (seeds.count > 1 ? seeds : [])).filter { seen.insert($0.id).inserted }.prefix(60))
        guard !mix.isEmpty else { notice = "No similar songs found"; return }

        if seeds.count > 1 {
            play(mix, title: seedTitle)
        } else if current?.id == first.id {
            editQueue { $0.followPreservingManual(with: mix, title: seedTitle) }
        } else {
            play([first] + mix, title: seedTitle)
        }
        radioChips = chips
        activeChip = chips.first(where: \.selected)?.title ?? chips.first?.title
        radioContinuation = continuation
        radioSeedVideoId = seedVid
        notice = "Radio started"
    }

    /// Background Up Next population triggered automatically whenever the user taps a standalone song
    /// (Search, Home Quick Picks, Trending, Speed Dial, Random Plays).
    func populateRadio(around seed: Track, title: String) {
        radioTask?.cancel(); radioTask = nil; radioGeneration &+= 1
        extendTask?.cancel(); extendTask = nil; extendGeneration &+= 1
        let gen = radioGeneration
        radioLoading = true
        let seedID = seed.id
        let lib = tasteLibrary
        radioTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.radioGeneration == gen {
                    self.radioLoading = false
                    self.radioTask = nil
                }
            }
            let (ranked, chips, continuation, seedVid) = await self.buildRelatedQueue(around: seed, extraSeeds: [], library: lib, limit: 40)
            guard !Task.isCancelled, self.radioGeneration == gen else { return }
            // Only apply if the user is still listening to the song that triggered this radio.
            guard self.current?.id == seedID else { return }
            if !ranked.isEmpty {
                self.editQueue { $0.followPreservingManual(with: ranked, title: title) }
                if Pref.preloadNext.on, let nextTrack = self.queue.upcoming.first?.track {
                    self.stream.prepare([nextTrack])
                }
            }
            self.radioChips = chips
            self.activeChip = chips.first(where: \.selected)?.title ?? chips.first?.title
            self.radioContinuation = continuation
            self.radioSeedVideoId = seedVid
        }
    }

    /// Applies one of YouTube Music's live Queue Mood Chips (`All`, `Popular`, `Discover`, `Deep cuts`, `Romance`, `Chill`, `Party`, `Workout`, etc.)
    /// without interrupting the currently playing song.
    func applyQueueChip(_ chip: YouTubeMusic.QueueChip) async {
        guard let current, !Pref.offline.on, YouTubeMusic.allowed else { return }
        radioTask?.cancel(); radioTask = nil; radioGeneration &+= 1
        extendTask?.cancel(); extendTask = nil; extendGeneration &+= 1
        let gen = radioGeneration
        radioLoading = true
        defer { if radioGeneration == gen { radioLoading = false } }

        let vid: String
        if let existing = radioSeedVideoId {
            vid = existing
        } else if let resolved = await YouTubeMusic.resolveVideoId(for: current) {
            vid = resolved
        } else {
            vid = current.location
        }
        do {
            let result = try await YouTubeMusic.upNext(videoId: vid, playlistId: chip.playlistId, params: chip.params)
            guard radioGeneration == gen, current.id == self.current?.id else { return }
            let ranked = rankCandidates(result.tracks, seed: current, limit: 35, excludeUpcoming: false)
            guard !ranked.isEmpty else {
                notice = "No songs for \(chip.title)"
                return
            }
            editQueue { $0.followPreservingManual(with: ranked, title: "\(chip.title) · \(current.title)") }
            activeChip = chip.title
            radioContinuation = result.continuation
            radioSeedVideoId = vid
            if !result.chips.isEmpty { radioChips = result.chips }
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Proactively extends Up Next via YouTube Music's continuation token (or fresh Up Next around the tail track)
    /// whenever `<= 3` songs remain, so listening stays seamless and vibe-locked forever.
    func autoExtendQueueIfNeeded() {
        let lib = tasteLibrary
        guard !lib.inMemory,
              Pref.autoplayRadio.on,
              !Pref.offline.on,
              queue.repeatMode == .off,
              queue.upcoming.count <= 3,
              !radioLoading,
              radioTask == nil,
              extendTask == nil,
              let anchor = queue.upcoming.last?.track ?? current,
              anchor.source != .demo else { return }

        let currentContinuation = radioContinuation
        let anchorID = anchor.id
        extendGeneration &+= 1
        let gen = extendGeneration
        extendTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.extendGeneration == gen { self.extendTask = nil } }

            var fetched: [Track] = []
            var nextContinuation: String? = nil
            var chips: [YouTubeMusic.QueueChip] = []

            if YouTubeMusic.allowed {
                if let cont = currentContinuation, !cont.isEmpty,
                   let page = try? await YouTubeMusic.upNext(videoId: "", continuation: cont), !page.tracks.isEmpty {
                    fetched = page.tracks
                    nextContinuation = page.continuation
                    chips = page.chips
                } else if let vid = await YouTubeMusic.resolveVideoId(for: anchor),
                          let res = try? await YouTubeMusic.upNext(videoId: vid), !res.tracks.isEmpty {
                    fetched = res.tracks
                    nextContinuation = res.continuation
                    chips = res.chips
                    if self.radioSeedVideoId == nil { self.radioSeedVideoId = vid }
                }
            }

            if fetched.isEmpty {
                let (fallback, _, _, _) = await self.buildRelatedQueue(around: anchor, extraSeeds: [], library: lib, limit: 20)
                fetched = fallback
            }
            guard !Task.isCancelled, self.extendGeneration == gen else { return }

            let ranked = self.rankCandidates(fetched, seed: anchor, limit: 25, excludeUpcoming: true)
            guard !ranked.isEmpty else { return }
            // Ensure user didn't switch to an unrelated queue while fetching.
            guard self.queue.items.contains(where: { $0.track.id == anchorID }) else { return }
            self.editQueue { $0.appendToTail(ranked) }
            if let nextContinuation { self.radioContinuation = nextContinuation }
            if self.radioChips.isEmpty, !chips.isEmpty {
                self.radioChips = chips
                self.activeChip = chips.first(where: \.selected)?.title ?? chips.first?.title
            }
        }
    }

    /// Safety-net autoplay when a queue reaches `.ended` with zero upcoming items.
    func autoQueueUpNext(after finished: Track, library: Library) async -> Bool {
        guard Pref.autoplayRadio.on, !Pref.offline.on, finished.source != .demo else { return false }
        let (ranked, chips, continuation, seedVid) = await buildRelatedQueue(around: finished, extraSeeds: [], library: library, limit: 25)
        var played = Set(queue.items.map(\.track.id))
        played.insert(finished.id)
        let fresh = ranked.filter { played.insert($0.id).inserted }
        guard !fresh.isEmpty, current?.id == finished.id, !isPlaying else { return false }
        var advanced = false
        editQueue {
            $0.followPreservingManual(with: fresh, title: "\(finished.title) radio")
            advanced = $0.advance(ended: true)
        }
        if !chips.isEmpty {
            radioChips = chips
            activeChip = chips.first(where: \.selected)?.title ?? chips.first?.title
        }
        radioContinuation = continuation
        radioSeedVideoId = seedVid
        return advanced
    }

    // MARK: Core Recommendation Builder

    private func buildRelatedQueue(
        around seed: Track,
        extraSeeds: [Track],
        library: Library,
        limit: Int
    ) async -> (tracks: [Track], chips: [YouTubeMusic.QueueChip], continuation: String?, seedVideoId: String?) {
        var candidates: [Track] = []
        var chips: [YouTubeMusic.QueueChip] = []
        var continuation: String? = nil
        var seedVid: String? = nil

        if seed.source != .demo, !Pref.offline.on {
            // 1. Primary: YouTube Music's real Up Next / Radio (`RDAMVM<vid>`) + Related (`MPTRt...`) blend.
            if YouTubeMusic.allowed, let vid = await YouTubeMusic.resolveVideoId(for: seed) {
                seedVid = vid
                if let up = try? await YouTubeMusic.upNext(videoId: vid) {
                    candidates.append(contentsOf: up.tracks)
                    chips = up.chips
                    continuation = up.continuation

                    // Blend top Related ("You might also like") tracks in parallel if Up Next was short (< 15 songs).
                    if candidates.count < 15, let relId = up.relatedBrowseId,
                       let rel = try? await YouTubeMusic.related(browseId: relId) {
                        candidates.append(contentsOf: rel.songs)
                    }
                }
            }

            // 2. If YouTube Music is off/unreachable, find genuinely related songs by the same artist on JioSaavn -> Audius -> Navidrome
            //    (never random unrelated trending songs!).
            if candidates.count < 5 {
                let primaryArtist = seed.artist == "Unknown artist" ? "" : (seed.artist.split(separator: ",").first.map(String.init) ?? seed.artist)
                if !primaryArtist.isEmpty {
                    if JioSaavn.allowed, let js = try? await JioSaavn.songs(primaryArtist, limit: 20) {
                        candidates.append(contentsOf: js)
                    }
                    if candidates.count < 8, Navidrome.allowed, let nd = try? await Navidrome.songs(primaryArtist, limit: 20) {
                        candidates.append(contentsOf: nd)
                    }
                    if candidates.count < 8, Audius.allowed {
                        let artistId = ([seed] + extraSeeds).first { !$0.artistID.isEmpty && !$0.artistID.hasPrefix("UC") }?.artistID
                        if let artistId, let byArtist = try? await Audius.songs(byArtist: artistId) {
                            candidates.append(contentsOf: byArtist)
                        } else if let byName = try? await Audius.songs(primaryArtist) {
                            candidates.append(contentsOf: byName)
                        }
                    }
                }
            }
        }

        // 3. Only add matching-artist or matching-genre songs from the user's library (never unrelated random library tracks).
        let seedArtists = Set(([seed] + extraSeeds).flatMap { TasteEngine.splitArtists($0.artist) })
        let seedGenres = Set(([seed] + extraSeeds).map { $0.genre.lowercased() }.filter { !$0.isEmpty })
        let localRelated = library.tracks.filter { track in
            guard track.id != seed.id, track.source != .youtube, track.source != .demo, !Pref.hides(track.artist) else { return false }
            let trackArtists = TasteEngine.splitArtists(track.artist)
            if trackArtists.contains(where: { seedArtists.contains($0) }) { return true }
            if !track.genre.isEmpty, seedGenres.contains(track.genre.lowercased()) { return true }
            return false
        }
        if candidates.count < 12 {
            candidates.append(contentsOf: localRelated)
        }

        let ranked = rankCandidates(candidates, seed: seed, limit: limit, excludeUpcoming: false)
        return (ranked, chips, continuation, seedVid)
    }

    private func rankCandidates(_ candidates: [Track], seed: Track, limit: Int, excludeUpcoming: Bool) -> [Track] {
        let signals = TasteSignals.shared
        let profile = TasteEngine.buildProfile(from: tasteLibrary, signals: signals)
        var playedIDs = signals.sessionPlayedIDs
        var playedKeys = Set(signals.sessionPlayedKeys)
        let lockedItems: [QueueItem] = excludeUpcoming
            ? queue.items
            : Array(queue.history) + (queue.current.map { [$0] } ?? []) + queue.upcoming.filter(\.manual)
        for item in lockedItems {
            playedIDs.insert(item.track.id)
            playedKeys.insert(TasteEngine.normalizeKey(title: item.track.title, artist: item.track.artist))
        }
        return TasteEngine.rankUpNext(
            candidates: candidates,
            seed: seed,
            avoidSongIDs: profile.avoidSongIDs,
            avoidKeys: profile.avoidKeys,
            avoidArtists: profile.avoidArtists,
            favoriteArtists: profile.favoriteArtists,
            sessionFinishedArtists: signals.sessionFinishedArtists,
            sessionSkippedArtists: signals.sessionSkippedArtists,
            playedIDs: playedIDs,
            playedKeys: playedKeys,
            limit: limit
        )
    }

    /// A song's name was changed.
    func rename(_ track: Track) {
        editQueue { $0.update(track) }
        nowPlaying.update(self)
        if current?.id == track.id, !lyrics.isSynced { lyrics.load(track) }
    }
}
