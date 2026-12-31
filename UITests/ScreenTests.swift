import UIKit
import XCTest

/// Opens the app with demo songs and saves pictures of its screens.
/// The workflow passes the folder as TEST_RUNNER_SHOTS; without it the pictures only go into the test report.
class ScreenCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    func launch(_ argument: String, style: String = "Poster", more: [String] = []) {
        app.launchArguments = [argument, "-profileName", "Mochy fan", "-playerStyle", style, "-stillHome", "YES"] + more
        app.launch()
    }

    /// Plays the demo album and opens the player.
    func openPlayer(_ style: String) {
        launch("-demo", style: style)
        tap("tab-Library"); reveal("category-Albums")
        reveal("row-Paper Lanterns")
        tap("play-all"); tap("mini-player")
    }

    func shot(_ name: String, after seconds: TimeInterval = 1.2) {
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

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The middle of the element with this name, if that is on the screen.
    func place(of id: String) -> CGPoint? {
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
    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        guard element(id).waitForExistence(timeout: 8) else { return XCTFail("No \(id) on screen", file: file, line: line) }
        // Off the screen: let XCUITest scroll to it.
        guard let place = place(of: id) else { return element(id).tap() }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.x, dy: place.y)).tap()
    }

    /// Opens the player's menu. Its rows fly in, so a touch before they stand still lands beside them.
    func openMenu() {
        tap("player-menu")
        var last: CGPoint?
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            let now = place(of: "menu-Lyrics")
            if now != nil, now == last { break }
            last = now
        }
    }

    /// Seconds into the song, from the seek bar's "1:23 of 3:45".
    var position: Int {
        let clock = (element("seek-bar").value as? String ?? "").prefix { $0 != " " }
        return clock.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    func drag(_ from: CGVector, _ to: CGVector) {
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to))
    }

    /// Scrolls until the mini player and the tab bar no longer cover the element, then touches it.
    func reveal(_ id: String) {
        for _ in 0..<5 {
            if let place = place(of: id), place.y < app.frame.height - 200 { break }
            drag(CGVector(dx: 0.5, dy: 0.7), CGVector(dx: 0.5, dy: 0.4))
            Thread.sleep(forTimeInterval: 1)
        }
        tap(id)
    }

    /// Swipes Home's cards until this one is in front.
    func swipeCards(to id: String) {
        for _ in 0..<12 where place(of: id) == nil {
            drag(CGVector(dx: 0.85, dy: 0.3), CGVector(dx: 0.1, dy: 0.3))
            Thread.sleep(forTimeInterval: 1)
        }
    }
}

/// The welcome pages and the four tabs.
final class ScreenTests: ScreenCase {
    /// The very first start, tapped through like a new user would.
    func testWelcome() {
        app.launchArguments = ["-welcome", "-stillHome", "YES", "-slowPhone"]
        app.launch()
        shot("welcome", after: 4)
        tap("welcome-hello"); shot("welcome-terms", after: 2)
        for _ in 0..<12 where !element("terms-agree").exists { drag(CGVector(dx: 0.5, dy: 0.8), CGVector(dx: 0.5, dy: 0.45)) }
        Thread.sleep(forTimeInterval: 1)
        tap("terms-agree"); shot("welcome-terms-read"); tap("welcome-Continue")
        shot("welcome-before", after: 2); tap("welcome-I'm new to Mochy")
        shot("welcome-importing", after: 2); tap("welcome-Yes!")
        shot("welcome-platforms", after: 2); tap("welcome-Spotify"); shot("welcome-spotify", after: 2)
        if app.buttons["Cancel"].firstMatch.exists { app.buttons["Cancel"].firstMatch.tap() } else { drag(CGVector(dx: 0.5, dy: 0.12), CGVector(dx: 0.5, dy: 0.13)) }
        Thread.sleep(forTimeInterval: 1)
        tap("welcome-hell nah, go back"); Thread.sleep(forTimeInterval: 1); tap("welcome-Skip")
        shot("welcome-profile", after: 2)
        XCTAssertFalse(element("welcome-Next").isEnabled, "A name comes first")
        tap("profile-name"); element("profile-name").typeText("Mochy fan\n")
        shot("welcome-profile-named"); tap("welcome-Next")
        shot("welcome-card", after: 1.6)
        XCTAssertTrue(element("welcome-no, continue").waitForExistence(timeout: 10)); shot("welcome-warning"); tap("welcome-no, continue")
        shot("welcome-pack", after: 2); tap("welcome-Continue")
        shot("welcome-essentials", after: 2); tap("welcome-Continue")
        XCTAssertTrue(element("tutorial-note").waitForExistence(timeout: 5)); shot("tutorial-note")
        XCTAssertFalse(element("tutorial-next").isEnabled, "The task comes first")
        ready("tutorial-cover"); shot("tutorial-editor")
        spot("tutorial-cover")?.press(forDuration: 1); shot("tutorial-editor-done", after: 5); tap("tutorial-next")
        ready("tutorial-cover"); pull("tutorial-cover", CGVector(dx: -160, dy: 0))
        ready("tutorial-card"); shot("tutorial-card"); pull("tutorial-card", CGVector(dx: 0, dy: 50))
        ready("tutorial-lyrics"); shot("tutorial-gestures"); pull("tutorial-lyrics", CGVector(dx: 0, dy: -170))
        ready("tutorial-close"); shot("tutorial-lyrics"); tap("tutorial-close")
        shot("tutorial-gestures-done", after: 5); tap("tutorial-next")
        ready("tutorial-menu"); shot("tutorial-arrow"); tap("tutorial-menu")
        ready("tutorial-other"); shot("tutorial-menu"); tap("tutorial-other")
        shot("tutorial-menu-done", after: 5); tap("tutorial-next")
        shot("welcome-done", after: 1.5)
        XCTAssertTrue(element("tab-Home").waitForExistence(timeout: 12))
        XCTAssertTrue(element("nothing-yet").waitForExistence(timeout: 5)); shot("home-new-user", after: 8)
    }

