import XCTest
@testable import MochyIOS

final class PlayQueueTests: XCTestCase {
    private func song(_ name: String) -> Track { Track(id: name, title: name, artist: "x", source: .demo) }
    private func queue(_ names: String, at index: Int = 0) -> PlayQueue {
        var queue = PlayQueue()
        queue.start(names.map { song(String($0)) }, at: index, title: "Test")
        return queue
    }
    private func order(_ queue: PlayQueue) -> String { queue.items.map(\.track.id).joined() }

    func testAdvanceStopsAtTheEndUnlessRepeating() {
        var q = queue("abc", at: 1)
        XCTAssertTrue(q.advance(ended: true))
        XCTAssertFalse(q.advance(ended: true))
        XCTAssertEqual(q.current?.track.id, "c")
        q.repeatMode = .all
        XCTAssertTrue(q.advance(ended: true))
        XCTAssertEqual(q.current?.track.id, "a")
    }

    func testRepeatOneRepeatsOnlyWhenTheSongEndsByItself() {
        var q = queue("ab")
        q.repeatMode = .one
        XCTAssertTrue(q.advance(ended: true))
        XCTAssertEqual(q.current?.track.id, "a")
        XCTAssertTrue(q.advance(ended: false))
        XCTAssertEqual(q.current?.track.id, "b")
    }

    func testPlayNextGoesFirstAndEnqueueGoesAfterOtherManualSongs() {
        var q = queue("abc")
        q.enqueue(song("1"))
        q.enqueue(song("2"))
        q.playNext(song("0"))
        XCTAssertEqual(order(q), "a012bc")
    }

    func testShuffleKeepsTheCurrentSongAndUndoRestoresTheOrder() {
        var q = queue("abcdefgh", at: 3)
        q.enqueue(song("1"))
        q.toggleShuffle()
        XCTAssertEqual(q.current?.track.id, "d")
        XCTAssertEqual(q.upcoming.first?.track.id, "1")
        XCTAssertEqual(Set(order(q)), Set("abcdefgh1"))
        q.toggleShuffle()
        XCTAssertEqual(order(q), "abcd1efgh")
        XCTAssertEqual(q.index, 3)
    }

    func testTheReelStopsOnTheWinner() {
        for (start, winner, count) in [(0, 3, 10), (7, 7, 10), (41, 0, 6), (5, 4, 5)] {
            let end = Reel.landing(from: start, winner: winner, of: count, seconds: 4)
            XCTAssertEqual(end % count, winner)
            XCTAssertGreaterThanOrEqual(end - start, count * 3)
            XCTAssertEqual(Reel.distance(winner, at: Double(end), of: count), 0)
        }
        XCTAssertEqual(Reel.distance(9, at: 0, of: 10), -1, "the last cover sits just above the first")
    }

    func testRemoveMoveAndClearKeepTheCurrentSong() {
        var q = queue("abcdef", at: 2)
        q.remove(id: q.items[0].id)
        XCTAssertEqual(q.current?.track.id, "c")
        q.moveUpcoming(from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(order(q), "bcfde")
        q.moveUpcoming(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(order(q), "bcdef")
        q.clearHistory()
        XCTAssertEqual(order(q), "cdef")
        q.remove(id: q.items[0].id)
        XCTAssertEqual(q.current?.track.id, "c", "the song playing can't be removed")
    }
}
