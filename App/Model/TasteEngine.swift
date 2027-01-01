import Foundation
import Observation

/// Persistent negative & positive listening signals (early skips, "Don't recommend", and live session vibe).
/// Modeled on `ListeningSignals` + `NotRecommended` in `realidkroo/Mochy-Music`, extended with live session tracking.
@MainActor @Observable
final class TasteSignals {
    static let shared = TasteSignals()

    struct SkipEvent: Codable, Equatable {
        let trackID: String
        let normalizedKey: String
        let artists: [String]
        let date: Date
    }

    private static let skipsKey = "mochyTasteSkipsV1"
    private static let notRecKey = "mochyNotRecommendedSongsV1"
    private static let skipRetentionDays: TimeInterval = 14 * 86_400
    private static let skipSongCooldownDays: TimeInterval = 7 * 86_400

    private(set) var skips: [SkipEvent] = []
    private(set) var notRecommended: Set<String> = []
    private(set) var notRecommendedKeys: Set<String> = []

    /// Live listening session signals (in-memory, resets on relaunch so every session adapts freshly).
    private(set) var sessionFinishedArtists: [String: Int] = [:]
    private(set) var sessionSkippedArtists: [String: Int] = [:]
    private(set) var sessionPlayedKeys: [String] = []
    private(set) var sessionPlayedIDs: Set<String> = []

    private init() {
        load()
    }

    func recordSkip(_ track: Track, now: Date = Date()) {
        guard track.source != .demo else { return }
        let key = TasteEngine.normalizeKey(title: track.title, artist: track.artist)
        let artists = TasteEngine.splitArtists(track.artist)
        skips.append(SkipEvent(trackID: track.id, normalizedKey: key, artists: artists, date: now))
        pruneSkips(now: now)
        for a in artists { sessionSkippedArtists[a, default: 0] += 1 }
        save()
    }

    func recordCompleted(_ track: Track) {
        guard track.source != .demo else { return }
        let key = TasteEngine.normalizeKey(title: track.title, artist: track.artist)
        rememberPlayed(id: track.id, key: key)
        for a in TasteEngine.splitArtists(track.artist) {
            sessionFinishedArtists[a, default: 0] += 1
        }
    }

    func recordStarted(_ track: Track) {
        guard track.source != .demo else { return }
        let key = TasteEngine.normalizeKey(title: track.title, artist: track.artist)
        rememberPlayed(id: track.id, key: key)
    }

    func markNotRecommended(_ track: Track) {
        notRecommended.insert(track.id)
        notRecommendedKeys.insert(TasteEngine.normalizeKey(title: track.title, artist: track.artist))
        save()
    }

    func unmarkNotRecommended(_ track: Track) {
        notRecommended.remove(track.id)
        notRecommendedKeys.remove(TasteEngine.normalizeKey(title: track.title, artist: track.artist))
        save()
    }

    func isNotRecommended(_ track: Track) -> Bool {
        notRecommended.contains(track.id) || notRecommendedKeys.contains(TasteEngine.normalizeKey(title: track.title, artist: track.artist))
    }

    func recentAvoidSongIDs(now: Date = Date()) -> Set<String> {
        let cutoff = now.addingTimeInterval(-Self.skipSongCooldownDays)
        var out = notRecommended
        for s in skips where s.date >= cutoff { out.insert(s.trackID) }
        return out
    }

    func recentAvoidKeys(now: Date = Date()) -> Set<String> {
        let cutoff = now.addingTimeInterval(-Self.skipSongCooldownDays)
        var out = notRecommendedKeys
        for s in skips where s.date >= cutoff { out.insert(s.normalizedKey) }
        return out
    }

    /// Artists skipped 3+ times over the last 14 days (or 2+ times in the current session) are cooled down.
    func recentAvoidArtists(now: Date = Date()) -> Set<String> {
        let cutoff = now.addingTimeInterval(-Self.skipRetentionDays)
        var counts: [String: Int] = [:]
        for s in skips where s.date >= cutoff {
            for a in s.artists { counts[a, default: 0] += 1 }
        }
        var out = Set(counts.filter { $0.value >= 3 }.keys)
        for (a, c) in sessionSkippedArtists where c >= 2 && (sessionFinishedArtists[a] ?? 0) == 0 {
            out.insert(a)
        }
        return out
    }

