import AVFoundation
import SwiftUI
import XCTest
@testable import MochyIOS

@MainActor
final class LibraryTests: XCTestCase {
    private func song(_ id: String) -> Track { Track(id: id, title: "Song \(id)", artist: "Ada", album: "One", source: .demo) }

    func testAddsEachSongOnceAndLikesSongsFromASearch() {
        let library = Library(inMemory: true)
        XCTAssertEqual(library.add([song("a"), song("b"), song("a")]), 2)
        library.toggleLike(song("c"))
        XCTAssertEqual(library.liked.map(\.id), ["c"])
        XCTAssertEqual(library.tracks.count, 3)
        XCTAssertEqual(library.albums.first?.tracks.count, 3)
    }

    func testDeletingASongTakesItOutOfPlaylists() {
        let library = Library(inMemory: true)
        let playlist = library.createPlaylist("Mix", tracks: [song("a"), song("b")])
        library.add(song("b"), to: playlist)
        XCTAssertEqual(library.playlist(playlist.id)?.trackIDs, ["a", "b"])
        library.delete(song("a"))
        XCTAssertEqual(library.playlist(playlist.id)?.trackIDs, ["b"])
    }

    func testSearchShowsEachSourceAsItAnswers() async {
        let model = SearchModel(online: true), a = song("a"), b = song("b")
        model.text = "ab"
        await model.ask(\.tube) { [a] }
        XCTAssertEqual(model.found.tube.map(\.id), ["a"])
        XCTAssertTrue(model.looking, "The other sources are still out")
        await model.ask(\.songs) { throw URLError(.timedOut) }
        model.text = "abc"
        XCTAssertEqual(model.found.tube.map(\.id), ["a"], "The last results stay until there are new ones")
        await model.ask(\.songs) { [b] }
        XCTAssertEqual(model.found.songs.map(\.id), ["b"])
        XCTAssertTrue(model.found.tube.isEmpty, "Results of two searches don't mix")
        model.text = ""
        XCTAssertTrue(model.found.songs.isEmpty)
        XCTAssertFalse(model.looking)
    }

    func testFindsSongsByTheirLyrics() {
        let library = Library(inMemory: true)
        let named = Track(id: "1", title: "Paper boats", artist: "A", duration: 1, source: .file, location: "1"), sings = Track(id: "2", title: "Harbour", artist: "B", duration: 1, source: .file, location: "2")
        library.add([sings, named])
        library.setLyrics("[00:01.00]We fold our paper boats\n[00:04.00]and let them go", for: "2")
        XCTAssertEqual(library.search("paper boats").map(\.id), ["1", "2"], "Titles come first")
        XCTAssertEqual(library.search("let them go").map(\.id), ["2"])
        XCTAssertEqual(library.search("let").map(\.id), [], "Too short to look through lyrics")
    }

    func testReadsYouTubeReplies() throws {
        let found = Data("""
        {"items":[{"id":{"videoId":"aqz-KE-bpKQ"},"snippet":{"title":"Ada &amp; Bo - It&#39;s Us (Official Audio)","channelTitle":"Ada"}},
                  {"id":{},"snippet":{"title":"A channel","channelTitle":"x"}}]}
        """.utf8)
        let tracks = try YouTubeSearch.tracks(from: found)
        XCTAssertEqual(tracks.map(\.title), ["It's Us"])
        XCTAssertEqual(tracks.map(\.artist), ["Ada & Bo"])
        XCTAssertEqual(tracks.map(\.location), ["aqz-KE-bpKQ"])
        XCTAssertEqual(YouTubeSearch.seconds("PT1H2M3S"), 3723)
        XCTAssertEqual(YouTubeSearch.seconds("PT45S"), 45)
        XCTAssertEqual(YouTubeSearch.seconds("live"), 0)
    }

