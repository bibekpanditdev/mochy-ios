import SwiftUI
import XCTest
@testable import MochyIOS

@MainActor
final class SoundAndSettingsTests: XCTestCase {
    func testMovesEaseInAndOutWithoutBounce() {
        for group in MotionGroup.allCases {
            XCTAssertLessThan(group.normal.value(0.1), 0.1, "\(group.rawValue) eases in")
            XCTAssertGreaterThan(group.normal.value(0.9), 0.9, "\(group.rawValue) eases out")
            XCTAssertLessThanOrEqual(stride(from: 0, through: 1, by: 0.05).map(group.normal.value).max()!, 1.0001, "\(group.rawValue) doesn't overshoot")
        }
    }

    private func song(_ title: String, _ artist: String = "Ada", id: String? = nil, source: SourceKind = .audius) -> Track {
        Track(id: id ?? title, title: title, artist: artist, duration: 200, source: source)
    }

    // MARK: Sound

    func testABandChangesOnlyItsOwnPitch() {
        let filter = Biquad(Band(frequency: 1000, gain: 6), rate: 44100)
        XCTAssertEqual(filter.gain(at: 1000, rate: 44100), 6, accuracy: 0.01)
        XCTAssertEqual(filter.gain(at: 60, rate: 44100), 0, accuracy: 0.2)
        XCTAssertEqual(Biquad(Band(kind: .low, frequency: 200, gain: -8), rate: 48000).gain(at: 20, rate: 48000), -8, accuracy: 0.2)
        XCTAssertEqual(Biquad(Band(kind: .high, frequency: 4000, gain: 5), rate: 48000).gain(at: 18000, rate: 48000), 5, accuracy: 0.3)
    }

    /// Runs one second of a quiet tone through the Audio Lab and compares its loudness.
    private func louder(_ sound: Sound, tone: Double) -> Double {
        let rate = 44100.0, count = Int(rate)
        let input = (0..<count).map { Float(0.1 * sin(2 * .pi * tone * Double($0) / rate)) }
        var left = input, right = input
        let shaper = SoundShaper(rate: Float(rate))
        shaper.set(sound)
        left.withUnsafeMutableBufferPointer { l in right.withUnsafeMutableBufferPointer { r in shaper.run(l.baseAddress!, r.baseAddress!, count: count, step: 1) } }
        func power(_ samples: [Float]) -> Double { samples[(count / 2)...].reduce(0) { $0 + Double($1 * $1) }.squareRoot() }
        return power(left) / power(input)
    }

    func testTheEqualizerReallyChangesTheSound() {
        XCTAssertEqual(louder(Sound(), tone: 1000), 1, accuracy: 0.0001)
        XCTAssertEqual(louder(Sound(bands: [Band(frequency: 1000, gain: 6)]), tone: 1000), 1.995, accuracy: 0.05)
        XCTAssertEqual(louder(Sound(bands: [Band(frequency: 1000, gain: 6)]), tone: 60), 1, accuracy: 0.05)
    }

    func testNothingInTheLabIsEverTooLoud() {
        var sound = Sound(bands: Band.standard.map { Band(frequency: $0.frequency, gain: 12) })
        sound.room = Sound.rooms.last
        sound.press = Sound.Press(boost: 12, squash: 1)
        sound.turn = 0.5; sound.depth = 1; sound.cross = 0.7; sound.semitones = 5
        let count = 44100
        var left = (0..<count).map { Float(sin(Double($0) * 0.06)) }, right = left
        let shaper = SoundShaper(rate: 44100)
        shaper.set(sound)
        left.withUnsafeMutableBufferPointer { l in right.withUnsafeMutableBufferPointer { r in shaper.run(l.baseAddress!, r.baseAddress!, count: count, step: 1) } }
        XCTAssertTrue((left + right).allSatisfy { $0.isFinite && abs($0) <= 1.0001 })
    }

    func testThePreampMakesRoomForLoudBands() {
        XCTAssertEqual(Band.headroom([]), 0)
        XCTAssertEqual(Band.headroom([Band(frequency: 200, gain: -6)]), 0, "Quieter bands need no room")
        XCTAssertGreaterThan(Band.headroom([Band(frequency: 200, gain: 12)]), 6)
    }

