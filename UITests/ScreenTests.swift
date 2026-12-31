import XCTest

/// Walks through the app with demo songs and saves a picture of every screen.
/// The workflow passes the folder as TEST_RUNNER_SHOTS; without it the pictures only go into the test report.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ argument: String, style: String = "Poster") {
        app.launchArguments = [argument, "-profileName", "Mochy fan", "-playerStyle", style, "-stillHome", "YES"]
        app.launch()
    }

    private func shot(_ name: String, after seconds: TimeInterval = 1.2) {
        Thread.sleep(forTimeInterval: seconds)
        let picture = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        do { try picture.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")) }
        catch { XCTFail("Could not save \(name): \(error)") }
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The middle of the element with this name, if that is on the screen.
    private func place(of id: String) -> CGPoint? {
        guard let root = try? app.snapshot() else { return nil }
        func find(_ node: XCUIElementSnapshot) -> CGPoint? {
            let middle = CGPoint(x: node.frame.midX, y: node.frame.midY)
            if node.identifier == id, root.frame.contains(middle) { return middle }
            for child in node.children { if let found = find(child) { return found } }
            return nil
        }
        return find(root)
    }

    /// Touches the screen where the element is. XCUITest's own tap gives up on views that never stop moving, like the player.
    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        guard element(id).waitForExistence(timeout: 8) else { return XCTFail("No \(id) on screen", file: file, line: line) }
        // Off the screen: let XCUITest scroll to it.
        guard let place = place(of: id) else { return element(id).tap() }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.x, dy: place.y)).tap()
    }

    /// Seconds into the song, from the seek bar's "1:23 of 3:45".
    private var position: Int {
        let clock = (element("seek-bar").value as? String ?? "").prefix { $0 != " " }
        return clock.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    private func drag(_ from: CGVector, _ to: CGVector) {
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to))
    }

    /// Scrolls until the mini player and the tab bar no longer cover the element, then touches it.
    private func reveal(_ id: String) {
        for _ in 0..<5 {
            if let place = place(of: id), place.y < app.frame.height - 200 { break }
            drag(CGVector(dx: 0.5, dy: 0.7), CGVector(dx: 0.5, dy: 0.4))
            Thread.sleep(forTimeInterval: 1)
        }
        tap(id)
    }

    /// Swipes Home's cards until this one is in front.
    private func swipeCards(to id: String) {
        for _ in 0..<12 where place(of: id) == nil {
            drag(CGVector(dx: 0.85, dy: 0.3), CGVector(dx: 0.1, dy: 0.3))
            Thread.sleep(forTimeInterval: 1)
        }
    }

    func testEmptyApp() {
        launch("-empty")
        shot("home-empty", after: 3)
        tap("tab-Search"); shot("search-empty")
        tap("tab-Library"); shot("library-empty")
    }

    func testBrowsing() {
        launch("-demo")
        shot("home", after: 3)
        // The second card is the speed dial, the third rolls for a random song.
        swipeCards(to: "summon"); shot("home-speed-dial")
        tap("summon"); shot("speed-dial", after: 2)
        app.swipeDown(velocity: .fast); Thread.sleep(forTimeInterval: 1)
        swipeCards(to: "roll"); shot("home-random-plays")
        tap("profile"); shot("account"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.7)).tap()
        tap("profile"); tap("account-Edit home"); shot("edit-home", after: 2)
        app.swipeDown(velocity: .fast); Thread.sleep(forTimeInterval: 1)
        app.swipeUp(); shot("home-scrolled")
        app.swipeUp(); shot("home-end")

        tap("tab-Search"); shot("search")
        tap("search-field"); shot("search-focused")
        element("search-field").typeText("light"); shot("search-results")
        element("search-field").typeText("\n"); shot("search-youtube-no-key", after: 2)

        tap("tab-Library"); shot("library")
        tap("part-History"); shot("library-history")
        tap("part-Genres"); shot("library-genres")
        tap("part-All")
        tap("category-Songs"); shot("songs"); tap("back")
        tap("category-Albums"); shot("albums")
        reveal("row-Paper Lanterns"); shot("album", after: 2)
        app.swipeUp(); shot("album-scrolled")
        tap("back"); tap("back")
        tap("category-Artists")
        shot("artists")
        reveal("row-Mira Sol"); shot("artist", after: 2)
        app.swipeUp(); shot("artist-scrolled")
        tap("back"); tap("back")
        tap("category-Playlists")
        shot("playlists")
        reveal("row-Late drive"); shot("playlist", after: 2)
        tap("back"); tap("back")
        reveal("category-Liked"); shot("liked", after: 2); tap("back")

        tap("tab-Settings"); shot("settings")
        tap("tile-Open settings"); shot("settings-preferences"); tap("back")
        tap("tile-About"); shot("about"); tap("back")
    }

    func testPlayer() {
        launch("-demo")
        tap("tab-Library"); tap("category-Albums")
        reveal("row-Paper Lanterns")
        tap("play-all"); shot("mini-player", after: 2)
        tap("mini-player"); shot("player", after: 2)

        tap("play-pause"); shot("player-paused")
        XCTAssertEqual(element("play-pause").label, "Play")
        tap("play-pause")
        tap("like")
        // The song starts with a six-second break, so wait for a few lines.
        shot("player-words", after: 6)
        tap("player-menu"); shot("player-menu")
        tap("menu-Other menu"); shot("song-menu", after: 2)
        app.swipeDown(velocity: .fast)

        tap("player-menu"); tap("menu-Lyrics"); shot("lyrics", after: 2)
        shot("lyrics-controls-hidden", after: 5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tap("card-deck"); shot("queue", after: 2)
        tap("player-handle"); shot("player-after-queue")

        // Swipe the cover for the next song, then pull the player down.
        drag(CGVector(dx: 0.8, dy: 0.3), CGVector(dx: 0.2, dy: 0.3)); shot("player-next-song", after: 2)
        drag(CGVector(dx: 0.5, dy: 0.3), CGVector(dx: 0.5, dy: 0.95))
        XCTAssertTrue(element("mini-player").waitForExistence(timeout: 5))
        shot("mini-player-next-song")
    }

    func testFlagshipPlayer() {
        launch("-demo", style: "Flagship")
        tap("tab-Library"); tap("category-Albums")
        reveal("row-Paper Lanterns")
        tap("play-all"); tap("mini-player"); shot("player-flagship", after: 2)
        tap("card-deck"); shot("lyrics-flagship", after: 6)
    }

    func testSplitPlayers() {
        for style in ["Timeline", "Lyrics"] {
            launch("-demo", style: style)
            tap("tab-Library"); tap("category-Albums")
            reveal("row-Paper Lanterns")
            tap("play-all"); tap("mini-player"); shot("player-\(style.lowercased())", after: 9)
            tap("player-menu"); tap("menu-Queue"); shot("queue-\(style.lowercased())", after: 2)
            app.terminate()
        }
    }

    /// A new user's first start, with music from the online catalogue. Needs the network.
    func testOnlineMusic() {
        launch("-fresh")
        XCTAssertTrue(app.staticTexts["Trending now"].firstMatch.waitForExistence(timeout: 30))
        shot("online-home", after: 5)
        app.swipeUp(); shot("online-home-scrolled", after: 3)
        reveal("online-list"); shot("online-playlist", after: 5); tap("back")
        tap("tab-Search"); shot("online-search")
        tap("genre-Lo-Fi"); shot("online-genre", after: 5); tap("back")
        tap("search-field"); element("search-field").typeText("lofi"); shot("online-results", after: 6)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'track-au-'")).firstMatch.tap()
        tap("mini-player"); shot("online-player", after: 6)
        XCTAssertEqual(element("play-pause").label, "Pause")

        // The song has to go on while the app is in the background.
        let before = position
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 20)
        app.activate()
        XCTAssertGreaterThan(position - before, 15, "The song stopped in the background")

        tap("player-menu"); tap("menu-Other menu")
        app.buttons["View artist"].firstMatch.tap(); shot("online-artist", after: 5)
    }

    /// Needs the network. What YouTube shows is not checked, only that the player is on screen with room around it.
    func testYouTubePlayer() {
        launch("-demo")
        tap("tab-Search"); tap("search-field")
        element("search-field").typeText("bunny")
        tap("track-yt-aqz-KE-bpKQ")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 15))
        shot("player-youtube", after: 10)
        let frame = app.webViews.firstMatch.frame
        XCTAssertGreaterThanOrEqual(frame.width, 200)
        XCTAssertGreaterThanOrEqual(frame.height, 200)
        if app.alerts.firstMatch.exists { app.alerts.buttons["OK"].tap() }
        tap("player-handle")
        XCTAssertTrue(element("mini-player").waitForExistence(timeout: 5))
    }
}