    /// Waits until the tutorial has said what to do and the phone has slid to the right place.
    private func ready(_ id: String) {
        XCTAssertTrue(element(id).waitForExistence(timeout: 12), "No \(id)")
        Thread.sleep(forTimeInterval: 1.2)
    }

    private func pull(_ id: String, _ way: CGVector) {
        guard let from = spot(id) else { return }
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(way))
    }

    /// A place on the screen, because XCUITest's own press gives up on the tutorial's light spot, which never rests.
    private func spot(_ id: String) -> XCUICoordinate? {
        // A picture of the whole tree can fail while something moves, then the elements are asked one by one.
        let frames = place(of: id) == nil ? app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex.map(\.frame) : []
        guard let place = place(of: id) ?? frames.map({ CGPoint(x: $0.midX, y: $0.midY) }).first(where: app.frame.contains) else {
            var problem = "none"
            do { _ = try app.snapshot() } catch { problem = "\(error)" }
            XCTFail("No \(id) on screen. Found at \(frames), snapshot problem: \(problem)")
            return nil
        }
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.x, dy: place.y))
    }

    func testEmptyApp() {
        launch("-empty")
        shot("home-empty", after: 3)
        tap("tab-Search"); shot("search-empty")
        tap("tab-Library"); shot("library-empty")
        for part in ["Local", "Offline", "History", "Genres", "Imported"] { tap("part-" + part); shot("library-empty-" + part.lowercased()) }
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
        element("search-field").typeText("\n"); shot("search-submitted", after: 2)

        tap("tab-Library"); shot("library")
        app.swipeUp(); shot("library-scrolled"); app.swipeDown()
        for part in ["Local", "Offline", "History", "Genres", "Imported"] { tap("part-" + part); shot("library-" + part.lowercased()) }
        tap("part-All")
        reveal("category-Songs"); shot("songs"); tap("back")
        reveal("category-Albums"); shot("albums")
        reveal("row-Paper Lanterns"); shot("album", after: 2)
        tap("Playlist options"); shot("list-menu", after: 2); app.swipeDown(velocity: .fast); Thread.sleep(forTimeInterval: 1)
        app.swipeUp(); shot("album-scrolled")
        tap("back"); tap("back")
        reveal("category-Artists")
        shot("artists")
        reveal("row-Mira Sol"); shot("artist", after: 2)
        app.swipeUp(); shot("artist-scrolled")
        tap("back"); tap("back")
        reveal("category-Playlists")
        shot("playlists")
        reveal("row-Late drive"); shot("playlist", after: 2)
        tap("back"); tap("back")
        reveal("category-Liked"); shot("liked", after: 2); app.swipeUp(); shot("liked-end"); tap("back")
    }

    /// Mochy's other home and playlist layouts.
    func testOtherLayouts() {
        for (home, list) in [("Listen now", "Classic"), ("Hop in", "Minimal")] {
            launch("-demo", more: ["-homeStyle", home, "-playlistStyle", list])
            shot("home-" + home.lowercased(), after: 3)
            tap("tab-Library"); reveal("category-Albums"); reveal("row-Paper Lanterns"); shot("album-" + list.lowercased(), after: 2)
        }
    }

    /// A new user's first start, with music from the online catalogue. Needs the network.
    func testOnlineMusic() {
        // YouTube turns GitHub's computers away at times, so this one stays with Audius.
        launch("-fresh", more: ["-innerTube", "NO"])
        XCTAssertTrue(app.staticTexts["Indie & alternative"].firstMatch.waitForExistence(timeout: 30))
        shot("online-home", after: 8)
        app.swipeUp(); shot("online-home-scrolled", after: 3)
        reveal("online-list"); shot("online-playlist", after: 5); tap("back")
        tap("tab-Search"); shot("online-search")
        tap("genre-Chill"); shot("online-mood", after: 5)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'track-au-'")).firstMatch.exists, "No songs for this mood")
        tap("back")
        reveal("genre-Lo-Fi"); shot("online-genre", after: 5); tap("back")
        app.swipeDown(velocity: .fast)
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

        tap("player-artist"); shot("online-artist", after: 5)
        tap("tab-Home"); shot("home-continue", after: 2)
    }

    /// The line being sung on the island, open and closed, and on the lock screen. The lines have to go on behind other apps.
    func testIsland() {
        launch("-demo", more: ["-islandLyrics", "YES", "-demoSound", "YES"])
        tap("tab-Library"); reveal("category-Albums"); reveal("row-Paper Lanterns"); tap("play-all")
        shot("island-app", after: 6)
        XCUIDevice.shared.press(.home)
        // The app sends nothing from here on, as on a real iPhone, so the lines have to change by themselves.
        func top() -> Data? {
            let screen = XCUIScreen.main.screenshot().image
            return screen.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: screen.size.width * screen.scale, height: 60 * screen.scale)).flatMap { UIImage(cgImage: $0).pngData() }
        }
        shot("island", after: 3)
        let before = top()
        shot("island-later", after: 7)
        XCTAssertNotEqual(top(), before, "The line on the island stands still, or the island is empty")
        shot("island-last", after: 7)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
        shot("island-open", after: 1)
        XCUIDevice.shared.press(.home)
        let lock = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: lock) else { return }
        XCUIDevice.shared.perform(lock); Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        shot("island-lock", after: 2); shot("island-lock-later", after: 6)
    }
}