    func testEveryLayeredEffectEndsInSilence() {
        for effect in FadeEffect.allCases {
            let rate: Float = 44100, run = FadeRun(effect, seconds: 1, rate: rate, leaving: true)
            var first: Float = 0, last: Float = 0
            for i in 0..<Int(rate * 4) {
                var l = 0.5 * sin(Float(i) * 0.05), r = l
                run.run(&l, &r)
                XCTAssertTrue(l.isFinite && abs(l) <= 1.5, "\(effect) at \(i)")
                if i < 2000 { first = max(first, abs(l)) }
                if i > Int(rate * 3.9) { last = max(last, abs(l), abs(r)) }
            }
            XCTAssertGreaterThan(first, 0.2, "\(effect) starts with the song")
            XCTAssertLessThan(last, 0.02, "\(effect) is still heard")
        }
    }

    func testReadsHeadphoneCorrections() throws {
        let models = AutoEq.parse(index: "# Index\n- [Zed One](./a/in-ear/Zed%20One) by a on B&K\n- [Senn HD 600](./oratory1990/over-ear/Senn%20HD%20600) by oratory1990 on GRAS\n- [Senn HD 600](./crin/over-ear/Senn%20HD%20600) by crin\nnonsense")
        XCTAssertEqual(models.map(\.name), ["Senn HD 600", "Zed One"])
        XCTAssertEqual(models[0].entries.count, 2)
        XCTAssertEqual(models[0].entries[0].path, "oratory1990/over-ear/Senn%20HD%20600")
        XCTAssertEqual(AutoEq.search(models, "hd600").map(\.name), ["Senn HD 600"])
        XCTAssertEqual(AutoEq.search(models, "600 senn").count, 1)
        let bands = AutoEq.parse(filters: "Preamp: -6.2 dB\nFilter 1: ON LSC Fc 105 Hz Gain 6.5 dB Q 0.70\nFilter 2: ON PK Fc 2000 Hz Gain -2.7 dB Q 1.55\nFilter 3: OFF PK Fc 9 Hz")
        XCTAssertEqual(bands.map(\.kind), [.low, .peak])
        XCTAssertEqual(bands[1].gain, -2.7)
    }

    func testFiltersBringAHeadphoneCloserToItsTarget() {
        // A headphone with too much at 200 Hz and too little at 3 kHz.
        let bump = Biquad(Band(frequency: 200, gain: 7, q: 1), rate: 48000), dip = Biquad(Band(frequency: 3000, gain: -6, q: 2), rate: 48000)
        let curve = (0..<110).map { i -> [Double] in
            let f = 20 * pow(1000, Double(i) / 109)
            return [f, bump.gain(at: f, rate: 48000) + dip.gain(at: f, rate: 48000), 0]
        }
        let bands = AutoEq.Fit(model: "x", source: "x", path: "x", published: [], curve: curve, filters: []).fitted()
        XCTAssertLessThanOrEqual(bands.count, 10)
        let filters = bands.map { Biquad($0, rate: 48000) }
        let left = curve.filter { $0[0] < 12000 }.map { point in abs(point[1] + filters.reduce(0) { $0 + $1.gain(at: point[0], rate: 48000) }) }
        XCTAssertLessThan(left.max() ?? 99, 1.5)
    }

    func testAnEffectsPresetKeepsItsChanges() {
        let prefs = Prefs.shared
        defer { prefs.reset(.fxPresets, .fxPreset, .reverb, .speed, .loudBoost) }
        prefs.reset(.fxPresets, .fxPreset, .speed, .loudBoost)
        prefs.set(.reverb, true)
        FXPresets.save("Late")
        prefs.set(.loudBoost, 9.0)
        FXPresets.save("Loud")
        prefs.set(.reverb, false)
        FXPresets.pick("Late")
        XCTAssertTrue(prefs.on(.reverb)); XCTAssertEqual(prefs.number(.loudBoost), 9, "What was changed while it was picked")
        FXPresets.pick("Loud")
        XCTAssertFalse(prefs.on(.reverb))
        FXPresets.rename("Loud", to: "Louder")
        XCTAssertEqual(FXPresets.names, ["Late", "Louder"]); XCTAssertEqual(FXPresets.picked, "Louder")
        FXPresets.pick("Louder")
        XCTAssertEqual(FXPresets.picked, "", "A second touch lets go"); XCTAssertFalse(prefs.on(.reverb), "and the sound stays")
        FXPresets.delete("Late")
        XCTAssertEqual(FXPresets.names, ["Louder"])
    }

