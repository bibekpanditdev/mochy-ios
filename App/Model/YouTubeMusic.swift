import Foundation

/// Full YouTube Music (InnerTube) backend without an API key or account — powers Search (songs, artists, albums, playlists),
/// Home & regional charts, personalized Quick Picks, Up Next / Radio automix (`RDAMVM`), Browse, Audio playback (`VISIONOS`), and Lyrics.
enum YouTubeMusic {
    /// YouTube keeps this song to its own player.
    struct Refused: LocalizedError {
        let reason: String
        var errorDescription: String? { "YouTube didn't give out this song. \(reason)" }
        /// True when YouTube rejected this IP/session with a sign-in / anti-bot check (trying more uploads won't help).
        var isBotOrLoginBlock: Bool {
            let lower = reason.lowercased()
            return lower.contains("sign in") || lower.contains("not a bot") || lower.contains("login") || lower.contains("confirm your age")
        }
    }

    struct Sound: Equatable {
        let url: URL
        let length: TimeInterval
        var headers: [String: String] = [:]
        var isHLS: Bool = false
        var contentLength: Int64? = nil
    }

    struct YTMArtist: Identifiable, Hashable {
        let id: String // UC...
        let name: String
        let subtitle: String
        let artwork: String
        var cover: Cover { URL(string: artwork).map(Cover.remote) ?? .generated(name) }
    }

    struct YTMCollection: Identifiable, Hashable {
        let id: String // VL... or MPREb_...
        let title: String
        let subtitle: String
        let artwork: String
        let isAlbum: Bool
        var cover: Cover { URL(string: artwork).map(Cover.remote) ?? .generated(title) }
    }

    struct HomeShelf: Identifiable {
        var id: String { title }
        let title: String
        let collections: [YTMCollection]
        let tracks: [Track]
    }

    struct HomeFeedData {
        let shelves: [HomeShelf]
        let trending: [Track]
        let playlists: [YTMCollection]
        let newReleases: [YTMCollection]
    }

    struct ArtistDetail {
        let name: String
        let artwork: String
        let songs: [Track]
        let albums: [YTMCollection]
        var radioPlaylistId: String? = nil
    }

    /// A live YouTube Music Up Next filter chip (`All`, `Popular`, `Discover`, `Deep cuts`, `Romance`, `Chill`, `Workout`, etc.).
    struct QueueChip: Identifiable, Hashable {
        var id: String { "\(title)|\(playlistId)|\(params ?? "")" }
        let title: String
        let playlistId: String
        let params: String?
        let selected: Bool
    }

    /// Complete response from YouTube Music `youtubei/v1/next` (Up Next songs, endless continuation token, mood chips, Related tab).
    struct UpNextResult {
        let tracks: [Track]
        let continuation: String?
        let chips: [QueueChip]
        let relatedBrowseId: String?
        let automixPlaylistId: String?
    }

    /// Complete response from YouTube Music `youtubei/v1/browse` on a song's `Related` tab (`MPTRt...`).
    struct RelatedPage {
        let songs: [Track]
        let playlists: [YTMCollection]
        let similarArtists: [YTMArtist]
        let albums: [YTMCollection]
    }

    static var allowed: Bool { Pref.innerTube.on && Pref.nodeYouTube.on && !Pref.offline.on }

    // MARK: Search (Songs, Artists, Albums, Playlists)

    static func songs(_ text: String) async throws -> [Track] {
        try songs(from: await post("search", webClient, ["query": text, "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="]))
    }

    static func artists(_ text: String) async throws -> [YTMArtist] {
        let data = try await post("search", webClient, ["query": text, "params": "EgWKAQIgAWoKEAkQChADEAUQBA=="])
        return parseArtists(from: data)
    }

    static func albums(_ text: String) async throws -> [YTMCollection] {
        let data = try await post("search", webClient, ["query": text, "params": "EgWKAQIYAWoKEAkQChADEAUQBA=="])
        return parseSearchCollections(from: data, isAlbum: true)
    }

    static func playlists(_ text: String) async throws -> [YTMCollection] {
        let data = try await post("search", webClient, ["query": text, "params": "EgeKAQQoAEABagoQAxAEEAkQBRAK"])
        return parseSearchCollections(from: data, isAlbum: false)
    }

    // MARK: Stream URL Resolution

