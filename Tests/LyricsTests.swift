import MediaPlayer
import XCTest
@testable import MochyIOS

final class LyricsTests: XCTestCase {
    func testParsesStampsBreaksAndRepeatedLines() {
        let lines = LRC.parse("[ar:Someone]\r\n[00:12.50] Second\r\n[00:01.00][01:02.250]Chorus\r\n[00:20.00]\r\nno stamp")
        XCTAssertEqual(lines.map(\.time), [1, 12.5, 20, 62.25])
        XCTAssertEqual(lines.map(\.text), ["Chorus", "Second", "", "Chorus"])
        XCTAssertEqual(lines.map(\.id), [0, 1, 2, 3])
        XCTAssertTrue(LRC.parse("Just words\nand more words").isEmpty)
    }

    func testReadsTheTimeOfEveryWord() {
        let lines = LRC.parse("[00:01.00]<00:01.00>Boats <00:01.50>are <00:02.00>sleep<00:02.30>ing<00:03.00>\n[00:09.00]<00:09.00>Ropes<00:10.00>\n[00:11.00]No times I <3 you")
        XCTAssertEqual(lines.map(\.text), ["Boats are sleeping", "", "Ropes", "No times I <3 you"], "six quiet seconds get an empty line")
        XCTAssertEqual(lines[0].words.map(\.start), [1, 1.5, 2])
        XCTAssertEqual(lines[0].words.last?.end, 3)
        XCTAssertEqual(lines[1].time, 3)
        XCTAssertTrue(lines[3].words.isEmpty)
        XCTAssertEqual(LyricScript(lines).words(of: 0), lines[0].words)
    }