    func testReadsYouTubeMusicSearch() throws {
        func row(_ title: String, _ line: String, _ id: String?) -> String {
            """
            {"musicResponsiveListItemRenderer":{\(id.map { "\"playlistItemData\":{\"videoId\":\"\($0)\"}," } ?? "")
             "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"https://a.example/x=w60-h60-l90-rj"},{"url":"https://a.example/x=w120-h120-l90-rj"}]}}},
             "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\(title)"}]}}},
                            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[\(line.split(separator: "|").map { "{\"text\":\"\($0)\"}" }.joined(separator: ","))]}}}]}}
            """
        }
        let reply = Data("""
        {"contents":{"tabs":[{"shelf":{"contents":[\(row("Night Bus", "Ada| & |Bo| • |Late Lines| • |1:02:54", "aaaaaaaaaaa")),\(row("Single", "Cy| • |3:05", "bbbbbbbbbbb")),\(row("An artist", "Artist", nil))]}}]}}
        """.utf8)
        let songs = try YouTubeMusic.songs(from: reply)
        XCTAssertEqual(songs.map(\.id), ["ytm-aaaaaaaaaaa", "ytm-bbbbbbbbbbb"])
        XCTAssertEqual(songs.map(\.artist), ["Ada & Bo", "Cy"])
        XCTAssertEqual(songs.map(\.album), ["Late Lines", ""])
        XCTAssertEqual(songs.map(\.duration), [3774, 185])
        XCTAssertEqual(songs[0].artwork, "https://a.example/x=w544-h544-l90-rj")
        XCTAssertEqual(songs[0].video.source, .youtube)
        XCTAssertEqual(songs[0].video.location, "aaaaaaaaaaa")
    }

    func testTakesOnlyPlainYouTubeAddresses() throws {
        func reply(_ status: String, _ formats: String) -> Data {
            Data("{\"playabilityStatus\":{\"status\":\"\(status)\",\"reason\":\"Sign in\"},\"streamingData\":{\"adaptiveFormats\":[\(formats)]}}".utf8)
        }
        func format(_ type: String, _ rate: Int, _ address: String) -> String { "{\"mimeType\":\"\(type)\",\"bitrate\":\(rate),\"approxDurationMs\":\"173637\",\(address)}" }
        let low = format("audio/mp4; codecs=x", 50_000, "\"url\":\"https://r1.googlevideo.com/low\""), high = format("audio/mp4; codecs=x", 130_000, "\"url\":\"https://r1.googlevideo.com/high\"")
        let web = format("audio/webm; codecs=opus", 160_000, "\"url\":\"https://r1.googlevideo.com/web\""), scrambled = format("audio/mp4", 256_000, "\"signatureCipher\":\"s=abc\"")
        let sound = try YouTubeMusic.sound(from: reply("OK", [low, high, web, scrambled].joined(separator: ",")))
        XCTAssertEqual(sound.url.lastPathComponent, "high")
        XCTAssertEqual(sound.length, 173.637, accuracy: 0.001)
        XCTAssertEqual(try YouTubeMusic.sound(from: reply("OK", [high, low].joined(separator: ",")), small: true).url.lastPathComponent, "low")
        for bad in [reply("LOGIN_REQUIRED", high), reply("OK", scrambled), reply("OK", web), reply("OK", format("audio/mp4", 1, "\"url\":\"https://googlevideo.com.example/x\""))] {
            XCTAssertThrowsError(try YouTubeMusic.sound(from: bad)) { XCTAssertTrue($0 is YouTubeMusic.Refused) }
        }
    }

