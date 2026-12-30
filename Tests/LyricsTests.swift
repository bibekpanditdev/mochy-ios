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
}