/// Settings, page by page, and every look of the player.
final class SettingsTests: ScreenCase {
    func testMochyTab() {
        launch("-demo")
        tap("tab-Settings"); shot("mochy")
        app.swipeUp(); shot("mochy-scrolled"); app.swipeUp(); shot("mochy-end")
        tap("tab-Settings"); Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element("scratch-field").exists, "The card opened without a pull")
        reveal("tile-Open settings"); shot("settings")
        app.swipeUp(); shot("settings-scrolled"); app.swipeUp(); shot("settings-end")
        tap("List view"); app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); shot("settings-list")
        tap("search-field"); element("search-field").typeText("blur"); shot("settings-search")
        tap("found-Blur strength"); shot("settings-found", after: 2)
    }

    func testASwitchKeepsItsState() {
        launch("-demo", more: ["-place", "playback"])
        let id = "switch-pauseWhenMuted"
        XCTAssertTrue(element(id).waitForExistence(timeout: 8))
        let before = element(id).value as? String
        reveal(id); Thread.sleep(forTimeInterval: 0.5)
        let after = element(id).value as? String
        XCTAssertNotEqual(before, after)
        tap("back"); Thread.sleep(forTimeInterval: 1)
        reveal("tile-playback")
        XCTAssertTrue(element(id).waitForExistence(timeout: 5))
        XCTAssertEqual(element(id).value as? String, after, "The switch forgot what it was set to")
    }
}

