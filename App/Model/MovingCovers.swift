import Foundation
import Observation

/// Fetches and caches animated (motion) album covers from Apple Music's public catalog editorialVideo API.
/// Ported from `DirectCanvasProvider.kt` (`NatuneGroup/Mochy`) and `CanvasLookupStore.kt` (`realidkroo/Mochy-Music`).
@MainActor @Observable
final class MovingCovers {
    static let shared = MovingCovers()

    nonisolated static let videoFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "AnimatedCovers", directoryHint: .isDirectory)
    nonisolated static let indexFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "canvas_lookups.json")

    private struct CacheEntry: Codable {
        let url: String?
        let at: TimeInterval
    }

    private(set) var urls: [String: URL] = [:]
    private(set) var keptBytes: Int64 = 0

    @ObservationIgnored private var index: [String: CacheEntry] = [:]
    @ObservationIgnored private var indexLoaded = false
    @ObservationIgnored private var inflight: [String: Task<URL?, Never>] = [:]
    @ObservationIgnored private var devToken: (token: String, expiresAt: TimeInterval)?

    private static let hitTTL: TimeInterval = 30 * 86_400
    private static let missTTL: TimeInterval = 12 * 3_600
    private static let maxEntries = 4_000
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    private nonisolated static let trustedAppleHosts: Set<String> = ["itunes.apple.com", "apple.com", "mzstatic.com", "akamaized.net"]

    private init() {
        measureStorage()
    }

    /// Resolves a playable URL (local cached file or remote HTTPS motion video) for `track`.
    func resolve(for track: Track) async -> URL? {
        guard Pref.animatedCanvas.on, track.source != .demo else { return nil }
        if let local = localFile(for: track.id), FileManager.default.fileExists(atPath: local.path) {
            urls[track.id] = local
            return local
        }
        guard !Pref.offline.on else { return nil }
        if Pref.canvasWifiOnly.on, Connection.shared.metered { return nil }
        if let existing = urls[track.id] { return existing }

        let key = lookupKey(for: track)
        ensureIndexLoaded()
        let now = Date().timeIntervalSince1970
        if let cached = index[key] {
            let ttl = cached.url != nil ? Self.hitTTL : Self.missTTL
            if now - cached.at < ttl {
                guard let urlStr = cached.url, let remote = URL(string: urlStr) else { return nil }
                urls[track.id] = remote
                if Pref.canvasKeep.on { Task.detached(priority: .utility) { await self.cacheVideoIfDirect(remote, trackID: track.id) } }
                return remote
            }
            index.removeValue(forKey: key)
        }

        if let task = inflight[key] { return await task.value }
        let task = Task<URL?, Never> {
            let found = await self.fetchAppleMotionCover(for: track)
            self.recordLookup(key: key, url: found?.absoluteString)
            if let found {
                self.urls[track.id] = found
                if Pref.canvasKeep.on {
                    Task.detached(priority: .utility) { await self.cacheVideoIfDirect(found, trackID: track.id) }
                }
            }
            self.inflight.removeValue(forKey: key)
            return found
        }
        inflight[key] = task
        return await task.value
    }

    func clearCache() {
        urls = [:]
        index = [:]
        indexLoaded = true
        try? FileManager.default.removeItem(at: Self.indexFile)
        try? FileManager.default.removeItem(at: Self.videoFolder)
        measureStorage()
    }

    func measureStorage() {
        var total: Int64 = 0
        if let size = try? Self.indexFile.resourceValues(forKeys: [.fileSizeKey]).fileSize { total += Int64(size) }
        if let items = try? FileManager.default.contentsOfDirectory(at: Self.videoFolder, includingPropertiesForKeys: [.fileSizeKey]) {
            for item in items {
                total += Int64((try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        keptBytes = total
    }

    // MARK: Apple Music Editorial Video Lookup

    private func fetchAppleMotionCover(for track: Track) async -> URL? {
        guard !track.title.isEmpty, !track.artist.isEmpty, track.artist != "Unknown artist" else { return nil }
        let storefront = (Locale.current.region?.identifier ?? "us").lowercased()
        let cc = storefront.wholeMatch(of: /[a-z]{2}/) != nil ? storefront : "us"
        let langCode = Locale.current.language.languageCode?.identifier ?? "en"
        let lang = "\(langCode)-\(cc.uppercased())"
        guard let token = await developerToken(storefront: cc) else { return nil }

        let primaryArtist = track.artist.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) }
        let term = "\(track.title) \(primaryArtist ?? track.artist)"
        guard let searchJSON = await appleJSON("https://amp-api.music.apple.com/v1/catalog/\(cc)/search",
                                               query: [("types", "songs"), ("term", term), ("limit", "10"), ("l", lang)],
                                               token: token, storefront: cc),
              let results = searchJSON["results"] as? [String: Any],
              let songsObj = results["songs"] as? [String: Any],
              let songs = songsObj["data"] as? [[String: Any]] else { return nil }

        let targetMs = track.duration > 0 ? Int64(track.duration * 1000) : nil
        let targetAlbum = track.album.isEmpty ? nil : track.album
        let preferTall = Pref.canvasSharpest.on

        for song in songs.prefix(10) {
            guard let id = song["id"] as? String, id.allSatisfy(\.isNumber),
                  let attrs = song["attributes"] as? [String: Any] else { continue }
            let foundDuration = (attrs["durationInMillis"] as? NSNumber)?.int64Value
            guard Self.matches(
                title: track.title, artist: track.artist, album: targetAlbum, durationMs: targetMs,
                foundTitle: attrs["name"] as? String, foundArtist: attrs["artistName"] as? String,
                foundAlbum: attrs["albumName"] as? String, foundDurationMs: foundDuration,
                primaryArtist: primaryArtist, foundPrimaryArtist: attrs["artistName"] as? String
            ) else { continue }

            guard let detail = await appleJSON("https://amp-api.music.apple.com/v1/catalog/\(cc)/songs/\(id)",
                                               query: [("include", "albums"), ("extend", "editorialVideo"), ("l", lang)],
                                               token: devToken?.token ?? token, storefront: cc),
                  let records = detail["data"] as? [[String: Any]] else { continue }

            let order = preferTall
                ? ["motionDetailSquare", "motionSquareVideo1x1", "motionDetailTall", "motionTallVideo3x4"]
                : ["motionSquareVideo1x1", "motionDetailSquare", "motionTallVideo3x4", "motionDetailTall"]

            for record in records {
                let albums = ((record["relationships"] as? [String: Any])?["albums"] as? [String: Any])?["data"] as? [[String: Any]] ?? []
                for album in albums {
                    guard let videos = (album["attributes"] as? [String: Any])?["editorialVideo"] as? [String: Any] else { continue }
                    for kind in order {
                        if let raw = (videos[kind] as? [String: Any])?["video"] as? String,
                           Self.isTrustedMediaURL(raw), let url = URL(string: raw) {
                            return url
                        }
                    }
                }
            }
        }
        return nil
    }

    private func appleJSON(_ base: String, query: [(String, String)], token: String, storefront: String) async -> [String: Any]? {
        var auth = token
        for attempt in 0..<2 {
            var comps = URLComponents(string: base)
            comps?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
            guard let url = comps?.url else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 8)
            req.setValue("Bearer \(auth)", forHTTPHeaderField: "Authorization")
            req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
            if status == 401 && attempt == 0 {
                devToken = nil
                guard let fresh = await developerToken(storefront: storefront) else { return nil }
                auth = fresh
                continue
            }
            guard (200...299).contains(status) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        return nil
    }

    private func developerToken(storefront: String) async -> String? {
        let now = Date().timeIntervalSince1970
        if let cached = devToken, cached.expiresAt > now + 300 { return cached.token }
        guard let browseURL = URL(string: "https://music.apple.com/\(storefront)/browse") else { return nil }
        var pageReq = URLRequest(url: browseURL, timeoutInterval: 8)
        pageReq.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (htmlData, htmlResp) = try? await URLSession.shared.data(for: pageReq),
              let status = (htmlResp as? HTTPURLResponse)?.statusCode, (200...299).contains(status),
              let html = String(data: htmlData, encoding: .utf8) else { return nil }

        let scriptPath: String? =
            html.firstMatch(of: /<script type="module" crossorigin src="([^"]+\.js)"/).map { String($0.1) } ??
            html.firstMatch(of: /\/assets\/index[^"'\s]*\.js/).map { String($0.0) }
        guard let scriptPath else { return nil }
        let scriptURLString = scriptPath.hasPrefix("/") ? "https://music.apple.com\(scriptPath)" : scriptPath
        guard let scriptURL = URL(string: scriptURLString),
              scriptURL.scheme == "https", scriptURL.host() == "music.apple.com" else { return nil }

        var jsReq = URLRequest(url: scriptURL, timeoutInterval: 10)
        jsReq.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (jsData, jsResp) = try? await URLSession.shared.data(for: jsReq),
              let jsStatus = (jsResp as? HTTPURLResponse)?.statusCode, (200...299).contains(jsStatus),
              let js = String(data: jsData, encoding: .utf8) else { return nil }

        if let found = Self.extractAMPWebPlayToken(from: js, now: now) {
            devToken = found
            return found.token
        }
        return nil
    }

    // MARK: Pure Helpers (Testable)

    nonisolated static func extractAMPWebPlayToken(from js: String, now: TimeInterval = Date().timeIntervalSince1970) -> (token: String, expiresAt: TimeInterval)? {
        let jwtRegex = /eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}/
        var best: (token: String, expiresAt: TimeInterval)?
        for match in js.matches(of: jwtRegex) {
            let jwt = String(match.0)
            let parts = jwt.split(separator: ".")
            guard parts.count == 3 else { continue }
            var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let rem = b64.count % 4
            if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
            guard let payloadData = Data(base64Encoded: b64),
                  let obj = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any],
                  (obj["iss"] as? String) == "AMPWebPlay",
                  let exp = (obj["exp"] as? NSNumber)?.doubleValue,
                  exp > now + 300 else { continue }
            if best == nil || exp > best!.expiresAt { best = (jwt, exp) }
        }
        return best
    }

    nonisolated static func isTrustedMediaURL(_ raw: String?) -> Bool {
        guard let raw, let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              (url.port == nil || url.port == 443),
              let host = url.host()?.lowercased() else { return false }
        return trustedAppleHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    nonisolated static func matches(
        title: String, artist: String, album: String?, durationMs: Int64?,
        foundTitle: String?, foundArtist: String?, foundAlbum: String?, foundDurationMs: Int64?,
        primaryArtist: String? = nil, foundPrimaryArtist: String? = nil
    ) -> Bool {
        let stopWords: Set<String> = ["feat", "ft", "featuring", "official", "video", "audio", "topic", "vevo"]
        func words(_ value: String?) -> Set<String> {
            guard let value else { return [] }
            let cleaned = value
                .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "VEVO", with: "", options: .caseInsensitive)
            let folded = cleaned.decomposedStringWithCompatibilityMapping
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !$0.isEmpty && !stopWords.contains($0) })
        }
        func similarity(_ a: String?, _ b: String?) -> Double {
            let wa = words(a), wb = words(b)
            guard !wa.isEmpty, !wb.isEmpty else { return 0 }
            return Double(wa.intersection(wb).count) / Double(max(wa.count, wb.count))
        }

        let reqArtist = words(artist)
        let actArtist = words(foundArtist)
        let reqPrimary = words(primaryArtist)
        let actPrimary = words(foundPrimaryArtist)
        let completeMatch = reqArtist == actArtist
        let primaryMatch = !reqPrimary.isEmpty && (reqPrimary == actPrimary || reqPrimary.isSubset(of: actArtist) || (!actPrimary.isEmpty && actPrimary.isSubset(of: reqArtist)))
        let subsetMatch = !reqArtist.isEmpty && !actArtist.isEmpty && (reqArtist.isSubset(of: actArtist) || actArtist.isSubset(of: reqArtist))
        guard !reqArtist.isEmpty, (completeMatch || primaryMatch || subsetMatch) else { return false }
        guard similarity(title, foundTitle) >= 0.75 else { return false }
        if let d1 = durationMs, d1 > 0, let d2 = foundDurationMs, abs(d1 - d2) > 10_000 { return false }
        if let a1 = album, !a1.isEmpty, let a2 = foundAlbum, !a2.isEmpty, similarity(a1, a2) < 0.5 { return false }
        return true
    }

    // MARK: Disk Cache

    private func lookupKey(for track: Track) -> String {
        let dur = track.duration > 0 ? String(Int(track.duration.rounded())) : ""
        let mode = Pref.canvasSharpest.on ? "sharp" : "std"
        return [mode, track.title.lowercased(), track.artist.lowercased(), track.album.lowercased(), dur].joined(separator: "|")
    }

    private func ensureIndexLoaded() {
        guard !indexLoaded else { return }
        indexLoaded = true
        if let data = try? Data(contentsOf: Self.indexFile),
           let decoded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) {
            index = decoded
        }
    }

    private func recordLookup(key: String, url: String?) {
        ensureIndexLoaded()
        index[key] = CacheEntry(url: url, at: Date().timeIntervalSince1970)
        if index.count > Self.maxEntries {
            let sorted = index.sorted { $0.value.at < $1.value.at }
            for (oldKey, _) in sorted.prefix(index.count - Self.maxEntries) { index.removeValue(forKey: oldKey) }
        }
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: Self.indexFile, options: .atomic)
        }
        measureStorage()
    }

    private func localFile(for trackID: String) -> URL? {
        let safe = trackID.replacingOccurrences(of: "/", with: "_")
        return Self.videoFolder.appending(path: "\(safe).mp4")
    }

    private func cacheVideoIfDirect(_ remote: URL, trackID: String) async {
        // Only cache direct MP4 files locally; HLS .m3u8 playlists stream natively via AVPlayer.
        guard remote.pathExtension.lowercased() == "mp4" else { return }
        guard let dest = await MainActor.run(body: { self.localFile(for: trackID) }),
              !FileManager.default.fileExists(atPath: dest.path) else { return }
        var req = URLRequest(url: remote, timeoutInterval: 25)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (tmp, resp) = try? await URLSession.shared.download(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(status) else { return }
        try? FileManager.default.createDirectory(at: Self.videoFolder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.moveItem(at: tmp, to: dest)
        await MainActor.run {
            self.urls[trackID] = dest
            self.measureStorage()
        }
    }
}