    /// Resolves a playable audio URL for a single videoId using upstream Mochy's multi-client fallback ladder:
    /// 1) VISIONOS 0.1 (tokenless audio client on music.youtube.com), 2) VISIONOS 1.02, 3) ANDROID_VR 1.61.48,
    /// 4) IOS 20.10.4 (direct AAC + HLS), 5) refreshed-visitor VISIONOS on www.youtube.com, 6) WEB_EMBEDDED_PLAYER.
    /// When the user has signed in via Settings › Integrations › YouTube Music, requests carry `SAPISIDHASH` + Cookie.
    static func sound(_ id: String, quality: String? = nil, allowHLS: Bool = true, skipPrimaryClient: Bool = false) async throws -> Sound {
        guard id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { throw Refused(reason: "Its address is not valid.") }
        let picked = quality ?? Pref.ytStreamQuality.text
        var lastRefusal: Refused?
        var lastError: Error?
        var botBlockCount = 0

        if !skipPrimaryClient {
            // Primary: VISIONOS 0.1 (Mochy's preferred tokenless audio client that avoids premature stream cutoffs).
            do {
                var client = visionOS01Client
                if let vd = try? await visitor() { client["visitorData"] = vd }
                let data = try await post(
                    "player",
                    client,
                    ["videoId": id, "contentCheckOk": true, "racyCheckOk": true],
                    userAgent: visionOSUserAgent,
                    timeout: max(Pref.wait, 12)
                )
                return try sound(from: data, quality: picked, allowHLS: allowHLS, headers: ["User-Agent": visionOSUserAgent])
            } catch let refusal as Refused {
                lastRefusal = refusal
                if refusal.isBotOrLoginBlock { botBlockCount += 1 }
            } catch {
                lastError = error
            }

            // Secondary: VISIONOS 1.02 on music.youtube.com (skip if VISIONOS 0.1 already hit a sign-in/bot block).
            if botBlockCount == 0 {
                do {
                    var client = headsetClient
                    if let vd = try? await visitor() { client["visitorData"] = vd }
                    let data = try await post("player", client, ["videoId": id, "contentCheckOk": true, "racyCheckOk": true], timeout: max(Pref.wait, 12))
                    return try sound(from: data, quality: picked, allowHLS: allowHLS)
                } catch let refusal as Refused {
                    lastRefusal = refusal
                    if refusal.isBotOrLoginBlock { botBlockCount += 1 }
                } catch {
                    lastError = error
                }
            }
        }

        // Fallback 1: ANDROID_VR (Oculus Quest 3 — serves plain direct audio URLs on www.youtube.com).
        do {
            var client = androidVRClient
            if let vd = try? await visitor() { client["visitorData"] = vd }
            let data = try await post(
                "player",
                client,
                ["videoId": id, "contentCheckOk": true, "racyCheckOk": true],
                host: "www.youtube.com",
                userAgent: androidVRUserAgent,
                timeout: max(Pref.wait, 12)
            )
            return try sound(from: data, quality: picked, allowHLS: allowHLS, headers: ["User-Agent": androidVRUserAgent])
        } catch let refusal as Refused {
            lastRefusal = refusal
            if refusal.isBotOrLoginBlock { botBlockCount += 1 }
        } catch {
            lastError = error
        }

        // Fallback 2: Authentic iOS YouTube client (serves direct AAC mp4 & native HLS streams).
        do {
            var client = iosClient
            if let vd = try? await visitor() { client["visitorData"] = vd }
            let data = try await post(
                "player",
                client,
                ["videoId": id, "contentCheckOk": true, "racyCheckOk": true],
                host: "www.youtube.com",
                userAgent: iosUserAgent,
                timeout: max(Pref.wait, 12)
            )
            return try sound(from: data, quality: picked, allowHLS: allowHLS, headers: ["User-Agent": iosUserAgent])
        } catch let refusal as Refused {
            lastRefusal = refusal
            if refusal.isBotOrLoginBlock { botBlockCount += 1 }
        } catch {
            lastError = error
        }

        // Fast-fail if every mobile/VR client hit an IP-level sign-in/bot check so StreamSource hands off to JioSaavn/Audius immediately.
        if botBlockCount >= 3, let refusal = lastRefusal {
            throw refusal
        }

        // Fallback 3: Refresh visitorData in case the cached session was rate-limited, and try VISIONOS 0.1 on www.youtube.com.
        do {
            await resetVisitor()
            var client = visionOS01Client
            if let vd = try? await visitor() { client["visitorData"] = vd }
            let data = try await post(
                "player",
                client,
                ["videoId": id, "contentCheckOk": true, "racyCheckOk": true],
                host: "www.youtube.com",
                userAgent: visionOSUserAgent,
                timeout: max(Pref.wait, 12)
            )
            return try sound(from: data, quality: picked, allowHLS: allowHLS, headers: ["User-Agent": visionOSUserAgent])
        } catch let refusal as Refused {
            lastRefusal = refusal
        } catch {
            lastError = error
        }

        // Fallback 4: Embedded player client (often plays tracks gated on main clients).
        do {
            var client = webEmbeddedClient
            if let vd = try? await visitor() { client["visitorData"] = vd }
            let data = try await post(
                "player",
                client,
                ["videoId": id, "contentCheckOk": true, "racyCheckOk": true],
                host: "www.youtube.com",
                thirdParty: ["embedUrl": "https://www.youtube.com/"],
                timeout: max(Pref.wait, 12)
            )
            return try sound(from: data, quality: picked, allowHLS: allowHLS)
        } catch let refusal as Refused {
            lastRefusal = refusal
        } catch {
            lastError = error
        }

        throw lastRefusal ?? lastError ?? Refused(reason: "It plays only in YouTube's own player.")
    }

    /// Resolves a track's own videoId first; if that upload is region-blocked, removed, or refused, searches YouTube Music for an alternate playable upload of the same song.
    static func sound(for track: Track, quality: String? = nil, allowHLS: Bool = true, skipPrimaryClient: Bool = false, excludeVideoIDs: Set<String> = []) async throws -> Sound {
        var tried = excludeVideoIDs
        var firstError: Error?
        let hasValidID = (track.source == .tube || track.source == .youtube) && track.location.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil
        if hasValidID, !tried.contains(track.location) {
            tried.insert(track.location)
            do {
                return try await sound(track.location, quality: quality, allowHLS: allowHLS, skipPrimaryClient: skipPrimaryClient)
            } catch let refusal as Refused where refusal.isBotOrLoginBlock {
                // IP/session-level sign-in/bot block: don't burn 15s retrying alternate YouTube uploads; let StreamSource hand off to JioSaavn/Monochrome/Audius immediately.
                throw refusal
            } catch {
                firstError = error
            }
        }

        // Alternate upload recovery: search for the same song and try up to 3 other playable uploads.
        let primaryArtist = track.artist == "Unknown artist" ? "" : (track.artist.split(separator: ",").first.map(String.init) ?? track.artist)
        let query = "\(track.title) \(primaryArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty, let hits = try? await songs(query) {
            let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
            var candidates: [Track] = []
            if let best = SongList.match(wanted, in: hits) { candidates.append(best) }
            candidates.append(contentsOf: hits.filter { cand in !candidates.contains(where: { $0.location == cand.location }) })
            var attempts = 0
            for candidate in candidates where !tried.contains(candidate.location) {
                tried.insert(candidate.location)
                attempts += 1
                if let alt = try? await sound(candidate.location, quality: quality, allowHLS: allowHLS) {
                    return alt
                }
                if attempts >= 3 { break }
            }
        }