    /// Needs the network. YouTube often turns GitHub's computers away, then there is nothing to test.
    func testPlaysAYouTubeMusicSong() async throws {
        let songs: [Track]
        do {
            songs = try await YouTubeMusic.songs("mozart clarinet concerto adagio")
            _ = try await YouTubeMusic.sound(XCTUnwrap(songs.first).location)
        } catch { throw XCTSkip("YouTube Music doesn't answer here: \(error.localizedDescription)") }
        let player = PlayerModel(library: Library(inMemory: true))
        player.play(songs, title: "Search")
        for _ in 0..<60 where player.time < 2 && player.problem == nil { try await Task.sleep(for: .milliseconds(500)) }
        XCTAssertNil(player.problem)
        XCTAssertEqual(player.current?.source, .tube, "It went to YouTube's own player")
        XCTAssertGreaterThan(player.time, 1.5)
        XCTAssertEqual(player.duration, songs[0].duration, accuracy: 2)
        for _ in 0..<20 where player.stream.tap.latest() == nil { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertNotNil(player.stream.tap.latest(), "The equalizer gets no sound")
        // The end has to come at the song's real length.
        player.seek(to: player.duration - 3)
        for _ in 0..<40 where player.current?.id == songs[0].id { try await Task.sleep(for: .milliseconds(500)) }
        XCTAssertEqual(player.current?.id, songs[1].id)
        player.pause()
    }

    func testReadsAudiusRepliesAndLeavesOutPaidSongs() throws {
        let reply = Data("""
        {"data":[{"id":"JNXQ74Z","title":" Night Bus ","duration":200,"genre":"Lo-Fi","play_count":4401,"is_streamable":true,"access":{"stream":true},
                  "artwork":{"150x150":"https://a.example/content/x/150x150.jpg","480x480":"https://a.example/content/x/480x480.jpg"},
                  "user":{"id":"WgjyZZk","name":"Ada","track_count":3,"profile_picture":null}},
                 {"id":"paid1","title":"Paid","access":{"stream":false},"artwork":null,"user":{"id":"u","name":"Bo"}}]}
        """.utf8)
        let songs = try Audius.songs(from: reply)
        XCTAssertEqual(songs.map(\.id), ["au-JNXQ74Z"])
        let song = try XCTUnwrap(songs.first)
        XCTAssertEqual(song.title, "Night Bus")
        XCTAssertEqual(song.artistRoute, .onlineArtist(id: "WgjyZZk", name: "Ada"))
        XCTAssertEqual(song.artwork, "https://a.example/content/x/480x480.jpg")
        XCTAssertEqual(song.plays, 0, "plays by other people are not the user's")
        XCTAssertNotNil(Audius.stream("JNXQ74Z"))
        XCTAssertNil(Audius.stream("../users"))
    }

    func testDownloadsOnlyWhatArtistsOffer() throws {
        func offered(_ flags: String) throws -> Bool {
            try Audius.offered(Data(#"{"data":{"id":"a1","title":"Song","user":{"id":"u","name":"Ada"},\#(flags)}}"#.utf8))
        }
        XCTAssertTrue(try offered(#""is_downloadable":true,"access":{"stream":true,"download":true}"#))
        XCTAssertFalse(try offered(#""is_downloadable":false,"access":{"stream":true,"download":true}"#))
        XCTAssertFalse(try offered(#""is_downloadable":true,"access":{"stream":true,"download":false}"#))
        XCTAssertFalse(try offered(#""is_downloadable":true,"is_download_gated":true,"access":{"stream":true,"download":true}"#))
        XCTAssertNotNil(Downloads.never(Track(id: "demo-1", title: "Song", artist: "Ada", source: .demo, location: "1")))
        XCTAssertNotNil(Downloads.never(Track(id: "file-1", title: "Song", artist: "Ada", source: .file, location: "1")))
        XCTAssertNil(Downloads.never(Track(id: "ytm-1", title: "Song", artist: "Ada", source: .tube, location: "1")))
        XCTAssertNil(Downloads.never(Track(id: "mono-1", title: "Song", artist: "Ada", source: .monochrome, location: "1")))
        XCTAssertNil(Downloads.never(Track(id: "au-1", title: "Song", artist: "Ada", source: .audius, location: "1")))
    }

    /// Saves a real song and plays it with Offline mode on. Skipped when Audius is down or the artist took the offer back.
    func testPlaysADownloadedSongOffline() async throws {
        let library = Library(inMemory: true), downloads = Downloads.shared
        let song = Track(id: "au-8E16qXp", title: "A short one", artist: "Ada", duration: 29, source: .audius, location: "8E16qXp")
        downloads.remove(song.id)
        let answer = await downloads.save([song], in: library)
        guard let file = downloads.files[song.id] else { throw XCTSkip("Not saved: \(answer)") }
        XCTAssertEqual(answer, "Downloaded")
        XCTAssertEqual(library.kept.map(\.id), [song.id], "it joins the library")
        Prefs.shared.set(.offline, true)
        defer { Prefs.shared.set(.offline, false) }
        let player = PlayerModel(library: library)
        player.play([song], title: "Offline")
        for _ in 0..<40 where player.time < 1 && player.problem == nil { try await Task.sleep(for: .milliseconds(250)) }
        XCTAssertNil(player.problem)
        XCTAssertGreaterThan(player.time, 0.9)
        XCTAssertEqual(StreamInfo.format(song), "MP3")
        player.forget(song)
        library.delete(song)
        XCTAssertNil(downloads.files[song.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testOnlineSongsJoinTheLibraryOnlyWhenKept() {
        let library = Library(inMemory: true)
        let online = Track(id: "au-1", title: "Passing by", artist: "Ada", source: .audius, location: "1", artistID: "7")
        library.recordPlay(online)
        XCTAssertEqual(library.recent.map(\.id), ["au-1"])
        XCTAssertTrue(library.kept.isEmpty)
        library.toggleLike(online)
        XCTAssertEqual(library.kept.map(\.artistID), ["7"])
    }

    /// Asks the real lyrics service. Skipped when it can't be reached.
    func testFindsRealLyrics() async throws {
        let library = Library(inMemory: true), lyrics = LyricsModel(library: library)
        var track = Track(id: "au-2", title: "Blinding Lights", artist: "The Weeknd", source: .audius)
        track.duration = 200
        library.add([track])
        lyrics.load(track)
        for _ in 0..<50 where lyrics.state == .loading { try await Task.sleep(for: .milliseconds(500)) }
        if lyrics.state == .failed { throw XCTSkip("No lyrics service can be reached") }
        guard case .synced(let lines) = lyrics.state else { return XCTFail("No synced lyrics") }
        XCTAssertGreaterThan(lines.count, 10)
        lyrics.follow(100)
        XCTAssertNotNil(lyrics.current)
        // The next start reads them from the phone.
        XCTAssertNotNil(library.lyrics(for: track.id))
        XCTAssertNotNil(lyrics.credit)
    }

    /// Plays a real song from the online catalogue. Skipped when the network or the catalogue is down.
    func testStreamsAnOnlineSong() async throws {
        let songs: [Track]
        do { songs = try await Audius.trending() } catch { throw XCTSkip("Audius can't be reached: \(error)") }
        XCTAssertGreaterThan(songs.count, 5)
        let player = PlayerModel(library: Library(inMemory: true))
        player.play(songs, title: "Trending now")
        for _ in 0..<60 where player.time < 2 && player.problem == nil { try await Task.sleep(for: .milliseconds(500)) }
        XCTAssertNil(player.problem)
        XCTAssertGreaterThan(player.time, 1.5)
        // The bars around the cover get the song's real sound.
        for _ in 0..<20 where player.stream.tap.latest() == nil { try await Task.sleep(for: .milliseconds(250)) }
        let sound = try XCTUnwrap(player.stream.tap.latest())
        XCTAssertEqual(sound.mono.count, Spectrum.size)
        XCTAssertTrue(sound.mono.contains { abs($0) > 0.0001 }, "silence")
        player.seek(to: 30)
        try await Task.sleep(for: .seconds(4))
        XCTAssertGreaterThan(player.time, 29)
        player.next()
        XCTAssertEqual(player.current?.id, songs[1].id)
        player.pause()
        XCTAssertFalse(player.isPlaying)
    }

    func testBackgroundColoursAreMochys() {
        XCTAssertEqual(Artwork.hsl(0, 1, 0.5), SIMD3(1, 0, 0))
        XCTAssertEqual(Artwork.hsl(1 / 3, 1, 0.5).y, 1, accuracy: 0.001)
        // White turns into a mid grey, black never gets fully black.
        XCTAssertEqual(Artwork.vivid(hue: 0, saturation: 0, brightness: 1).x, 0.52, accuracy: 0.001)
        XCTAssertEqual(Artwork.vivid(hue: 0, saturation: 0, brightness: 0).x, 0.1, accuracy: 0.001)
        XCTAssertEqual(Artwork.softLight(SIMD3(repeating: 0.25)).x, 0.5, accuracy: 0.001)
    }

    func testHomeOrderSurvivesHidingAndNewRows() {
        var order = HomeOrder()
        order.hide(.pinned)
        order.shown.move(fromOffsets: [0], toOffset: 3)
        let read = HomeOrder(rawValue: order.rawValue)
        XCTAssertEqual(read.shown, order.shown)
        XCTAssertEqual(read.hidden, [.pinned])
        // A list saved before some rows existed, with a name nobody knows any more.
        let old = HomeOrder(rawValue: "artists,gone,-videos,recent")
        XCTAssertEqual(Array(old.shown.prefix(2)), [.artists, .recent])
        XCTAssertEqual(old.shown.count, HomePart.allCases.count - 1)
        XCTAssertEqual(HomeOrder(rawValue: "").shown, HomePart.allCases)
    }

    /// The whole path of source A: pick a file, copy it in, play it, delete it.
    func testImportsAndPlaysAFile() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Test tone.wav")
        try Self.tone(seconds: 3).write(to: file)
        let junk = FileManager.default.temporaryDirectory.appending(path: "broken.mp3")
        try Data("not music".utf8).write(to: junk)

        let read = await ImportedMusic.read([file, junk, file])
        XCTAssertEqual(read.failed, ["broken.mp3"])
        let library = Library(inMemory: true)
        XCTAssertEqual(library.add(read.tracks), 1, "the same file twice is one song")
        let track = try XCTUnwrap(library.tracks.first)
        XCTAssertEqual(track.title, "Test tone")
        XCTAssertEqual(track.duration, 3, accuracy: 0.1)

        let player = PlayerModel(library: library)
        player.play([track], title: "Test")
        // A cold simulator can take a second to start its first sound.
        for _ in 0..<50 where player.time <= 0.3 { try await Task.sleep(for: .seconds(0.1)) }
        XCTAssertNil(player.problem)
        XCTAssertTrue(player.isPlaying)
        XCTAssertGreaterThan(player.time, 0.3)
        player.seek(to: 2)
        player.pause()
        XCTAssertEqual(player.time, 2, accuracy: 0.2)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(library.tracks.first?.plays, 1)

        let copy = ImportedMusic.folder.appending(path: track.location)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        player.forget(track)
        library.delete(track)
        XCTAssertNil(player.current)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the original stays")
    }

    /// At this file's sample rate 440 Hz belongs in band 16 of the 40.
    func testSoundBarsShowTheRealPitch() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Pitch.wav")
        try Self.tone(seconds: 3).write(to: file)
        let spectrum = Spectrum()
        let found = await spectrum.levels(of: file, at: 1.5)
        let levels = try XCTUnwrap(found)
        let loudest = try XCTUnwrap(levels.indices.max { levels[$0] < levels[$1] })
        XCTAssertEqual(levels.count, Spectrum.bands)
        XCTAssertTrue((15...17).contains(loudest), "band \(loudest)")
        XCTAssertLessThan(levels[35], levels[loudest] / 2)
        let past = await spectrum.levels(of: file, at: 9)
        XCTAssertNil(past, "past the end of the song")
    }

    /// A quiet 440 Hz WAV file, 16-bit mono.
    private static func tone(seconds: Int) -> Data {
        let rate = 22_050
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = rate * seconds * 2
        data.append(Data("RIFF".utf8)); put(UInt32(36 + bytes)); data.append(Data("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(Data("data".utf8)); put(UInt32(bytes))
        for i in 0..<(rate * seconds) { put(Int16(3000 * sin(Double(i) * 2 * .pi * 440 / Double(rate)))) }
        return data
    }
}
