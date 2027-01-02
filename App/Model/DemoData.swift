import Foundation

/// Invented songs for the `-demo` launch argument, used by the screenshots. No real artists, lyrics or artwork.
enum DemoData {
    private static let albums: [(title: String, artist: String, genre: String, songs: [String])] = [
        ("Paper Lanterns", "Mira Sol", "Dream pop", ["Glass Harbor", "Slow Bloom", "Paper Lanterns", "Night Swimming Lessons", "Salt and Cedar"]),
        ("Low Orbit", "The Quiet Engines", "Electronic", ["Low Orbit", "Signal Drift", "Halogen", "Return Window"]),
        ("Field Notes", "June Okafor", "Folk", ["Porch Light", "Field Notes", "Honest Weather"]),
        ("Neon Orchard", "Tokyo Fern", "City pop", ["Neon Orchard", "Last Train Radio", "Umbrella Season", "Vending Machine Moon"]),
        ("Afterimage", "Cassius Vale", "R&B", ["Afterimage", "Velvet Hours", "Call Me Slowly"]),
        ("Northern Rooms", "Ingrid Holm", "Ambient", ["Northern Rooms", "Frost Line", "Hush, Now"]),
        ("Loud Garden", "Dandelion Riot", "Indie rock", ["Loud Garden", "Bitter Lemon", "Two Left Shoes"]),
        ("Midnight Ledger", "Otis Marlowe", "Jazz", ["Midnight Ledger", "Blue Receipt", "Corner Booth"]),
    ]

    static let lyrics = """
    [00:00.00]
    [00:06.00]Streetlights hum along the water
    [00:10.50]Every window holds a flame
    [00:15.00]I was folding up the evening
    [00:19.50]When the harbor said your name
    [00:24.00]
    [00:31.00]Oh, glass harbor
    [00:35.00]Keep the morning where it is
    [00:40.00]Oh, glass harbor
    [00:44.50]I am only made of this
    [00:50.00]Boats are sleeping in their numbers
    [00:54.50]Ropes are counting in the dark
    [00:59.00]You left pebbles in my pockets
    [01:03.50]I left footprints in the park
    [01:09.00]Oh, glass harbor
    [01:13.50]Keep the morning where it is
    """

    @MainActor static func fill(_ library: Library) {
        let now = Date()
        var tracks: [Track] = []
        for (a, album) in albums.enumerated() {
            for (s, title) in album.songs.enumerated() {
                let n = tracks.count
                tracks.append(Track(
                    id: "demo-\(a)-\(s)", title: title, artist: album.artist, album: album.title, genre: album.genre,
                    number: s + 1, duration: TimeInterval(152 + (n * 37) % 140), source: .demo,
                    format: n % 3 == 0 ? "FLAC" : "AAC", liked: n % 4 == 0, plays: n % 5 == 3 ? 0 : (n * 7) % 23 + 1,
                    lastPlayed: n % 5 == 3 ? nil : now.addingTimeInterval(TimeInterval(-3600 * ((n * 11) % 29 + 1))),
                    added: now.addingTimeInterval(TimeInterval(-86_400 * a - s))))
            }
        }
        // A Creative Commons film from the Blender Foundation, to try the official YouTube player.
        tracks.append(Track(id: "yt-aqz-KE-bpKQ", title: "Big Buck Bunny", artist: "Blender", duration: 635,
                            source: .youtube, location: "aqz-KE-bpKQ",
                            artwork: "https://i.ytimg.com/vi/aqz-KE-bpKQ/mqdefault.jpg",
                            saved: true, added: now.addingTimeInterval(-900_000)))
        library.add(tracks)
        library.setLyrics(LyricsCredit(source: "Demo").line + "\n" + lyrics, for: "demo-0-0")

        func pick(_ step: Int, _ from: Int) -> [Track] { stride(from: from, to: tracks.count - 1, by: step).map { tracks[$0] } }
        library.createPlaylist("Rainy window", tracks: pick(5, 2))
        library.createPlaylist("Morning run", tracks: pick(4, 1))
        library.createPlaylist("Sunday kitchen", tracks: pick(3, 0), pinned: true)
        library.createPlaylist("Late drive", tracks: pick(2, 0), pinned: true)
    }
}