    func testAFadeKeepsItsLoudness() {
        XCTAssertEqual(StreamSource.level(0), 0, accuracy: 0.0001)
        XCTAssertEqual(StreamSource.level(1), 1, accuracy: 0.0001)
        for t in stride(from: Float(0), through: 1, by: 0.1) { XCTAssertEqual(pow(StreamSource.level(t), 2) + pow(StreamSource.level(1 - t), 2), 1, accuracy: 0.001) }
    }

    // MARK: Settings

    func testEverySettingCanBeFound() {
        XCTAssertEqual(SettingsIndex.search("crossfade zebra").count, 0)
        XCTAssertEqual(SettingsIndex.search("low shelf").first?.place, .equalizer)
        XCTAssertTrue(SettingsIndex.search("data saver").contains { $0.place == .appBehaviour })
        for place in Place.allCases { XCTAssertFalse(SettingsIndex.search(place.title).isEmpty, "\(place.title) can't be found") }
    }

    // MARK: Bringing music over

    func testReadsPlaylistFiles() throws {
        let text = "\u{FEFF}Track Name,Artist Name(s),Playlist Name\r\n\"Hello, Goodbye\",\"Ada;Bo\",Mix\r\n\"Say \"\"Yes\"\"\",Cy,\r\n,Nobody,Mix\r\n"
        let wanted = try XCTUnwrap(SongList.read(text, name: "file"))
        XCTAssertEqual(wanted, [.init(title: "Hello, Goodbye", artist: "Ada;Bo", list: "Mix"), .init(title: "Say \"Yes\"", artist: "Cy", list: "file")])
        XCTAssertNil(SongList.read("a,b\n1,2", name: "x"), "no column with titles")
    }

    func testMatchesOnlyTheRightSong() {
        let want = SongList.Wanted(title: "Café Nights (Remastered 2011)", artist: "Ada & Bo", list: "")
        XCTAssertEqual(SongList.match(want, in: [song("Cafe Days"), song("Cafe Nights", "Zed"), song("CAFE NIGHTS", "ada")])?.artist, "ada")
        XCTAssertNil(SongList.match(want, in: [song("Night Cafe")]))
    }

    func testABackupBringsEverythingBack() throws {
        let old = Library(inMemory: true)
        old.toggleLike(song("a"))
        let list = old.createPlaylist("Mix", tracks: [song("a"), song("b")], pinned: true)
        old.add(listens: [Listen(track: "a", date: Date(timeIntervalSince1970: 1_000_000), seconds: 90)])
        let data = try Backup(old).data()

        let new = Library(inMemory: true)
        let own = new.createPlaylist("Mine", tracks: [song("z")])
        let backup = try Backup(data: data)
        XCTAssertEqual(backup.restore(into: new), 0)
        XCTAssertEqual(backup.restore(into: new), 0, "twice adds nothing twice")
        XCTAssertEqual(new.liked.map(\.id), ["a"])
        XCTAssertEqual(new.playlist(list.id)?.trackIDs, ["a", "b"])
        XCTAssertEqual(new.playlists.count, 2)
        XCTAssertNotNil(new.playlist(own.id), "a backup never deletes")
        XCTAssertEqual(new.listens.count, 1)
        XCTAssertThrowsError(try Backup(data: Data("{}".utf8)))
    }