final class SettingsPageTests: ScreenCase {
    /// A slider follows a finger that goes sideways. One that goes up scrolls the page.
    func testASliderLetsThePageScroll() {
        launch("-demo", more: ["-place", "audioFX", "-reverb", "YES"])
        let mix = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Mix' AND value CONTAINS '%'")).firstMatch
        XCTAssertTrue(mix.waitForExistence(timeout: 8))
        for _ in 0..<5 where mix.frame.midY > app.frame.height * 0.7 {
            drag(CGVector(dx: 0.03, dy: 0.7), CGVector(dx: 0.03, dy: 0.4)); Thread.sleep(forTimeInterval: 1)
        }
        func pull(_ way: CGVector) {
            let middle = mix.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(way)); Thread.sleep(forTimeInterval: 1)
        }
        let before = mix.value as? String, height = mix.frame.midY
        pull(CGVector(dx: 0, dy: -180))
        XCTAssertEqual(mix.value as? String, before, "The swipe moved the slider")
        XCTAssertLessThan(mix.frame.midY, height - 60, "The page didn't scroll")
        pull(CGVector(dx: 90, dy: 0))
        XCTAssertNotEqual(mix.value as? String, before, "The slider didn't move")
    }

    /// Each page as it opens and one screen further down.
    func testEverySettingsPage() {
        for place in ["audioLab", "equalizer", "audioFX", "transition", "audioPass", "audioQuality", "playback", "customise", "nowPlaying", "appManager", "appBehaviour", "security", "integrations",
                      "modules", "sources", "storage", "stats", "socials", "logs", "playground", "imports", "devices", "store", "contributors", "support"] {
            launch("-demo", more: ["-place", place])
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            shot("set-" + place, after: 2.5)
            app.swipeUp(); shot("set-" + place + "-2")
            if ["customise", "appBehaviour", "playback", "contributors", "stats"].contains(place) { app.swipeUp(); shot("set-" + place + "-3"); app.swipeUp(); shot("set-" + place + "-4") }
        }
    }

    /// The parts of the Audio Lab that only show once something is picked.
    func testTheAudioLab() {
        launch("-demo", more: ["-place", "equalizer", "-equalizer", "YES"])
        tap("Bands"); shot("lab-bands", after: 2)
        tap("AutoEQ"); shot("lab-autoeq", after: 6)
        app.terminate()

        launch("-demo", more: ["-place", "audioFX", "-reverb", "YES", "-eightD", "YES", "-loudness", "YES", "-spatial", "YES", "-volumeCurve", "YES"])
        for i in 1...6 { shot("lab-fx-\(i)", after: 1.5); app.swipeUp() }
        app.terminate()

        launch("-demo", more: ["-place", "transition", "-fadeEffect", "Echo", "-fadeSkips", "YES"])
        tap("mode-Manual Crossfade"); shot("lab-manual", after: 2)
        XCTAssertTrue(element("mode-Manual Crossfade").isSelected)
        tap("mode-Auto Crossfade"); shot("lab-auto", after: 2)
        app.swipeUp(); shot("lab-fade", after: 1.5)
    }
}

final class PlayerTests: ScreenCase {
    func testPlayer() {
        launch("-demo")
        tap("tab-Library"); reveal("category-Albums")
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
        app.swipeUp(); shot("song-menu-2")
        app.swipeDown(velocity: .fast); Thread.sleep(forTimeInterval: 0.6); app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)

        openMenu(); tap("menu-Lyrics"); shot("lyrics", after: 2)
        shot("lyrics-controls-hidden", after: 5)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tap("card-deck"); shot("queue", after: 2)
        tap("player-handle"); shot("player-after-queue")

        // A swipe up brings the lyrics, the handle goes back.
        drag(CGVector(dx: 0.4, dy: 0.6), CGVector(dx: 0.4, dy: 0.3))
        XCTAssertTrue(app.buttons["Back to the player"].waitForExistence(timeout: 3)); tap("player-handle"); Thread.sleep(forTimeInterval: 1)

        // Swipe the cover for the next song, then pull the player down.
        drag(CGVector(dx: 0.8, dy: 0.3), CGVector(dx: 0.2, dy: 0.3)); shot("player-next-song", after: 2)
        drag(CGVector(dx: 0.5, dy: 0.3), CGVector(dx: 0.5, dy: 0.95))
        XCTAssertTrue(element("mini-player").waitForExistence(timeout: 5))
        shot("mini-player-next-song")
    }

    func testEveryPlayerStyle() {
        for style in ["Flagship", "Turntable", "Full video", "iPod", "Bedside", "Big clock", "Timeline", "Lyrics"] {
            openPlayer(style); shot("player-" + style.lowercased(), after: 8)
            app.terminate()
        }
    }

    func testLyricStyles() {
        for style in ["Style 2", "Boring", "Plain"] {
            launch("-demo", style: "Flagship", more: ["-lyricsStyle", style, "-softLight", "NO"])
            tap("tab-Library"); reveal("category-Albums"); reveal("row-Paper Lanterns"); tap("play-all"); tap("mini-player")
            tap("card-deck"); shot("lyrics-" + style.lowercased(), after: 8)
        }
    }

    /// The end of the lyrics says where they come from, and Switch asks every service for the song.
    func testLyricsProvider() {
        openPlayer("Flagship")
        tap("card-deck"); Thread.sleep(forTimeInterval: 2)
        for _ in 0..<12 where place(of: "lyrics-switch") == nil { app.swipeUp(velocity: .fast) }
        shot("lyrics-source", after: 0.5)
        tap("lyrics-switch"); shot("lyrics-provider", after: 6)
        XCTAssertTrue(element("provider-LRCLIB").exists)
    }

    func testStylesPicker() {
        openPlayer("Flagship")
        tap("card-deck"); shot("lyrics-flagship", after: 6); tap("player-handle"); Thread.sleep(forTimeInterval: 1)
        openMenu(); tap("menu-Edit player"); shot("styles", after: 2)
        for i in 2...5 { app.swipeLeft(); shot("styles-\(i)", after: 1.5) }
        tap("style-set")
        XCTAssertTrue(element("player-handle").waitForExistence(timeout: 5)); shot("player-from-picker", after: 2)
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