        throw firstError ?? Refused(reason: "No playable YouTube Music stream was found for this song.")
    }

    // MARK: Home, Charts, Explore & Personalized Recommendations

    static func home() async throws -> HomeFeedData {
        async let homeData = try? post("browse", webClient, ["browseId": "FEmusic_home"])
        async let exploreData = try? post("browse", webClient, ["browseId": "FEmusic_explore"])
        async let chartsData = try? post("browse", webClient, ["browseId": "FEmusic_charts"])

        var shelves: [HomeShelf] = []
        var playlists: [YTMCollection] = []
        var seenPlaylists: Set<String> = []
        var newReleases: [YTMCollection] = []
        var trendingTracks: [Track] = []

        if let hd = await homeData, let obj = try? JSONSerialization.jsonObject(with: hd) {
            let parsed = parseCarouselShelves(in: obj)
            for shelf in parsed {
                if !shelf.collections.isEmpty || !shelf.tracks.isEmpty {
                    shelves.append(shelf)
                }
                for col in shelf.collections where !col.isAlbum && seenPlaylists.insert(col.id).inserted {
                    playlists.append(col)
                }
            }
        }

        if let ed = await exploreData, let obj = try? JSONSerialization.jsonObject(with: ed) {
            let parsed = parseCarouselShelves(in: obj)
            for shelf in parsed {
                if shelf.title.localizedCaseInsensitiveContains("new album") || shelf.title.localizedCaseInsensitiveContains("new release") {
                    newReleases.append(contentsOf: shelf.collections)
                    shelves.append(shelf)
                } else if shelf.title.localizedCaseInsensitiveContains("video") && !shelf.tracks.isEmpty {
                    trendingTracks.append(contentsOf: shelf.tracks)
                }
            }
        }

        // Pull regional/global top hits from the first Home playlist or Charts playlist so Trending & Hero have playable tracks.
        var chartPlaylistID: String?
        if let cd = await chartsData, let obj = try? JSONSerialization.jsonObject(with: cd) {
            let chartCols = parseCarouselShelves(in: obj).flatMap(\.collections)
            chartPlaylistID = chartCols.first?.id
            for col in chartCols where seenPlaylists.insert(col.id).inserted {
                playlists.append(col)
            }
        }

        let seedPlaylistID = playlists.first?.id ?? chartPlaylistID
        if let pid = seedPlaylistID, let fetched = try? await collection(browseId: pid), !fetched.isEmpty {
            trendingTracks = fetched
        }
        if trendingTracks.count < 12, let cid = chartPlaylistID, cid != seedPlaylistID,
           let extra = try? await collection(browseId: cid) {
            var seen = Set(trendingTracks.map(\.id))
            trendingTracks += extra.filter { seen.insert($0.id).inserted }
        }

        return HomeFeedData(
            shelves: shelves,
            trending: trendingTracks,
            playlists: Array(playlists.prefix(20)),
            newReleases: Array(newReleases.prefix(20))
        )
    }

    /// YouTube Music's full Up Next / Radio automix (`RDAMVM<videoId>`), returning related tracks, real Queue Mood Chips,
    /// endless `continuation` pagination token, and the `Related` tab (`MPTRt...`) browseId.
    /// Mirrors `YouTubeQueue.kt` resilience: upgrades single-track responses via bare `videoId` automix or the `Related` tab.
    static func upNext(
        videoId: String,
        playlistId: String? = nil,
        params: String? = nil,
        continuation: String? = nil
    ) async throws -> UpNextResult {
        guard continuation != nil || videoId.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else {
            return UpNextResult(tracks: [], continuation: nil, chips: [], relatedBrowseId: nil, automixPlaylistId: nil)
        }

        if let continuation, !continuation.isEmpty {
            let data = try await post("next", webClient, [
                "continuation": continuation,
                "isAudioOnly": true,
                "enablePersistentPlaylistPanel": true,
            ])
            return parseUpNext(from: data)
        }

        var body: [String: Any] = [
            "videoId": videoId,
            "playlistId": playlistId ?? "RDAMVM\(videoId)",
            "isAudioOnly": true,
            "enablePersistentPlaylistPanel": true,
        ]
        if let params, !params.isEmpty { body["params"] = params }

        var result = parseUpNext(from: try await post("next", webClient, body))

        // If RDAMVM came back with <= 1 track (happens on certain uploads), retry bare videoId and follow automix if offered.
        if result.tracks.count <= 1, playlistId == nil {
            if let bareData = try? await post("next", webClient, [
                "videoId": videoId,
                "isAudioOnly": true,
                "enablePersistentPlaylistPanel": true,
            ]) {
                let bare = parseUpNext(from: bareData)
                if bare.tracks.count > result.tracks.count {
                    result = bare
                } else if let autoId = bare.automixPlaylistId, !autoId.isEmpty,
                          let autoData = try? await post("next", webClient, [
                              "videoId": videoId,
                              "playlistId": autoId,
                              "isAudioOnly": true,
                              "enablePersistentPlaylistPanel": true,
                          ]) {
                    let autoRes = parseUpNext(from: autoData)
                    if autoRes.tracks.count > result.tracks.count {
                        result = autoRes
                    }
                }
                if result.relatedBrowseId == nil, let rel = bare.relatedBrowseId {
                    result = UpNextResult(tracks: result.tracks, continuation: result.continuation, chips: result.chips, relatedBrowseId: rel, automixPlaylistId: result.automixPlaylistId)
                }
            }
        }

        // Last resort before leaving YouTube Music: pull "You might also like" songs from the song's Related tab (MPTRt...).
        if result.tracks.count <= 1, let relId = result.relatedBrowseId,
           let relPage = try? await related(browseId: relId), !relPage.songs.isEmpty {
            let combined = (result.tracks + relPage.songs)
            result = UpNextResult(
                tracks: combined,
                continuation: result.continuation,
                chips: result.chips,
                relatedBrowseId: relId,
                automixPlaylistId: result.automixPlaylistId
            )
        }

        return result
    }

    /// Fetches YouTube Music's `Related` tab (`MPTRt...`) for a song: "You might also like" songs, recommended playlists, and similar artists.
    static func related(browseId: String) async throws -> RelatedPage {
        let data = try await post("browse", webClient, ["browseId": browseId])
        return parseRelatedPage(from: data)
    }

    /// Fetches an artist's YouTube Music radio (`RDEM...`), falling back to radio around their top song.
    static func artistRadio(browseId: String) async throws -> [Track] {
        let detail = try await artist(browseId: browseId)
        if let rpl = detail.radioPlaylistId, !rpl.isEmpty,
           let data = try? await post("next", webClient, [
               "playlistId": rpl,
               "isAudioOnly": true,
               "enablePersistentPlaylistPanel": true,
           ]) {
            let parsed = parseUpNext(from: data)
            if !parsed.tracks.isEmpty { return parsed.tracks }
        }
        if let topVid = detail.songs.first?.location {
            return (try? await upNext(videoId: topVid))?.tracks ?? detail.songs
        }
        return detail.songs
    }

    /// YouTube Music's real Up Next / Radio automix (`RDAMVM<videoId>`) returning ~25-50 closely matched songs.
    static func radio(videoId: String) async throws -> [Track] {
        try await upNext(videoId: videoId).tracks
    }

    /// Resolves a YouTube Music videoId for any track (directly for YT tracks, or by quick search for local/Monochrome/Audius tracks).
    static func resolveVideoId(for track: Track) async -> String? {
        if (track.source == .tube || track.source == .youtube),
           track.location.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil {
            return track.location
        }
        let q = "\(track.title) \(track.artist.split(separator: ",").first ?? "")".trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let found = try? await songs(q) else { return nil }
        let wanted = SongList.Wanted(title: track.title, artist: track.artist, list: "")
        return (SongList.match(wanted, in: found) ?? found.first)?.location
    }

    /// Builds a personalized "Quick picks / Based on what you listen to" list using YouTube Music's own radio algorithm seeded from recent & top tracks.
    static func recommendations(from seeds: [Track], limit: Int = 30) async -> [Track] {
        guard allowed, !seeds.isEmpty else { return [] }
        let chosen = Array(seeds.filter { $0.source != .demo }.prefix(3))
        var seedIDs = Set(chosen.map(\.id))
        var seedVideos: [String] = []
        for track in chosen {
            if let vid = await resolveVideoId(for: track), !seedVideos.contains(vid) {
                seedVideos.append(vid)
                seedIDs.insert("ytm-\(vid)")
            }
        }
        guard !seedVideos.isEmpty else { return [] }

        var buckets: [[Track]] = []
        await withTaskGroup(of: [Track].self) { group in
            for vid in seedVideos {
                group.addTask { (try? await Self.radio(videoId: vid)) ?? [] }
            }
            for await batch in group {
                if !batch.isEmpty { buckets.append(batch) }
            }
        }

        // Interleave recommendations across seeds for variety while avoiding already-seeded tracks.
        var merged: [Track] = []
        var seen = seedIDs
        let maxLen = buckets.map(\.count).max() ?? 0
        for i in 0..<maxLen {
            for bucket in buckets where i < bucket.count {
                let item = bucket[i]
                if seen.insert(item.id).inserted {
                    merged.append(item)
                    if merged.count >= limit { return merged }
                }
            }
        }
        return merged
    }

    // MARK: Browse (Artist, Album, Playlist, Mood, Genre)

    static func collection(browseId: String) async throws -> [Track] {
        let data = try await post("browse", webClient, ["browseId": browseId])
        let obj = try JSONSerialization.jsonObject(with: data)
        let header = extractHeaderMetadata(in: obj)
        return parseBrowseTracks(in: obj, fallbackArtist: header.artist, fallbackAlbum: header.title, fallbackArtwork: header.artwork)
    }

    /// Reads the signed-in user's saved playlists from YouTube Music (`FEmusic_liked_playlists`).
    static func accountPlaylists() async throws -> [YTMCollection] {
        let data = try await post("browse", webClient, ["browseId": "FEmusic_liked_playlists"])
        let obj = try JSONSerialization.jsonObject(with: data)
        var out: [YTMCollection] = []
        var seen: Set<String> = []
        for two in findObjects(named: "musicTwoRowItemRenderer", in: obj) {
            let title = runsText(two["title"] as? [String: Any])
            let subtitle = runsText(two["subtitle"] as? [String: Any])
            let nav = two["navigationEndpoint"] as? [String: Any]
            guard let bid = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                  !bid.isEmpty, !title.isEmpty,
                  (bid.hasPrefix("VL") || bid.hasPrefix("PL")),
                  seen.insert(bid).inserted else { continue }
            out.append(YTMCollection(id: bid, title: title, subtitle: subtitle, artwork: bestTwoRowThumb(in: two), isAlbum: false))
        }
        return out
    }

    static func artist(browseId: String) async throws -> ArtistDetail {
        let data = try await post("browse", webClient, ["browseId": browseId])
        let obj = try JSONSerialization.jsonObject(with: data)
        let header = extractArtistHeader(in: obj)
        var tracks = parseBrowseTracks(in: obj, fallbackArtist: header.name, fallbackAlbum: "", fallbackArtwork: header.artwork)

        // Follow the artist's "Songs" shelf browseId (VLOLAK5uy_...) for the full top-songs list when present.
        if let moreID = findArtistSongsBrowseId(in: obj),
           let full = try? await collection(browseId: moreID), !full.isEmpty {
            tracks = full
        }

        let albums = parseCarouselShelves(in: obj)
            .flatMap(\.collections)
            .filter { $0.isAlbum || $0.id.hasPrefix("MPREb_") }

        let radioId = findArtistRadioPlaylistId(in: obj)
        return ArtistDetail(name: header.name, artwork: header.artwork, songs: tracks, albums: albums, radioPlaylistId: radioId)
    }

    static func genreSongs(_ genre: String) async throws -> [Track] {
        // Search YouTube Music for top songs in this genre; pull a curated playlist if available for rich variety.
        async let direct = try? songs("\(genre) top hits")
        async let lists = try? playlists("\(genre) hits")
        var out: [Track] = []
        if let firstList = await lists?.first, let listTracks = try? await collection(browseId: firstList.id) {
            out.append(contentsOf: listTracks)
        }
        if let d = await direct {
            var seen = Set(out.map(\.id))
            out.append(contentsOf: d.filter { seen.insert($0.id).inserted })
        }
        return Array(out.prefix(40))
    }

    static func moodSongs(_ mood: String) async throws -> [Track] {
        async let lists = try? playlists("\(mood) music")
        async let direct = try? songs("\(mood) vibes")
        var out: [Track] = []
        if let firstList = await lists?.first, let listTracks = try? await collection(browseId: firstList.id) {
            out.append(contentsOf: listTracks)
        }
        if let d = await direct {
            var seen = Set(out.map(\.id))
            out.append(contentsOf: d.filter { seen.insert($0.id).inserted })
        }
        return Array(out.prefix(40))
    }

    // MARK: Built-in YouTube Music Lyrics

    static func lyrics(videoId: String) async throws -> String? {
        guard allowed, videoId.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        let nextData = try await post("next", webClient, ["videoId": videoId, "isAudioOnly": true])
        let nextObj = try JSONSerialization.jsonObject(with: nextData)
        guard let lyricsBrowseId = findLyricsBrowseId(in: nextObj) else { return nil }
        let browseData = try await post("browse", webClient, ["browseId": lyricsBrowseId])
        let browseObj = try JSONSerialization.jsonObject(with: browseData)
        return findDescriptionText(in: browseObj)
    }

    static func lyrics(for track: Track) async throws -> String? {
        guard let vid = await resolveVideoId(for: track) else { return nil }
        return try await lyrics(videoId: vid)
    }

    // MARK: Parsing

    static func songs(from data: Data) throws -> [Track] {
        parseBrowseTracks(in: try JSONSerialization.jsonObject(with: data), fallbackArtist: "", fallbackAlbum: "", fallbackArtwork: "")
    }

    /// Picks the best audio stream for the requested quality (`Auto`, `High`, `Medium`, `Low`).
    static func sound(from data: Data, small: Bool = false) throws -> Sound {
        try sound(from: data, quality: small ? "Low" : "High")
    }

    static func sound(from data: Data, quality: String, allowHLS: Bool = true, headers: [String: String] = [:]) throws -> Sound {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.playabilityStatus?.status == "OK" else { throw Refused(reason: reply.playabilityStatus?.reason ?? "") }

        let adaptive = reply.streamingData?.adaptiveFormats ?? []
        let mp4All = adaptive.filter { $0.mimeType.hasPrefix("audio/mp4") && $0.address != nil }
        // Prefer original-language stereo AAC (mp4a) so AVPlayer + StreamTap never pick 6-ch ec-3/ac-3, opus-in-mp4, or dubbed tracks.
        let stereoAACDefault = mp4All.filter {
            $0.mimeType.localizedCaseInsensitiveContains("mp4a")
                && ($0.audioChannels ?? 2) <= 2
                && $0.audioTrack?.audioIsDefault != false
        }
        let stereoAACNonDRC = stereoAACDefault.filter { $0.isDrc != true }
        let stereoAAC = mp4All.filter { $0.mimeType.localizedCaseInsensitiveContains("mp4a") && ($0.audioChannels ?? 2) <= 2 }
        let muxedMP4 = (reply.streamingData?.formats ?? []).filter { $0.mimeType.hasPrefix("video/mp4") && $0.address != nil }

        let pool: [Reply.Format]
        if !stereoAACNonDRC.isEmpty { pool = stereoAACNonDRC }
        else if !stereoAACDefault.isEmpty { pool = stereoAACDefault }
        else if !stereoAAC.isEmpty { pool = stereoAAC }
        else if !mp4All.isEmpty { pool = mp4All }
        else if !muxedMP4.isEmpty { pool = muxedMP4 }
        else { pool = [] }

        let sounds = pool.sorted { ($0.bitrate ?? 0) < ($1.bitrate ?? 0) }
        if !sounds.isEmpty {
            let pick: Reply.Format
            switch quality {
            case "Low":
                pick = sounds.first!
            case "Medium":
                pick = sounds[sounds.count / 2]
            case "High":
                pick = sounds.last!
            default: // Auto
                pick = Connection.shared.saving ? sounds.first! : sounds.last!
            }
            guard let url = pick.address else { throw Refused(reason: "It plays only in YouTube's own player.") }
            let byteLen = pick.contentLength.flatMap(Int64.init).flatMap { $0 > 0 ? $0 : nil }
            return Sound(url: url, length: (Double(pick.approxDurationMs ?? "") ?? 0) / 1000, headers: headers, isHLS: false, contentLength: byteLen)
        }

        if allowHLS, let hls = reply.streamingData?.hlsURL {
            let fallbackLength = Double(reply.videoDetails?.lengthSeconds ?? "") ?? 0
            return Sound(url: hls, length: fallbackLength, headers: headers, isHLS: true)
        }

        throw Refused(reason: "It plays only in YouTube's own player.")
    }

    private struct Reply: Decodable {
        struct Status: Decodable { var status: String; var reason: String? }
        struct Details: Decodable { var lengthSeconds: String? }
        struct Streams: Decodable {
            var adaptiveFormats: [Format]?
            var formats: [Format]?
            var hlsManifestUrl: String?
            var hlsURL: URL? {
                hlsManifestUrl.flatMap(URL.init(string:)).flatMap { url in
                    guard url.scheme == "https", let host = url.host() else { return nil }
                    return (host.hasSuffix(".googlevideo.com") || host.hasSuffix(".youtube.com")) ? url : nil
                }
            }
        }
        struct Format: Decodable {
            struct AudioTrack: Decodable { var audioIsDefault: Bool? }
            var mimeType: String
            var bitrate: Int?
            var url: String?
            var approxDurationMs: String?
            var contentLength: String?
            var audioChannels: Int?
            var isDrc: Bool?
            var audioTrack: AudioTrack?
            var address: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host()?.hasSuffix(".googlevideo.com") == true ? $0 : nil } }
        }
        var playabilityStatus: Status?
        var streamingData: Streams?
        var videoDetails: Details?
    }

    private static func parseBrowseTracks(in node: Any, fallbackArtist: String, fallbackAlbum: String, fallbackArtwork: String) -> [Track] {
        var seen: Set<String> = []
        return rows(in: node).compactMap { row -> Track? in
            let flexCols = (row["flexColumns"] as? [[String: Any]] ?? [])
            let columns = flexCols.map { column -> String in
                let text = (column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any]
                return runsText(text)
            }
            let fixedCols = (row["fixedColumns"] as? [[String: Any]] ?? []).map { column -> String in
                let text = (column["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any])?["text"] as? [String: Any]
                return runsText(text)
            }
            let id = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String
                ?? (((row["overlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any])
                    .flatMap { ($0["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any] }
                    .flatMap { ($0["watchEndpoint"] as? [String: Any])?["videoId"] as? String }
            guard let id, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil, seen.insert(id).inserted, !columns.isEmpty, !columns[0].isEmpty else { return nil }

            // Extract artist browseId (UC...) if embedded in flex column runs.
            var artistID = ""
            for col in flexCols.dropFirst() {
                if let runs = ((col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] {
                    for run in runs {
                        if let bid = ((run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                           bid.hasPrefix("UC") {
                            artistID = bid
                            break
                        }
                    }
                }
                if !artistID.isEmpty { break }
            }

            var facts = (columns.count > 1 ? columns[1] : "").components(separatedBy: " • ").filter { !$0.isEmpty }
            var length: TimeInterval = fixedCols.compactMap(seconds).first ?? 0
            if let lastSec = facts.last.flatMap(seconds) {
                if length == 0 { length = lastSec }
                facts.removeLast()
            }
            // Drop play-count strings like "1.1B plays" from artist/album slots.
            facts.removeAll { $0.localizedCaseInsensitiveContains(" plays") || $0.localizedCaseInsensitiveContains(" views") }
            let artist = facts.first ?? fallbackArtist
            let album = facts.count > 1 ? facts[1] : fallbackAlbum
            let cover = bestThumb(in: row) ?? fallbackArtwork
            return Track(
                id: "ytm-\(id)",
                title: columns[0],
                artist: artist.isEmpty ? "Unknown artist" : artist,
                album: album,
                duration: length,
                source: .tube,
                location: id,
                artistID: artistID,
                artwork: cover
            )
        }
        .filter { !Pref.hides($0.artist) }
    }

    /// Parses `youtubei/v1/next` into Up Next tracks, continuation token, real mood chips, and Related browseId.
    static func parseUpNext(from data: Data) -> UpNextResult {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            return UpNextResult(tracks: [], continuation: nil, chips: [], relatedBrowseId: nil, automixPlaylistId: nil)
        }
        let tracks = parseNextPanelTracks(in: obj)

        // Continuation token: prefer nextRadioContinuationData, fall back to nextContinuationData.
        let continuation = (findObjects(named: "nextRadioContinuationData", in: obj).first?["continuation"] as? String)
            ?? (findObjects(named: "nextContinuationData", in: obj).first?["continuation"] as? String)

        // Automix playlist preview (returned on bare videoId endpoints).
        let automixPlaylistId: String? = findObjects(named: "automixPlaylistVideoRenderer", in: obj)
            .compactMap { row -> String? in
                let nav = row["navigationEndpoint"] as? [String: Any]
                return (nav?["watchPlaylistEndpoint"] as? [String: Any])?["playlistId"] as? String
                    ?? (nav?["watchEndpoint"] as? [String: Any])?["playlistId"] as? String
            }
            .first

        // Real YouTube Music Queue Mood Chips (`All`, `Popular`, `Discover`, `Deep cuts`, `Romance`, `Chill`, `Workout`, etc.).
        var chips: [QueueChip] = []
        var seenChips: Set<String> = []
        for chip in findObjects(named: "chipCloudChipRenderer", in: obj) {
            let title = runsText(chip["text"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty,
                  let nav = chip["navigationEndpoint"] as? [String: Any],
                  let qCmd = nav["queueUpdateCommand"] as? [String: Any],
                  let fetchCmd = qCmd["fetchContentsCommand"] as? [String: Any],
                  let watch = fetchCmd["watchEndpoint"] as? [String: Any],
                  let plId = watch["playlistId"] as? String, !plId.isEmpty else { continue }
            let params = watch["params"] as? String
            let selected = (chip["isSelected"] as? Bool) ?? false
            let key = "\(title)|\(plId)|\(params ?? "")"
            if seenChips.insert(key).inserted {
                chips.append(QueueChip(title: title, playlistId: plId, params: params, selected: selected))
            }
        }

        // Related tab browseId (`MPTRt...`).
        var relatedBrowseId: String?
        for tab in findObjects(named: "tabRenderer", in: obj) {
            if let bid = ((tab["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
               bid.hasPrefix("MPTRt") {
                relatedBrowseId = bid
                break
            }
        }

        return UpNextResult(
            tracks: tracks,
            continuation: continuation,
            chips: chips,
            relatedBrowseId: relatedBrowseId,
            automixPlaylistId: automixPlaylistId
        )
    }

    /// Parses `youtubei/v1/browse` for a song's `Related` tab (`MPTRt...`).
    static func parseRelatedPage(from data: Data) -> RelatedPage {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            return RelatedPage(songs: [], playlists: [], similarArtists: [], albums: [])
        }
        var songs: [Track] = []
        var playlists: [YTMCollection] = []
        var similarArtists: [YTMArtist] = []
        var albums: [YTMCollection] = []
        var seenSongs: Set<String> = []
        var seenCols: Set<String> = []
        var seenArtists: Set<String> = []

        for shelf in findObjects(named: "musicCarouselShelfRenderer", in: obj) {
            let hdr = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
            let shelfTitle = runsText(hdr?["title"] as? [String: Any])
            let isOtherPerf = shelfTitle.localizedCaseInsensitiveContains("other performance")
            let contents = shelf["contents"] as? [[String: Any]] ?? []

            for item in contents {
                if item["musicResponsiveListItemRenderer"] != nil {
                    guard !isOtherPerf else { continue }
                    for track in parseBrowseTracks(in: item, fallbackArtist: "", fallbackAlbum: "", fallbackArtwork: "") {
                        if seenSongs.insert(track.location).inserted { songs.append(track) }
                    }
                } else if let two = item["musicTwoRowItemRenderer"] as? [String: Any] {
                    let title = runsText(two["title"] as? [String: Any])
                    let subtitle = runsText(two["subtitle"] as? [String: Any])
                    let nav = two["navigationEndpoint"] as? [String: Any]
                    let art = bestTwoRowThumb(in: two)
                    guard !title.isEmpty else { continue }

                    if let bid = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String, !bid.isEmpty {
                        if bid.hasPrefix("UC") {
                            if !Pref.hides(title), seenArtists.insert(bid).inserted {
                                similarArtists.append(YTMArtist(id: bid, name: title, subtitle: subtitle, artwork: art))
                            }
                        } else if seenCols.insert(bid).inserted {
                            let isAlb = bid.hasPrefix("MPREb_") || subtitle.localizedCaseInsensitiveContains("Album") || subtitle.localizedCaseInsensitiveContains("Single") || subtitle.localizedCaseInsensitiveContains("EP")
                            let col = YTMCollection(id: bid, title: title, subtitle: subtitle, artwork: art, isAlbum: isAlb)
                            if isAlb { albums.append(col) } else { playlists.append(col) }
                        }
                    } else if let vid = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String,
                              vid.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil,
                              !isOtherPerf, seenSongs.insert(vid).inserted {
                        let artist = subtitle.components(separatedBy: " • ").first ?? "YouTube Music"
                        if !Pref.hides(artist) {
                            songs.append(Track(id: "ytm-\(vid)", title: title, artist: artist.isEmpty ? "YouTube Music" : artist, source: .tube, location: vid, artwork: art))
                        }
                    }
                }
            }
        }
        return RelatedPage(songs: songs, playlists: playlists, similarArtists: similarArtists, albums: albums)
    }

    private static func findArtistRadioPlaylistId(in obj: Any) -> String? {
        for hdrKey in ["musicImmersiveHeaderRenderer", "musicVisualHeaderRenderer"] {
            if let hdr = findObjects(named: hdrKey, in: obj).first,
               let startRadio = hdr["startRadioButton"] as? [String: Any] {
                for btn in findObjects(named: "buttonRenderer", in: startRadio) {
                    let nav = btn["navigationEndpoint"] as? [String: Any]
                    if let pid = (nav?["watchEndpoint"] as? [String: Any])?["playlistId"] as? String ?? (nav?["watchPlaylistEndpoint"] as? [String: Any])?["playlistId"] as? String,
                       !pid.isEmpty {
                        return pid
                    }
                }
            }
        }
        return nil
    }

    private static func parseNextPanelTracks(from data: Data) -> [Track] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        return parseNextPanelTracks(in: obj)
    }

    private static func parseNextPanelTracks(in obj: Any) -> [Track] {
        var seen: Set<String> = []
        return findObjects(named: "playlistPanelVideoRenderer", in: obj).compactMap { row -> Track? in
            guard let id = row["videoId"] as? String, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil, seen.insert(id).inserted else { return nil }
            let title = runsText(row["title"] as? [String: Any])
            guard !title.isEmpty else { return nil }
            let shortArtist = runsText(row["shortBylineText"] as? [String: Any])
            let longRuns = (row["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
            var artistID = ""
            for run in longRuns {
                if let bid = ((run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                   bid.hasPrefix("UC") {
                    artistID = bid
                    break
                }
            }
            let longParts = runsText(row["longBylineText"] as? [String: Any]).components(separatedBy: " • ")
            let artist = !shortArtist.isEmpty ? shortArtist : (longParts.first ?? "Unknown artist")
            let album = longParts.count > 1 ? longParts[1] : ""
            let dur = seconds(runsText(row["lengthText"] as? [String: Any])) ?? 0
            let thumbs = (row["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
            let cover = upgradedThumb((thumbs?.last?["url"] as? String) ?? "")
            return Track(
                id: "ytm-\(id)",
                title: title,
                artist: artist,
                album: album,
                duration: dur,
                source: .tube,
                location: id,
                artistID: artistID,
                artwork: cover
            )
        }
        .filter { !Pref.hides($0.artist) }
    }

    private static func parseArtists(from data: Data) -> [YTMArtist] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var seen: Set<String> = []
        return rows(in: obj).compactMap { row -> YTMArtist? in
            guard let bid = ((row["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                  bid.hasPrefix("UC"), seen.insert(bid).inserted else { return nil }
            let cols = (row["flexColumns"] as? [[String: Any]] ?? []).map {
                runsText(($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])
            }
            guard let name = cols.first, !name.isEmpty, !Pref.hides(name) else { return nil }
            let sub = cols.count > 1 ? cols[1] : "Artist"
            return YTMArtist(id: bid, name: name, subtitle: sub, artwork: bestThumb(in: row) ?? "")
        }
    }

    private static func parseSearchCollections(from data: Data, isAlbum: Bool) -> [YTMCollection] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var seen: Set<String> = []
        return rows(in: obj).compactMap { row -> YTMCollection? in
            guard let bid = ((row["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                  !bid.isEmpty, seen.insert(bid).inserted else { return nil }
            let cols = (row["flexColumns"] as? [[String: Any]] ?? []).map {
                runsText(($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])
            }
            guard let title = cols.first, !title.isEmpty else { return nil }
            let sub = cols.count > 1 ? cols[1] : (isAlbum ? "Album" : "Playlist")
            return YTMCollection(id: bid, title: title, subtitle: sub, artwork: bestThumb(in: row) ?? "", isAlbum: isAlbum)
        }
    }

    private static func parseCarouselShelves(in obj: Any) -> [HomeShelf] {
        let carousels = findObjects(named: "musicCarouselShelfRenderer", in: obj)
        var shelves: [HomeShelf] = []
        for shelf in carousels {
            let hdr = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
            let title = runsText(hdr?["title"] as? [String: Any])
            guard !title.isEmpty else { continue }
            let contents = shelf["contents"] as? [[String: Any]] ?? []
            var collections: [YTMCollection] = []
            var tracks: [Track] = []
            var seenCols: Set<String> = []
            var seenTracks: Set<String> = []

            for item in contents {
                if let two = item["musicTwoRowItemRenderer"] as? [String: Any] {
                    let itemTitle = runsText(two["title"] as? [String: Any])
                    let subtitle = runsText(two["subtitle"] as? [String: Any])
                    let nav = two["navigationEndpoint"] as? [String: Any]
                    let art = bestTwoRowThumb(in: two)
                    if let vid = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String,
                       vid.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil, !itemTitle.isEmpty, seenTracks.insert(vid).inserted {
                        let artist = subtitle.components(separatedBy: " • ").first ?? ""
                        tracks.append(Track(id: "ytm-\(vid)", title: itemTitle, artist: artist.isEmpty ? "YouTube Music" : artist, source: .tube, location: vid, artwork: art))
                    } else if let bid = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                              !bid.isEmpty, !itemTitle.isEmpty, !bid.hasPrefix("UC"), seenCols.insert(bid).inserted {
                        let isAlb = bid.hasPrefix("MPREb_") || subtitle.localizedCaseInsensitiveContains("Album") || subtitle.localizedCaseInsensitiveContains("Single") || subtitle.localizedCaseInsensitiveContains("EP")
                        collections.append(YTMCollection(id: bid, title: itemTitle, subtitle: subtitle, artwork: art, isAlbum: isAlb))
                    }
                } else if item["musicResponsiveListItemRenderer"] != nil {
                    let parsed = parseBrowseTracks(in: item, fallbackArtist: "", fallbackAlbum: "", fallbackArtwork: "")
                    for t in parsed where seenTracks.insert(t.location).inserted { tracks.append(t) }
                }
            }
            if !collections.isEmpty || !tracks.isEmpty {
                shelves.append(HomeShelf(title: title, collections: collections, tracks: tracks))
            }
        }
        return shelves
    }

    private static func extractHeaderMetadata(in obj: Any) -> (title: String, artist: String, artwork: String) {
        if let hdr = findObjects(named: "musicResponsiveHeaderRenderer", in: obj).first ?? findObjects(named: "musicDetailHeaderRenderer", in: obj).first {
            let title = runsText(hdr["title"] as? [String: Any])
            let strap = runsText(hdr["straplineTextOne"] as? [String: Any])
            let sub = runsText(hdr["subtitle"] as? [String: Any])
            let artist = !strap.isEmpty ? strap : (sub.components(separatedBy: " • ").dropFirst().first ?? "")
            let art = bestThumb(in: hdr) ?? ""
            return (title, artist, art)
        }
        return ("", "", "")
    }

    private static func extractArtistHeader(in obj: Any) -> (name: String, artwork: String) {
        if let hdr = findObjects(named: "musicImmersiveHeaderRenderer", in: obj).first ?? findObjects(named: "musicVisualHeaderRenderer", in: obj).first {
            let name = runsText(hdr["title"] as? [String: Any])
            let art = bestThumb(in: hdr) ?? ""
            return (name, art)
        }
        return ("", "")
    }

    private static func findArtistSongsBrowseId(in obj: Any) -> String? {
        for shelf in findObjects(named: "musicShelfRenderer", in: obj) {
            if let bid = ((shelf["bottomEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
               !bid.isEmpty {
                return bid
            }
        }
        return nil
    }

    private static func findLyricsBrowseId(in obj: Any) -> String? {
        for tab in findObjects(named: "tabRenderer", in: obj) {
            if let bid = ((tab["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
               bid.hasPrefix("MPLYt") {
                return bid
            }
        }
        return nil
    }

    private static func findDescriptionText(in obj: Any) -> String? {
        for shelf in findObjects(named: "musicDescriptionShelfRenderer", in: obj) {
            let text = runsText(shelf["description"] as? [String: Any]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    private static func runsText(_ dict: [String: Any]?) -> String {
        (dict?["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
    }

    private static func bestThumb(in dict: [String: Any]) -> String? {
        let renderer = (dict["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
        let pictures = (renderer?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        guard let url = pictures?.last?["url"] as? String, !url.isEmpty else { return nil }
        return upgradedThumb(url)
    }

    private static func bestTwoRowThumb(in dict: [String: Any]) -> String {
        let renderer = (dict["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
        let pictures = (renderer?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return upgradedThumb((pictures?.last?["url"] as? String) ?? "")
    }

    private static func upgradedThumb(_ raw: String) -> String {
        raw.replacing(/=w\d+-h\d+/, with: "=w544-h544")
    }

    private static func rows(in node: Any) -> [[String: Any]] {
        findObjects(named: "musicResponsiveListItemRenderer", in: node)
    }

    private static func findObjects(named key: String, in node: Any) -> [[String: Any]] {
        if let list = node as? [Any] { return list.flatMap { findObjects(named: key, in: $0) } }
        guard let box = node as? [String: Any] else { return [] }
        var out: [[String: Any]] = []
        if let hit = box[key] as? [String: Any] { out.append(hit) }
        for (k, v) in box where k != key {
            out.append(contentsOf: findObjects(named: key, in: v))
        }
        return out
    }

    /// Reads 2:54 and 1:02:03.
    private static func seconds(_ clock: String) -> TimeInterval? {
        let trimmed = clock.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":").map { Double($0) }
        guard parts.count > 1, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    // MARK: Asking

    private static var regionCode: String {
        let code = (Locale.current.region?.identifier ?? "US").uppercased()
        return code.count == 2 && code.allSatisfy(\.isASCII) ? code : "US"
    }

    private static var languageCode: String {
        let code = (Locale.current.language.languageCode?.identifier ?? "en").lowercased()
        return code.count == 2 && code.allSatisfy(\.isASCII) ? code : "en"
    }

    private static var webClient: [String: Any] {
        ["clientName": "WEB_REMIX", "clientVersion": "1.20260707.12.00", "hl": languageCode, "gl": regionCode]
    }

    private static let visionOSUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    /// Tokenless VISIONOS 0.1 client (used by upstream Mochy as its primary direct-audio client without PO token).
    private static var visionOS01Client: [String: Any] {
        [
            "clientName": "VISIONOS", "clientVersion": "0.1",
            "osName": "visionOS", "osVersion": "1.3.21O771",
            "deviceMake": "Apple", "deviceModel": "RealityDevice14,1",
            "hl": languageCode, "gl": regionCode,
        ]
    }

    /// YouTube's newer app for Apple's headset, which gets plain direct audio URLs an iPhone can play in the background.
    private static var headsetClient: [String: Any] {
        [
            "clientName": "VISIONOS", "clientVersion": "1.02",
            "osName": "visionOS", "osVersion": "26.5.23O471",
            "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
            "hl": languageCode, "gl": regionCode,
        ]
    }

    private static let androidVRUserAgent = "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"

    private static var androidVRClient: [String: Any] {
        [
            "clientName": "ANDROID_VR", "clientVersion": "1.61.48",
            "osName": "Android", "osVersion": "12L",
            "androidSdkVersion": 32,
            "deviceMake": "Oculus", "deviceModel": "Quest 3",
            "hl": languageCode, "gl": regionCode,
        ]
    }

    private static let iosUserAgent = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"

    private static var iosClient: [String: Any] {
        [
            "clientName": "IOS", "clientVersion": "20.10.4",
            "osName": "iPhone", "osVersion": "18.3.2.22D82",
            "deviceMake": "Apple", "deviceModel": "iPhone16,2",
            "hl": languageCode, "gl": regionCode,
        ]
    }

    private static var webEmbeddedClient: [String: Any] {
        [
            "clientName": "WEB_EMBEDDED_PLAYER", "clientVersion": "1.20250101.01.00",
            "hl": languageCode, "gl": regionCode,
        ]
    }

    @MainActor private static var known: String?
    @MainActor static func resetVisitor() { known = nil }
    @MainActor private static func visitor() async throws -> String {
        if let known { return known }
        struct Answer: Decodable { struct Context: Decodable { var visitorData: String }; var responseContext: Context }
        let number = try JSONDecoder().decode(Answer.self, from: await post("visitor_id", webClient, [:])).responseContext.visitorData
        known = number
        return number
    }

    private static func post(
        _ path: String,
        _ client: [String: Any],
        _ body: [String: Any],
        host: String = "music.youtube.com",
        userAgent: String? = nil,
        thirdParty: [String: Any]? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        guard allowed else { throw YouTubeSearch.Failure.refused(Pref.offline.on ? "Offline mode is on." : "YouTube is switched off in App Manager.") }
        var request = URLRequest(url: URL(string: "https://\(host)/youtubei/v1/\(path)?prettyPrint=false")!, timeoutInterval: timeout ?? Pref.wait)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent ?? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("https://\(host)", forHTTPHeaderField: "Origin")
        for (k, v) in YouTubeAccount.authHeaders(origin: "https://\(host)") {
            request.setValue(v, forHTTPHeaderField: k)
        }
        var context: [String: Any] = ["client": client]
        if let thirdParty { context["thirdParty"] = thirdParty }
        request.httpBody = try JSONSerialization.data(withJSONObject: body.merging(["context": context]) { $1 })
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw path == "player" ? Refused(reason: "It answered with an error (\(status)).") : YouTubeSearch.Failure.server(status) }
        return data
    }
}