    func testTurnsTTMLIntoLRC() throws {
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><head><metadata><ttm:title>Not a line</ttm:title></metadata></head><body><div>
          <p begin="1:00.500" end="1:03.000"><span begin="1:00.500" end="1:01.000">Glass</span> <span begin="1:01.000" end="1:01.200">har</span><span begin="1:01.200" end="1:01.500">bor</span> <span begin="1:02.000" end="1:03.000">&amp; me</span><span ttm:role="x-bg"><span begin="1:02.500" end="1:03.000">(ooh)</span></span></p>
          <p begin="00:01:05.000" end="00:01:06.000">A whole line</p>
        </div></body></tt>
        """
        let lines = LRC.parse(try XCTUnwrap(TTML.lrc(Data(ttml.utf8))))
        XCTAssertEqual(lines.map(\.text), ["Glass harbor & me", "A whole line"])
        XCTAssertEqual(lines.map(\.time), [60.5, 65])
        XCTAssertEqual(lines[0].words.map(\.text), ["Glass", "harbor", "&", "me"])
        XCTAssertEqual(lines[0].words[1].end, 61.5, accuracy: 0.001, "a breath before the next word")
        XCTAssertEqual(TTML.lrc(Data("<tt><body><p>No times</p><p>at all</p></body></tt>".utf8)), "No times\nat all")
        XCTAssertNil(TTML.lrc(Data("nonsense".utf8)))
    }

    func testStoredLyricsKeepTheirCredit() {
        let credit = LyricsCredit(source: "Unison", link: "https://unison.betterlyrics.org/song/x", by: "a|b]", byLink: "https://unison.betterlyrics.org/curator/y")
        let (from, words) = LyricsCredit.split(credit.line + "\n[00:01.00]<00:01.00>Glass <00:02.00>harbor")
        XCTAssertEqual(from?.source, "Unison")
        XCTAssertEqual(from?.by, "a b ")
        XCTAssertEqual(from?.byLink, credit.byLink)
        XCTAssertEqual(LRC.text(credit.line + "\n" + words), "Glass harbor")
        XCTAssertNil(LyricsCredit.split("[00:01.00]old lyrics").credit)
        // A song without lyrics is looked up again after a week.
        let now = Date(timeIntervalSince1970: 1_800_000_000), miss = LyricsCredit.miss(now)
        XCTAssertEqual(LyricsCredit.split(miss).words, "")
        XCTAssertNil(LyricsCredit.split(miss).credit)
        XCTAssertFalse(LyricsCredit.isStale(miss, now.addingTimeInterval(6 * 86400)))
        XCTAssertTrue(LyricsCredit.isStale(miss, now.addingTimeInterval(8 * 86400)))
        XCTAssertTrue(LyricsCredit.isStale("", now))
        XCTAssertFalse(LyricsCredit.isStale(credit.line + "\nwords", now))
    }

    func testPicksTheSameSongFromTheCatalogue() {
        func hit(_ title: String, _ artist: String, _ length: Double) -> LyricsSource.Hit { .init(isrc: "AB1234567890", title: title, artist: artist, duration: length) }
        var track = Track(id: "x", title: "Glass Harbor", artist: "Mira Sol, Someone", source: .audius)
        track.duration = 200
        let right = hit("Glass Harbor (Remastered 2011)", "Mira Sól", 202)
        XCTAssertEqual(LyricsSource.best([hit("Glass Harbor", "Mira Sol", 90), hit("Glass Harbor", "Other", 200), hit("Glass", "Mira Sol", 200), right], for: track)?.duration, 202)
        XCTAssertNil(LyricsSource.best([hit("Glass Harbor", "", 200)], for: track))
    }

    /// Asks each real service for a well known song. One that is down is only reported.
    func testEveryLyricsServiceAnswers() async throws {
        var track = Track(id: "x", title: "Blinding Lights", artist: "The Weeknd", source: .audius)
        track.album = "After Hours"; track.duration = 200
        let song = track
        let answers = await withTaskGroup(of: (LyricsSource, Result<String?, Error>).self) { group in
            for source in LyricsSource.allCases { group.addTask { do { return (source, .success(try await source.ask(song))) } catch { return (source, .failure(error)) } } }
            return await group.reduce(into: [LyricsSource: Result<String?, Error>]()) { $0[$1.0] = $1.1 }
        }
        var found = 0
        for (source, answer) in answers {
            switch answer {
            case .success(let text?):
                let lines = LRC.parse(text)
                print("LYRICS \(source.rawValue): \(lines.count) lines, \(lines.filter { !$0.words.isEmpty }.count) with timed words")
                XCTAssertEqual(LyricsCredit.split(text).credit?.source, source.rawValue)
                XCTAssertFalse(lines.contains { $0.text.contains("<0") }, "A time was left in the text")
                found += 1
            case .success(nil): print("LYRICS \(source.rawValue): doesn't have it")
            case .failure(let error): print("LYRICS \(source.rawValue): \(error)")
            }
        }
        if found == 0 { throw XCTSkip("No lyrics service can be reached") }
    }

    func testFindsTheLineBeingSung() {
        let lines = LRC.parse("[00:05.00]a\n[00:10.00]b")
        XCTAssertNil(LRC.index(at: 0, in: lines))
        XCTAssertEqual(LRC.index(at: 5, in: lines), 0)
        XCTAssertEqual(LRC.index(at: 99, in: lines), 1)
    }

    func testPicksTheRecordingWithTheRightLength() {
        let live = LRCLIB.Song(duration: 400, syncedLyrics: "[00:01.00]live")
        let plain = LRCLIB.Song(duration: 201, plainLyrics: "plain")
        let synced = LRCLIB.Song(duration: 198, syncedLyrics: "[00:01.00]synced")
        XCTAssertEqual(LRCLIB.best([live, plain, synced], duration: 200)?.text, "[00:01.00]synced")
        XCTAssertEqual(LRCLIB.best([live, plain], duration: 200)?.text, "plain")
        XCTAssertNil(LRCLIB.best([live], duration: 200))
    }

    func testSplitsVideoTitles() {
        func clean(_ title: String, _ channel: String) -> [String] {
            let name = SongTitle.clean(title, channel: channel)
            return [name.artist, name.title]
        }
        XCTAssertEqual(clean("Mira Sol - Glass Harbor (Official Video)", "MiraSolVEVO"), ["Mira Sol", "Glass Harbor"])
        XCTAssertEqual(clean("Glass Harbor [Lyrics]", "Mira Sol - Topic"), ["Mira Sol", "Glass Harbor"])
        XCTAssertEqual(clean("Glass Harbor (Live)", "Mira Sol"), ["Mira Sol", "Glass Harbor (Live)"])
    }

    func testSharesALinesTimeOutOverItsWords() {
        // The second line is short on time, so the third comes in while it is still being sung.
        let script = LyricScript(LRC.parse("[00:10.00]Boats are sleeping\n[00:20.00]Ropes are counting\n[00:22.00]Pebbles\n[00:24.00]"))
        XCTAssertEqual(script.lines.map(\.id), [0, 1, 2])
        let words = script.lines[0].words
        XCTAssertEqual(words.map(\.text), ["Boats", "are", "sleeping"])
        XCTAssertEqual(words[0].start, 10)
        XCTAssertEqual(words[2].end, 12.7, accuracy: 0.001, "never slower than 0.9 seconds a word")
        XCTAssertEqual(words[1].start, words[0].end)
        XCTAssertFalse(script.lines[0].overlaps)
        XCTAssertEqual(try XCTUnwrap(script.lines[0].exit), 13.15, accuracy: 0.001, "a long break follows")
        XCTAssertTrue(script.lines[1].overlaps)
        XCTAssertEqual(script.visible(at: 21.7).map(\.id), [1, 2])
        XCTAssertTrue(script.visible(at: 16).isEmpty)
        XCTAssertNil(script.lines[2].exit)
        XCTAssertTrue(LyricScript().visible(at: 1).isEmpty)
    }

    func testCurvedSeekBarFollowsTheFinger() {
        let ring = Ring(width: 393)
        let (start, end) = ring.ends(1), r = ring.barRadius(1)
        XCTAssertEqual(ring.point(start, r).x, 64, accuracy: 0.01)
        XCTAssertEqual(ring.point(end, r).x, 393 - 52, accuracy: 0.01)
        XCTAssertEqual(ring.fraction(at: ring.point(start, r)), 0, accuracy: 0.001)
        XCTAssertEqual(ring.fraction(at: ring.point((start + end) / 2, r)), 0.5, accuracy: 0.001)
        XCTAssertEqual(ring.fraction(at: CGPoint(x: 392, y: 20)), 1)
        // Along the rim at its lowest point is sideways, across it is up and down.
        let low = ring.point(.pi / 2, r)
        XCTAssertGreaterThan(ring.along(low, CGSize(width: 20, height: 0)), 0.99)
        XCTAssertLessThan(ring.along(low, CGSize(width: 0, height: 20)), 0.01)
    }

    func testCutsALineForTheIsland() {
        let plain = LyricLine(id: 0, time: 10, text: "One two three four five six")
        XCTAssertEqual(plain.pieces(until: 20).map(\.text), ["One two ", "three four ", "five six"])
        XCTAssertEqual(plain.pieces(until: 20).map { $0.time.rounded() }, [10, 13, 17])
        // Words with times of their own come up when they are sung.
        var timed = plain
        timed.words = plain.text.split(separator: " ").enumerated().map { TimedWord(text: String($1), start: 10 + Double($0), end: 11 + Double($0)) }
        XCTAssertEqual(timed.pieces(until: 20).map(\.time), [10, 12, 14])
        XCTAssertEqual(LyricLine(id: 0, time: 0, text: "Short").pieces(until: 5).map(\.text), ["Short"])
        XCTAssertTrue(LyricLine(id: 0, time: 0, text: "").pieces(until: 5).isEmpty)
    }

    /// The system takes no more than 4 KB for the words and the picture.
    @MainActor func testTheIslandStaysSmall() async throws {
        let loaded = await Artwork.load(.generated("Paper Lanterns"), large: false)
        let cover = try XCTUnwrap(Island.tiny(try XCTUnwrap(loaded), room: 1000), "no picture fits")
        let long = String(repeating: "गीत", count: 400)
        let song = (0..<200).map { SungLine.Part(at: Double($0) * 3, text: "गीत \(UUID())", opens: true) }
        let (words, whole) = SungLine.pack(song, limit: 1500)
        XCTAssertFalse(whole)
        let kept = SungLine.unpack(words)
        XCTAssertGreaterThan(kept.count, 10)
        XCTAssertEqual(kept.dropLast(), song.prefix(kept.count - 1))
        XCTAssertEqual(kept.last, SungLine.Part(at: song[kept.count - 1].at, text: "", opens: true))
        let state = SungLine.ContentState(title: Island.cut(long, 160), artist: Island.cut(long, 120), start: Date(), words: words, cover: cover)
        XCTAssertLessThan(try JSONEncoder().encode(state).count, 4000)
    }

    /// iOS leaves the island empty when its drawing gets heavier than 2 MB.
    func testALongSongDoesNotEmptyTheIsland() {
        let song = (0..<300).map { SungLine.Part(at: Double($0), text: "la la", opens: $0 % 3 == 0) }
        let (words, whole) = SungLine.pack(song, limit: 1500)
        let kept = SungLine.unpack(words)
        XCTAssertFalse(whole)
        XCTAssertGreaterThan(kept.count, 80)
        XCTAssertLessThan(kept.count * 10 + SungLine.lines(kept).count * 13, 1650)
    }

    func testPutsTheIslandsPartsBackTogether() {
        let parts = [SungLine.Part(at: 0, text: "", opens: true), .init(at: 6, text: "Two of ", opens: true), .init(at: 7.5, text: "them", opens: false), .init(at: 61.2, text: "Last", opens: true)]
        let (words, whole) = SungLine.pack(parts, limit: 1500)
        XCTAssertTrue(whole)
        XCTAssertEqual(SungLine.unpack(words), parts)
        XCTAssertEqual(SungLine.lines(parts).map(\.text), ["", "Two of them", "Last"])
        XCTAssertTrue(SungLine.unpack(Data()).isEmpty)
    }

    /// iOS's own music display is what stays right for every song, because it takes changes while the app plays behind others.
    @MainActor func testTheMusicDisplaySaysTheSungLine() async throws {
        Prefs.shared.set(.islandLyrics, true)
        defer { Prefs.shared.set(.islandLyrics, false) }
        let library = Library(inMemory: true), song = Track(id: "island-1", title: "Harbor", artist: "Ada", duration: 60, source: .demo)
        library.add([song])
        library.setLyrics("[00:00.00]First line\n[00:30.00]Second line\n[00:50.00]", for: song.id)
        let player = PlayerModel(library: library)
        func said() -> [String?] { [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist].map { MPNowPlayingInfoCenter.default().nowPlayingInfo?[$0] as? String } }
        player.play([song], title: "")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(said(), ["First line", "Harbor - Ada"])
        // The app is behind others now.
        player.active = false
        player.seek(to: 31)
        player.lyrics.follow(31)
        XCTAssertEqual(said(), ["Second line", "Harbor - Ada"])
        player.lyrics.follow(51)
        XCTAssertEqual(said(), ["Harbor", "Ada"])
        player.pause()
    }
}