    private func rememberPlayed(id: String, key: String) {
        sessionPlayedIDs.insert(id)
        if let idx = sessionPlayedKeys.firstIndex(of: key) { sessionPlayedKeys.remove(at: idx) }
        sessionPlayedKeys.append(key)
        if sessionPlayedKeys.count > 80 { sessionPlayedKeys.removeFirst(sessionPlayedKeys.count - 80) }
    }

    private func pruneSkips(now: Date) {
        let cutoff = now.addingTimeInterval(-Self.skipRetentionDays)
        skips.removeAll { $0.date < cutoff }
        if skips.count > 200 { skips = Array(skips.suffix(200)) }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Self.skipsKey),
           let decoded = try? JSONDecoder().decode([SkipEvent].self, from: data) {
            skips = decoded
            pruneSkips(now: Date())
        }
        if let stored = UserDefaults.standard.stringArray(forKey: Self.notRecKey) {
            for entry in stored {
                let parts = entry.split(separator: "|", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    notRecommended.insert(parts[0])
                    notRecommendedKeys.insert(parts[1])
                } else {
                    notRecommended.insert(entry)
                }
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(skips) {
            UserDefaults.standard.set(data, forKey: Self.skipsKey)
        }
        let packed = Array(notRecommended).prefix(400).map { $0 }
        let packedKeys = Array(notRecommendedKeys).prefix(400).map { "|\($0)" }
        UserDefaults.standard.set(packed + packedKeys, forKey: Self.notRecKey)
    }
}

/// Pure, unit-testable recommendation ranking, time-decay taste profiling, and duplicate/noise filtering.
enum TasteEngine {
    struct Profile {
        /// Tracks heard in the last 90 days (IDs and normalized keys).
        let heardIDs: Set<String>
        let heardKeys: Set<String>
        /// Songs and normalized keys that must never be recommended (skipped / "Don't recommend").
        let avoidSongIDs: Set<String>
        let avoidKeys: Set<String>
        /// Lowercased artist names temporarily cooled down from repeated skips.
        let avoidArtists: Set<String>
        /// Lowercased artist names the user strongly likes (liked tracks or high recent listen weight).
        let favoriteArtists: Set<String>
        /// Best distinct-artist song seeds ranked by exponentially time-decayed listening score + likes.
        let songSeeds: [Track]
        /// Best artist seeds `(name, channelID)` ranked by time-decayed listening weight.
        let topArtists: [(name: String, channelID: String)]
    }

    // MARK: Normalization & Noise Detection

