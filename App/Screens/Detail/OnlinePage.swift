import SwiftUI

/// A playlist or a genre from Audius, loaded when it opens.
struct OnlinePage: View {
    let title: String
    var by = ""
    var cover: Cover?
    var id: String?
    let load: () async throws -> [Track]
    @State private var tracks: [Track]?
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        let songs = tracks ?? []
        CollectionPage(title: title, creators: by.isEmpty ? names(songs) : by, cover: cover ?? songs.first?.cover ?? .generated(title), tracks: songs,
                       online: CollectionPage.Online(id: id, loading: tracks == nil && problem == nil, problem: problem) { attempt += 1 })
            .task(id: attempt) {
                guard tracks == nil else { return }
                problem = nil
                do { tracks = try await load() } catch {
                    if !Task.isCancelled { problem = error.localizedDescription }
                }
            }
    }
}
