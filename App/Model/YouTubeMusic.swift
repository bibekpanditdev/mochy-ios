import Foundation

/// YouTube Music's songs without a key or an account, asked for the way InnerTubeX does it (GPL-3.0, MetrolistGroup, github.com/MetrolistGroup/innertubex).
///
/// YouTube offers no public way to do this, so it can stop working any day. Only plain addresses are used. When YouTube scrambles them,
/// wants a sign-in or checks for robots, this gives up and the song goes to YouTube's own player.
enum YouTubeMusic {
    /// YouTube keeps this song to its own player.
    struct Refused: LocalizedError {
        let reason: String
        var errorDescription: String? { "YouTube didn't give out this song. \(reason)" }
    }

    struct Sound: Equatable {
        let url: URL
        let length: TimeInterval
    }

    static var allowed: Bool { Pref.innerTube.on && Pref.nodeYouTube.on && !Pref.offline.on }

    static func songs(_ text: String) async throws -> [Track] {
        // The last part asks for songs only, without videos, albums and artists.
        try songs(from: await post("search", web, ["query": text, "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA=="]))
    }

    static func sound(_ id: String) async throws -> Sound {
        guard id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { throw Refused(reason: "Its address is not valid.") }
        var client = headset
        client["visitorData"] = try await visitor()
        return try sound(from: await post("player", client, ["videoId": id, "contentCheckOk": true, "racyCheckOk": true]), small: Connection.shared.saving)
    }

    // MARK: Reading

    static func songs(from data: Data) throws -> [Track] {
        rows(in: try JSONSerialization.jsonObject(with: data)).compactMap { row in
            let columns = (row["flexColumns"] as? [[String: Any]] ?? []).map { column -> String in
                let text = (column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any]
                return (text?["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
            }
            guard let id = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String, columns.count > 1, !columns[0].isEmpty else { return nil }
            // "Artist • Album • 2:54"
            var facts = columns[1].components(separatedBy: " • ")
            let length = facts.last.flatMap(seconds) ?? 0
            if length > 0 { facts.removeLast() }
            let thumbnail = (row["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
            let pictures = (thumbnail?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
            let cover = (pictures?.last?["url"] as? String ?? "").replacing(/=w\d+-h\d+/, with: "=w544-h544")
            return Track(id: "ytm-\(id)", title: columns[0], artist: facts.first ?? "", album: facts.count > 1 ? facts[1] : "", duration: length,
                         source: .tube, location: id, artwork: cover)
        }
        .filter { !Pref.hides($0.artist) }
    }

    /// The best sound an iPhone can play, or the smallest one to save data.
    static func sound(from data: Data, small: Bool = false) throws -> Sound {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.playabilityStatus?.status == "OK" else { throw Refused(reason: reply.playabilityStatus?.reason ?? "") }
        let sounds = (reply.streamingData?.adaptiveFormats ?? []).filter { $0.mimeType.hasPrefix("audio/mp4") && $0.address != nil }.sorted { ($0.bitrate ?? 0) < ($1.bitrate ?? 0) }
        guard let pick = small ? sounds.first : sounds.last, let url = pick.address else { throw Refused(reason: "It plays only in YouTube's own player.") }
        return Sound(url: url, length: (Double(pick.approxDurationMs ?? "") ?? 0) / 1000)
    }

    private struct Reply: Decodable {
        struct Status: Decodable { var status: String; var reason: String? }
        struct Streams: Decodable { var adaptiveFormats: [Format]? }
        struct Format: Decodable {
            var mimeType: String
            var bitrate: Int?
            var url: String?
            var approxDurationMs: String?
            var address: URL? { url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" && $0.host()?.hasSuffix(".googlevideo.com") == true ? $0 : nil } }
        }
        var playabilityStatus: Status?
        var streamingData: Streams?
    }

    /// The songs lie deep in the reply, and the way there changes often.
    private static func rows(in node: Any) -> [[String: Any]] {
        if let list = node as? [Any] { return list.flatMap(rows) }
        guard let box = node as? [String: Any] else { return [] }
        if let row = box["musicResponsiveListItemRenderer"] as? [String: Any] { return [row] }
        return box.values.flatMap(rows)
    }

    /// Reads 2:54 and 1:02:03.
    private static func seconds(_ clock: String) -> TimeInterval? {
        let parts = clock.split(separator: ":").map { Double($0) }
        guard parts.count > 1, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    // MARK: Asking

    private static let web: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": "1.20260707.12.00", "hl": "en", "gl": "US"]
    /// YouTube's app for Apple's headset, the one that gets plain addresses for a sound an iPhone can play.
    private static let headset: [String: Any] = ["clientName": "VISIONOS", "clientVersion": "1.02", "osName": "visionOS", "osVersion": "26.5.23O471",
                                                 "deviceMake": "Apple", "deviceModel": "RealityDevice17,1", "hl": "en", "gl": "US"]

    /// The number YouTube gives to a visitor without an account. Forgotten when the app closes.
    @MainActor private static var known: String?
    @MainActor private static func visitor() async throws -> String {
        if let known { return known }
        struct Answer: Decodable { struct Context: Decodable { var visitorData: String }; var responseContext: Context }
        let number = try JSONDecoder().decode(Answer.self, from: await post("visitor_id", web, [:])).responseContext.visitorData
        known = number
        return number
    }

    private static func post(_ path: String, _ client: [String: Any], _ body: [String: Any]) async throws -> Data {
        guard allowed else { throw YouTubeSearch.Failure.refused(Pref.offline.on ? "Offline mode is on." : "YouTube is switched off in App Manager.") }
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/\(path)?prettyPrint=false")!, timeoutInterval: Pref.wait)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("MochyIOS/0.1", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body.merging(["context": ["client": client]]) { $1 })
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw path == "player" ? Refused(reason: "It answered with an error (\(status)).") : YouTubeSearch.Failure.server(status) }
        return data
    }
}
