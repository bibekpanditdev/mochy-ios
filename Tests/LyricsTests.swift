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
}