    static func splitArtists(_ raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: ",;&•"))
            .flatMap { $0.components(separatedBy: " feat. ") }
            .flatMap { $0.components(separatedBy: " ft. ") }
            .map { $0.replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && $0 != "unknown artist" && $0 != "youtube music" }
    }

    static func normalizeTitle(_ raw: String) -> String {
        var s = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        // Strip bracketed suffixes like "(Official Video)", "(From ...)", "[4K]", "(Lyrics)", "(Audio)".
        s = s.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
        // Strip trailing dash qualifiers like "- Official Music Video", "- Lyrical", "- Topic".
        s = s.replacing(/\s*[-–—|]\s*(official|lyric|lyrical|audio|video|full song|full video|hd|4k|remix|slowed|sped up|reverb|live|acoustic|cover).*$/, with: "")
        return String(s.filter { $0.isLetter || $0.isNumber })
    }

    /// Canonical `(title|primaryArtist)` fingerprint used to collapse duplicate YouTube/JioSaavn/Monochrome uploads.
    static func normalizeKey(title: String, artist: String) -> String {
        let t = normalizeTitle(title)
        let primary = splitArtists(artist).first.map { String($0.filter { $0.isLetter || $0.isNumber }) } ?? ""
        return primary.isEmpty ? t : "\(t)|\(primary)"
    }

    private static let noisyTags = [
        "slowed", "sped up", "speed up", "nightcore", "8d audio", "8d ", "ringtone",
        "karaoke", "instrumental version", "lofi flip", "bass boosted", "mashup",
        "jukebox", "nonstop", "non-stop", "full album", "1 hour", "1hr", "hour loop",
    ]

    /// True when a candidate looks like an unofficial slowed/sped-up/karaoke/jukebox upload and the seed wasn't one.
    static func isNoisyVariant(title: String, seedTitle: String) -> Bool {
        let lower = title.lowercased()
        let seedLower = seedTitle.lowercased()
        for tag in noisyTags where lower.contains(tag) && !seedLower.contains(tag) {
            return true
        }
        return false
    }

    // MARK: Exponential Time-Decay Taste Profile

    @MainActor
    static func buildProfile(from library: Library, signals: TasteSignals? = nil, now: Date = Date()) -> Profile {
        let activeSignals = signals ?? TasteSignals.shared
        return buildProfile(
            tracks: library.tracks,
            listens: library.listens,
            avoidSongIDs: activeSignals.recentAvoidSongIDs(now: now),
            avoidKeys: activeSignals.recentAvoidKeys(now: now),
            avoidArtists: activeSignals.recentAvoidArtists(now: now),
            now: now
        )
    }

    /// Pure profile builder (unit-testable without SwiftData or UserDefaults).
    static func buildProfile(
        tracks: [Track],
        listens: [Listen],
        avoidSongIDs: Set<String> = [],
        avoidKeys: Set<String> = [],
        avoidArtists: Set<String> = [],
        now: Date = Date()
    ) -> Profile {
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ninetyDaysAgo = now.addingTimeInterval(-90 * 86_400)
        let thirtyDaysAgo = now.addingTimeInterval(-30 * 86_400)

        var songScores: [String: Double] = [:]
        var artistScores: [String: Double] = [:]
        var artistChannels: [String: String] = [:]
        var artistDisplay: [String: String] = [:]
        var heardIDs: Set<String> = []
        var heardKeys: Set<String> = []

        // 1. Time-decayed listening events (14-day half-decay matching upstream Mochy HomeRecommender.kt).
        for listen in listens where listen.date >= ninetyDaysAgo {
            guard let track = byID[listen.track], track.source != .demo else { continue }
            let ageDays = max(now.timeIntervalSince(listen.date) / 86_400.0, 0)
            let completion = track.duration > 20 ? min(max(listen.seconds / track.duration, 0.2), 1.4) : 1.0
            let weight = exp(-ageDays / 14.0) * completion
            songScores[track.id, default: 0] += weight
            heardIDs.insert(track.id)
            heardKeys.insert(normalizeKey(title: track.title, artist: track.artist))

            if listen.date >= thirtyDaysAgo {
                for artist in splitArtists(track.artist) {
                    artistScores[artist, default: 0] += weight * max(listen.seconds, 30)
                    if artistDisplay[artist] == nil {
                        artistDisplay[artist] = track.artist.components(separatedBy: CharacterSet(charactersIn: ",;&")).first?.trimmingCharacters(in: .whitespaces) ?? track.artist
                    }
                    if artistChannels[artist] == nil, track.artistID.hasPrefix("UC") {
                        artistChannels[artist] = track.artistID
                    }
                }
            }
        }

        // 2. Fallback to play counts / lastPlayed & liked boosts for songs with plays recorded.
        var favoriteArtists: Set<String> = []
        for track in tracks where track.source != .demo {
            let key = normalizeKey(title: track.title, artist: track.artist)
            if track.liked {
                songScores[track.id, default: 0] += 1.5
                for a in splitArtists(track.artist) {
                    favoriteArtists.insert(a)
                    artistScores[a, default: 0] += 180
                    if artistDisplay[a] == nil { artistDisplay[a] = track.artist }
                    if artistChannels[a] == nil, track.artistID.hasPrefix("UC") { artistChannels[a] = track.artistID }
                }
            }
            if let last = track.lastPlayed, last >= ninetyDaysAgo {
                heardIDs.insert(track.id)
                heardKeys.insert(key)
                if songScores[track.id] == nil {
                    let ageDays = max(now.timeIntervalSince(last) / 86_400.0, 0)
                    songScores[track.id] = exp(-ageDays / 14.0) * min(Double(max(track.plays, 1)), 5.0) * 0.6
                }
                for a in splitArtists(track.artist) {
                    if artistDisplay[a] == nil { artistDisplay[a] = track.artist }
                    if artistChannels[a] == nil, track.artistID.hasPrefix("UC") { artistChannels[a] = track.artistID }
                    if artistScores[a] == nil { artistScores[a] = Double(max(track.plays, 1)) * 60 }
                }
            }
        }

        // 3. Pick top distinct-artist song seeds (excluding skipped / blocked / AI).
        var seenSeedArtists: Set<String> = []
        var songSeeds: [Track] = []
        for (id, _) in songScores.sorted(by: { $0.value > $1.value }) {
            guard let track = byID[id],
                  !avoidSongIDs.contains(track.id),
                  !avoidKeys.contains(normalizeKey(title: track.title, artist: track.artist)),
                  !Pref.hides(track.artist) else { continue }
            let artists = splitArtists(track.artist)
            guard artists.allSatisfy({ !avoidArtists.contains($0) }) else { continue }
            let primary = artists.first ?? track.id
            if seenSeedArtists.insert(primary).inserted {
                songSeeds.append(track)
                if songSeeds.count >= 8 { break }
            }
        }

        // 4. Top artists ranked by listening weight.
        let topArtists: [(name: String, channelID: String)] = artistScores
            .sorted { $0.value > $1.value }
            .compactMap { lower, _ in
                guard !avoidArtists.contains(lower) else { return nil }
                let display = artistDisplay[lower] ?? lower.capitalized
                guard !Pref.hides(display) else { return nil }
                return (name: display, channelID: artistChannels[lower] ?? "")
            }
            .prefix(10)
            .map { $0 }

        for a in topArtists.prefix(5) {
            favoriteArtists.insert(a.name.lowercased())
        }

        return Profile(
            heardIDs: heardIDs,
            heardKeys: heardKeys,
            avoidSongIDs: avoidSongIDs,
            avoidKeys: avoidKeys,
            avoidArtists: avoidArtists,
            favoriteArtists: favoriteArtists,
            songSeeds: songSeeds,
            topArtists: topArtists
        )
    }

    // MARK: Smart Up Next Queue Ranking (Beats Stock YouTube Music + Mochy)

    /// Cleans, deduplicates, filters Shorts/jukeboxes/skipped items, adapts to live session vibe,
    /// and prevents >2 consecutive songs by the same artist while preserving YouTube Music's core relevance rank.
    static func rankUpNext(
        candidates: [Track],
        seed: Track,
        avoidSongIDs: Set<String> = [],
        avoidKeys: Set<String> = [],
        avoidArtists: Set<String> = [],
        favoriteArtists: Set<String> = [],
        sessionFinishedArtists: [String: Int] = [:],
        sessionSkippedArtists: [String: Int] = [:],
        playedIDs: Set<String> = [],
        playedKeys: Set<String> = [],
        limit: Int = 40
    ) -> [Track] {
        let seedKey = normalizeKey(title: seed.title, artist: seed.artist)
        var seenIDs = playedIDs
        seenIDs.insert(seed.id)
        var seenKeys = playedKeys
        seenKeys.insert(seedKey)

        struct Scored {
            let track: Track
            let primaryArtist: String
            let score: Double
            let originalIndex: Int
            let noisy: Bool
        }

        var scored: [Scored] = []
        scored.reserveCapacity(candidates.count)

        for (idx, track) in candidates.enumerated() {
            guard track.source != .demo,
                  !Pref.hides(track.artist),
                  !avoidSongIDs.contains(track.id),
                  seenIDs.insert(track.id).inserted else { continue }

            // Drop Shorts (< 35s) and giant jukeboxes/podcasts (> 12 min) unless seed itself is long.
            if track.duration > 0 {
                if track.duration < 35 { continue }
                if track.duration > 720 && seed.duration <= 720 { continue }
            }

            let key = normalizeKey(title: track.title, artist: track.artist)
            guard !avoidKeys.contains(key), seenKeys.insert(key).inserted else { continue }

            let artists = splitArtists(track.artist)
            if artists.contains(where: { avoidArtists.contains($0) }) { continue }

            // Base score strongly respects YouTube Music's neural rank order (index 0 = highest).
            var score = 100.0 - Double(idx) * 1.4

            // Demote unofficial slowed/sped-up/lyric/karaoke uploads unless user picked one.
            let noisy = isNoisyVariant(title: track.title, seedTitle: seed.title)
            if noisy {
                score -= 28.0
            }

            // Live session vibe adaptation: reward artists the user finished or likes; penalize artists skipped this session.
            for a in artists {
                if let fin = sessionFinishedArtists[a], fin > 0 {
                    score += min(Double(fin) * 4.5, 11.0)
                }
                if favoriteArtists.contains(a) {
                    score += 3.5
                }
                if let sk = sessionSkippedArtists[a], sk > 0 {
                    score -= Double(sk) * 14.0
                }
            }

            scored.append(Scored(track: track, primaryArtist: artists.first ?? track.id, score: score, originalIndex: idx, noisy: noisy))
        }

        // Stable re-rank by adjusted score.
        let ordered = scored.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.01 { return lhs.score > rhs.score }
            return lhs.originalIndex < rhs.originalIndex
        }

        // Artist flow smoothing: allow at most 2 consecutive tracks by the same primary artist (never 3+ in a row),
        // without ever pulling an unofficial slowed/karaoke variant ahead of clean tracks.
        var pool = ordered
        var result: [Track] = []
        var recentArtists: [String] = []
        result.reserveCapacity(min(pool.count, limit))

        while !pool.isEmpty && result.count < limit {
            let blockedConsecutive: String? = (recentArtists.count >= 2 && recentArtists[recentArtists.count - 1] == recentArtists[recentArtists.count - 2])
                ? recentArtists.last
                : nil

            let chosenIdx: Int
            if let blocked = blockedConsecutive,
               let altIdx = pool.firstIndex(where: { $0.primaryArtist != blocked && !$0.noisy }) {
                chosenIdx = altIdx
            } else {
                chosenIdx = 0
            }
            let picked = pool.remove(at: chosenIdx)
            result.append(picked.track)
            recentArtists.append(picked.primaryArtist)
        }

        return result
    }

    // MARK: Home Shelf Picker (75% Fresh Discovery + 25% Familiar, Artist Diversity Cap)

    static func pickHomeTracks(
        candidates: [Track],
        profile: Profile,
        excludeArtist: String? = nil,
        limit: Int = 16,
        perArtist: Int = 2
    ) -> [Track] {
        let excludedLower = excludeArtist?.lowercased()
        var seenIDs: Set<String> = []
        var seenKeys: Set<String> = []
        var fresh: [Track] = []
        var familiar: [Track] = []

        for track in candidates {
            guard track.source != .demo,
                  !Pref.hides(track.artist),
                  !profile.avoidSongIDs.contains(track.id),
                  seenIDs.insert(track.id).inserted else { continue }
            if track.duration > 0 && (track.duration < 35 || track.duration > 720) { continue }
            let key = normalizeKey(title: track.title, artist: track.artist)
            guard !profile.avoidKeys.contains(key), seenKeys.insert(key).inserted else { continue }
            let artists = splitArtists(track.artist)
            if artists.contains(where: { profile.avoidArtists.contains($0) }) { continue }
            if let excludedLower, artists.contains(excludedLower) { continue }
            if isNoisyVariant(title: track.title, seedTitle: "") { continue }

            if profile.heardIDs.contains(track.id) || profile.heardKeys.contains(key) {
                familiar.append(track)
            } else {
                fresh.append(track)
            }
        }

        let familiarCap = max(limit / 4, 1)
        var artistCount: [String: Int] = [:]
        var final: [Track] = []
        final.reserveCapacity(limit)

        func takeNext(from source: [Track], cursor: inout Int) -> Track? {
            while cursor < source.count {
                let candidate = source[cursor]
                cursor += 1
                let primary = splitArtists(candidate.artist).first ?? candidate.id
                let c = artistCount[primary, default: 0]
                if c >= perArtist { continue }
                artistCount[primary] = c + 1
                return candidate
            }
            return nil
        }

        // Interleave 3 fresh discovery tracks per 1 familiar track while enforcing per-artist caps live.
        var fi = 0, ki = 0, familiarTaken = 0
        while final.count < limit && (fi < fresh.count || (ki < familiar.count && familiarTaken < familiarCap)) {
            var batchFresh = 0
            while batchFresh < 3 && final.count < limit, let nextFresh = takeNext(from: fresh, cursor: &fi) {
                final.append(nextFresh)
                batchFresh += 1
            }
            if final.count < limit, familiarTaken < familiarCap, let nextFam = takeNext(from: familiar, cursor: &ki) {
                final.append(nextFam)
                familiarTaken += 1
            }
            if batchFresh == 0 && familiarTaken >= familiarCap { break }
        }
        // If fresh ran dry before reaching `limit`, top up from remaining familiar tracks (still respecting `perArtist`).
        while final.count < limit, let nextFam = takeNext(from: familiar, cursor: &ki) {
            final.append(nextFam)
        }
        return final
    }
}