    func testFindsSongsInAFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "Deep"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["one.mp3", "Deep/two.flac", "cover.jpg"] { try Data([1]).write(to: folder.appending(path: name)) }
        XCTAssertEqual(Set(ImportedMusic.songs(at: folder).map(\.lastPathComponent)), ["one.mp3", "two.flac"])
        XCTAssertEqual(ImportedMusic.songs(at: folder.appending(path: "one.mp3")).count, 1)
    }

    // MARK: Listening

    func testCountsWhatWasHeard() throws {
        let days = Calendar.current, start = try XCTUnwrap(days.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 9)))
        let listens = (0..<4).map { Listen(track: "a", date: start.addingTimeInterval(Double($0) * 200), seconds: 190) }
            + [Listen(track: "b", date: start.addingTimeInterval(86400), seconds: 60), Listen(track: "gone", date: start, seconds: 500)]
        let stats = ListeningStats(listens, tracks: [song("a"), song("b", "Bo")], range: StatsRange(year: 2026, month: 3), now: start.addingTimeInterval(90 * 86400))
        XCTAssertEqual(stats.total, 820)
        XCTAssertEqual(stats.plays, 5)
        XCTAssertEqual(stats.songs.first?.track.id, "a")
        XCTAssertEqual(stats.onRepeat?.plays, 4)
        XCTAssertEqual(stats.streak, 2)
        XCTAssertEqual(stats.weekdays[0], 760, "2 March 2026 is a Monday")
        XCTAssertEqual(stats.longestSitting?.seconds, 760)
        XCTAssertEqual(StatsRange(year: 2026, month: 1).previous, StatsRange(year: 2025, month: 12))
    }

    func testListenBrainzGetsOnlyRealListens() throws {
        XCTAssertTrue(ListenBrainz.counts(100, of: 200))
        XCTAssertFalse(ListenBrainz.counts(99, of: 200))
        XCTAssertTrue(ListenBrainz.counts(240, of: 3600))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: ListenBrainz.body(song("One"), at: Date(timeIntervalSince1970: 5))) as? [String: Any])
        let sent = try XCTUnwrap((body["payload"] as? [[String: Any]])?.first)
        XCTAssertEqual(sent["listened_at"] as? Int, 5)
        XCTAssertEqual((sent["track_metadata"] as? [String: Any])?["track_name"] as? String, "One")
    }

    // MARK: Things to touch

    func testTheWheelKnowsItsKeys() {
        let at = { (x: CGFloat, y: CGFloat) in ClickWheel.key(at: CGPoint(x: x, y: y), size: 200) }
        XCTAssertEqual(at(100, 100), .middle)
        XCTAssertEqual(at(100, 15), .menu)
        XCTAssertEqual(at(185, 100), .next)
        XCTAssertEqual(at(15, 100), .previous)
        XCTAssertEqual(at(100, 185), .play)
    }

    func testTheNeedleFollowsTheSong() {
        XCTAssertNotEqual(Turntable.start, Turntable.end)
        for part in [0, 0.25, 0.9, 1] { XCTAssertEqual(Turntable.part(at: Turntable.degrees(at: part)), part, accuracy: 1e-9) }
        XCTAssertEqual(Turntable.part(at: Turntable.start - (Turntable.end - Turntable.start)), 0, "off the record is the start")
    }

    func testScratchingClearsTheField() {
        var scratches = Scratches()
        XCTAssertEqual(scratches.share, 0)
        for y in stride(from: CGFloat(0), through: 80, by: 8) { for x in stride(from: CGFloat(0), through: 280, by: 10) { scratches.rub(CGPoint(x: x, y: y), in: CGSize(width: 280, height: 80), brush: 30) } }
        XCTAssertGreaterThan(scratches.share, 0.95)
        XCTAssertGreaterThan(IdCardBack.code("12345678901").count, 50)
    }

    func testAnOffsetStaysWithItsSong() {
        let library = Library(inMemory: true)
        library.add([song("a"), song("b")])
        library.setLyricsOffset(1.5, for: "a")
        XCTAssertEqual(library.lyricsOffset(for: "a"), 1.5)
        XCTAssertEqual(library.lyricsOffset(for: "b"), 0)
    }

    func testRadioKeepsTheSongThatPlays() {
        var queue = PlayQueue()
        queue.start([song("a"), song("b"), song("c")], at: 1, title: "Test")
        queue.follow(with: [song("x"), song("y")], title: "Radio")
        XCTAssertEqual(queue.items.map(\.track.id), ["a", "b", "x", "y"])
        XCTAssertEqual(queue.current?.track.id, "b")
        XCTAssertEqual(queue.title, "Radio")
    }

    // MARK: Lyrics

    func testLinesFollowOneAfterAnother() throws {
        for time in stride(from: 0.1, to: 0.9, by: 0.1) {
            let page = Trailing.curve.value(at: time / Trailing.seconds), near = try XCTUnwrap(Trailing(row: 1).share(at: time)), far = try XCTUnwrap(Trailing(row: 5).share(at: time))
            XCTAssertGreaterThan(page, near); XCTAssertGreaterThan(near, far)
        }
        XCTAssertEqual(try XCTUnwrap(Trailing(row: 40).share(at: 0)), 0)
        XCTAssertNil(Trailing(row: 9).share(at: 9), "It comes to rest")
    }

    /// The lines only stay together if the list scrolls along the curve it is given.
    func testTheListScrollsAlongItsCurve() async throws {
        let go = Go(), scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Lines(go: go).ignoresSafeArea())
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        func find(_ view: UIView) -> UIScrollView? { view as? UIScrollView ?? view.subviews.lazy.compactMap(find).first }
        let list = try XCTUnwrap(find(window)), start = CACurrentMediaTime()
        go.now = true
        var worst = 0.0, seen: [String] = []
        while CACurrentMediaTime() - start < 1.3 {
            try await Task.sleep(for: .milliseconds(30))
            let time = CACurrentMediaTime() - start
            let at = Double(list.layer.presentation()?.bounds.minY ?? list.contentOffset.y) / 1000
            func wanted(_ time: Double) -> Double { time < Trailing.seconds ? Trailing.curve.value(at: max(time, 0) / Trailing.seconds) : 1 }
            // A busy test machine draws late, so the place it should have had a moment ago is right too.
            let early = wanted(time - 0.05), late = wanted(time)
            worst = max(worst, early - at, at - late)
            seen.append(String(format: "%.2f: %.2f, wanted %.2f", time, at, late))
        }
        XCTAssertLessThan(worst, 0.12, seen.joined(separator: "; "))
    }

    func testRomanisedLines() {
        XCTAssertEqual(Romanised.line("привет", japanese: false), "privet")
        XCTAssertEqual(Romanised.line("नमस्ते", japanese: false), "namaste")
        XCTAssertNil(Romanised.line("Café, naïve, Việt Nam", japanese: false), "Already in Latin letters")
        XCTAssertNil(Romanised.line("12:30 …", japanese: false))
        XCTAssertTrue(Romanised.isJapanese("夜に駆ける")); XCTAssertFalse(Romanised.isJapanese("月亮代表我的心"))
        // 今日 is "kyou" in Japanese and "jin ri" in Chinese.
        XCTAssertEqual(Romanised.line("今日", japanese: true)?.hasPrefix("ky"), true)
    }

    func testStorageSizes() {
        XCTAssertEqual([0, 717_000, 1_300_000, 55_900_000_000].map { Int64($0).storageSize }, ["0 B", "717 KB", "1.3 MB", "56 GB"])
    }

    func testNamesFromFiles() {
        XCTAssertEqual(ImportedMusic.named("Mira Sol - Paper Lanterns")?.artist, "Mira Sol")
        XCTAssertEqual(ImportedMusic.named("Mira Sol - Paper Lanterns - Live")?.title, "Paper Lanterns - Live")
        XCTAssertNil(ImportedMusic.named("01 - Intro")); XCTAssertNil(ImportedMusic.named("Intro")); XCTAssertNil(ImportedMusic.named(" - Intro"))
    }
}

@MainActor @Observable private final class Go { var now = false }

private struct Lines: View {
    let go: Go
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { VStack(spacing: 0) { ForEach(0..<60, id: \.self) { Text("\($0)").frame(height: 50).id($0) } } }
                .onChange(of: go.now) { withAnimation(Trailing.scroll) { proxy.scrollTo(20, anchor: .top) } }
        }
    }
}
