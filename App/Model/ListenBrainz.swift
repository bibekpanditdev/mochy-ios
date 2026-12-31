import Foundation

/// Tells listenbrainz.org what was played, once the user pasted their token. It is open and takes anybody's listens.
enum ListenBrainz {
    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// The name of the account a token belongs to.
    static func user(_ token: String) async throws -> String {
        struct Reply: Decodable { var valid: Bool; var user_name: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: await send("validate-token", token, nil))
        guard reply.valid, let name = reply.user_name else { throw Failure(errorDescription: "ListenBrainz doesn't know this token.") }
        return name
    }

    /// Their rule: half the song or four minutes, whichever comes first.
    static func counts(_ seconds: TimeInterval, of duration: TimeInterval) -> Bool { seconds >= min(duration > 0 ? duration / 2 : 240, 240) }

    static func submit(_ track: Track, seconds: TimeInterval, at start: Date) {
        guard track.source != .demo, !Pref.offline.on, counts(seconds, of: track.duration), let token = APIKey.listenBrainz.read() else { return }
        Task {
            do { _ = try await send("submit-listens", token, body(track, at: start)) } catch { await Log.write("ListenBrainz: \(error.localizedDescription)", .app) }
        }
    }

    static func body(_ track: Track, at start: Date) throws -> Data {
        var about: [String: Any] = ["artist_name": track.artist, "track_name": track.title,
                                    "additional_info": ["media_player": "Mochy", "duration_ms": Int(track.duration * 1000)]]
        if !track.album.isEmpty { about["release_name"] = track.album }
        return try JSONSerialization.data(withJSONObject: ["listen_type": "single", "payload": [["listened_at": Int(start.timeIntervalSince1970), "track_metadata": about]]])
    }

    private static func send(_ path: String, _ token: String, _ body: Data?) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://api.listenbrainz.org/1/\(path)")!, timeoutInterval: 20)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure(errorDescription: "ListenBrainz answered with an error (\(status)).") }
        return data
    }
}
