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
    [00:03.60]Streetlights hum along the water
    [00:06.30]Every window holds a flame
    [00:09.00]I was folding up the evening
    [00:11.70]When the harbor said your name
    [00:14.40]
    [00:18.60]Oh, glass harbor
    [00:21.00]Keep the morning where it is
    [00:24.00]Oh, glass harbor
    [00:26.70]I am only made of this
    [00:30.00]Boats are sleeping in their numbers
    [00:32.70]Ropes are counting in the dark
    [00:35.40]You left pebbles in my pockets
    [00:38.10]I left footprints in the park
    [00:41.40]Oh, glass harbor
    [00:44.10]Keep the morning where it is
    [00:46.50]
    [00:50.10]Streetlights hum along the water
    [00:52.80]Every window holds a flame
    [00:55.50]I was folding up the evening
    [00:58.20]When the harbor said your name
    [01:00.90]
    [01:05.10]Oh, glass harbor
    [01:07.50]Keep the morning where it is
    [01:10.50]Oh, glass harbor
    [01:13.20]I am only made of this
    [01:16.50]Boats are sleeping in their numbers
    [01:19.20]Ropes are counting in the dark
    [01:21.90]You left pebbles in my pockets
    [01:24.60]I left footprints in the park
    [01:27.90]Oh, glass harbor
    [01:30.60]Keep the morning where it is
    [01:33.00]
    [01:36.60]Streetlights hum along the water
    [01:39.30]Every window holds a flame
    [01:42.00]I was folding up the evening
    [01:44.70]When the harbor said your name
    [01:47.40]
    [01:51.60]Oh, glass harbor
    [01:54.00]Keep the morning where it is
    [01:57.00]Oh, glass harbor
    [01:59.70]I am only made of this
    [02:03.00]Boats are sleeping in their numbers
    [02:05.70]Ropes are counting in the dark
    [02:08.40]You left pebbles in my pockets
    [02:11.10]I left footprints in the park
    [02:14.40]Oh, glass harbor
    [02:17.10]Keep the morning where it is
    [02:19.50]
    [02:23.10]Streetlights hum along the water
    [02:25.80]Every window holds a flame
    [02:28.50]I was folding up the evening
    [02:31.20]When the harbor said your name
    [02:33.90]
    [02:38.10]Oh, glass harbor
    [02:40.50]Keep the morning where it is
    [02:43.50]Oh, glass harbor
    [02:46.20]I am only made of this
    [02:49.50]Boats are sleeping in their numbers
    [02:52.20]Ropes are counting in the dark
    [02:54.90]You left pebbles in my pockets
    [02:57.60]I left footprints in the park
    [03:00.90]Oh, glass harbor
    [03:03.60]Keep the morning where it is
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
                            added: now.addingTimeInterval(-900_000)))
        library.add(tracks)
        library.setLyrics(LyricsCredit(source: "Demo").line + "\n" + lyrics, for: "demo-0-0")

        func pick(_ step: Int, _ from: Int) -> [Track] { stride(from: from, to: tracks.count - 1, by: step).map { tracks[$0] } }
        library.createPlaylist("Rainy window", tracks: pick(5, 2))
        library.createPlaylist("Morning run", tracks: pick(4, 1))
        library.createPlaylist("Sunday kitchen", tracks: pick(3, 0), pinned: true)
        library.createPlaylist("Late drive", tracks: pick(2, 0), pinned: true)
    }
}
