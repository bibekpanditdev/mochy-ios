import Foundation
import XCTest
@testable import MochyIOS

@MainActor
final class NewFeaturesTests: XCTestCase {

    // MARK: 1. SimpMusic Lyrics

    func testSimpMusicParsesRichSyncFlexibleDurationAndStripsNoobCredit() throws {
        let json = Data("""
        {
          "type": "success",
          "data": [
            {
              "videoId": "abc123",
              "songTitle": "Night Drive",
              "artistName": "Ada",
              "durationSeconds": "203",
              "richSyncLyrics": "[00:01.00]<00:01.00>Hello <00:01.50>world\\n[00:05.00]Synced by Noob.exe",
              "syncedLyrics": "[00:01.00]Hello world",
              "contributor": "AdaFan"
            }
          ]
        }
        """.utf8)
        let parsed = try XCTUnwrap(LyricsSource.parseSimpMusic(json, duration: 202))
        XCTAssertEqual(parsed.videoId, "abc123")
        XCTAssertEqual(parsed.contributor, "AdaFan")
        XCTAssertFalse(parsed.text.contains("Noob.exe"))
        let lines = LRC.parse(parsed.text)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].words.map(\.text), ["Hello", "world"])
    }

    func testSimpMusicSearchMatchesBestDurationAndTitle() throws {
        let json = Data("""
        {
          "type": "success",
          "data": [
            {"videoId": "wrong1", "songTitle": "Other", "artistName": "Ada", "durationSeconds": 200},
            {"videoId": "right1", "songTitle": "Blinding Lights", "artistName": "The Weeknd", "durationSeconds": 200}
          ]
        }
        """.utf8)
        let track = Track(id: "t1", title: "Blinding Lights", artist: "The Weeknd", duration: 201, source: .audius)
        XCTAssertEqual(try LyricsSource.bestSimpSearch(json, for: track), "right1")
    }

    // MARK: 2. Monochrome FLAC & Conductor/Relay Parsing

    func testMonochromeParsesFlacStreamInfoHeader() {
        // Real 42-byte FLAC header (16-bit / 44.1 kHz stereo) from upstream MonochromeModuleTest.kt.
        let head = Data([
            0x66, 0x4C, 0x61, 0x43, 0x00, 0x00, 0x00, 0x22,
            0x10, 0x00, 0x10, 0x00, 0x00, 0x00, 0x0F, 0x00,
            0x3E, 0x30, 0x0A, 0xC4, 0x42, 0xF0, 0x00, 0x7A,
            0x12, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00,
        ])
        let info = Monochrome.flacInfo(head)
        XCTAssertEqual(info, Monochrome.FlacInfo(bitsPerSample: 16, sampleRate: 44_100))
        XCTAssertNil(Monochrome.flacInfo(Data("not flac".utf8)))
    }

    func testMonochromeParsesConductorAndRelayTracksAndLinkParts() {
        let conductor = Data("""
        {"tracks":[{"id":"9981","title":"Aurora","artist":"Mira","album":"North","duration":245,"cover":"https://img.example/1.jpg","lossless":true}]}
        """.utf8)
        let tracks = Monochrome.parseConductorTracks(conductor)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].id, "mc-9981")
        XCTAssertEqual(tracks[0].source, .monochrome)
        XCTAssertEqual(tracks[0].format, "FLAC")

        let parts = Monochrome.linkParts("https://music.example.org/api/v2/")
        XCTAssertEqual(parts?.base, "https://music.example.org/api/v2")
        XCTAssertEqual(parts?.origin, "https://music.example.org")
        XCTAssertNil(Monochrome.linkParts("ftp://bad.example"))
    }

    // MARK: 3. TIDAL Import JWT Parsing

    func testTidalJwtDecodesUserAndCountryClaims() {
        let header = Data("{\"alg\":\"HS256\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let payload = Data("{\"uid\":424242,\"cc\":\"US\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let decoded = TidalAccount.jwtUser("\(header).\(payload).sig")
        XCTAssertEqual(decoded?.userId, "424242")
        XCTAssertEqual(decoded?.country, "US")
        XCTAssertNil(TidalAccount.jwtUser("not.a.jwt"))
    }

    // MARK: 4. Discord RPC & Last.fm / Libre.fm Audioscrobbler

    func testAudioscrobblerSignatureAndLibreTokenMatchSpec() {
        // RFC 1321 MD5 test vector ("abc") + Last.fm signature sorting.
        XCTAssertEqual(AudioscrobblerClient.md5("abc"), "900150983cd24fb0d6963f7d28e17f72")
        let sig = AudioscrobblerClient.signature(["method": "track.love", "api_key": "k", "format": "json"], secret: "s")
        XCTAssertEqual(sig, AudioscrobblerClient.md5("api_keykmethodtrack.loves"))
        let expectedLibre = AudioscrobblerClient.md5("ada" + AudioscrobblerClient.md5("pass123"))
        XCTAssertEqual(AudioscrobblerClient.libreAuthToken(username: "Ada", password: "pass123"), expectedLibre)
    }

    func testDiscordPkceAndTemplateRendering() {
        // RFC 7636 Appendix B test vector for S256 PKCE code challenge.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(DiscordRPC.pkceChallenge(verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")

        let track = Track(id: "t1", title: "Echoes", artist: "Ada", album: "Sky", duration: 180, source: .monochrome, format: "FLAC")
        XCTAssertEqual(DiscordRPC.Activity.renderTemplate("{title} — {artist} ({format})", track: track), "Echoes — Ada (FLAC)")
        let act = DiscordRPC.Activity.build(track: track, isPlaying: true, position: 30, rate: 1, nowMs: 100_000)
        XCTAssertEqual(act.startMs, 70_000)
        XCTAssertEqual(act.endMs, 250_000)
        let jsonNoApp = act.toJSON(applicationID: "", largeAsset: nil)
        XCTAssertNil(jsonNoApp["application_id"])
        let jsonWithApp = act.toJSON(applicationID: "12345", largeAsset: nil)
        XCTAssertEqual(jsonWithApp["application_id"] as? String, "12345")
    }

    // MARK: 5. Moving Covers

    func testMovingCoversTokenExtractionAndTrustValidation() {
        let header = Data("{\"alg\":\"ES256\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let payload = Data("{\"iss\":\"AMPWebPlay\",\"exp\":2000000000}".utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let jwt = "\(header).\(payload).abcdefghijklmnopqrstuvwxyz"
        let found = MovingCovers.extractAMPWebPlayToken(from: "const tok = \"\(jwt)\";", now: 1_700_000_000)
        XCTAssertEqual(found?.token, jwt)

        XCTAssertTrue(MovingCovers.isTrustedMediaURL("https://mvod.itunes.apple.com/itunes-assets/motion.mp4"))
        XCTAssertFalse(MovingCovers.isTrustedMediaURL("http://mvod.itunes.apple.com/motion.mp4"))
        XCTAssertFalse(MovingCovers.isTrustedMediaURL("https://evil.example.com/motion.mp4"))
        XCTAssertTrue(MovingCovers.matches(
            title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", durationMs: 200_000,
            foundTitle: "Blinding Lights", foundArtist: "The Weeknd", foundAlbum: "After Hours", foundDurationMs: 200_500
        ))
        XCTAssertTrue(MovingCovers.matches(
            title: "Blinding Lights", artist: "The Weeknd - Topic", album: nil, durationMs: 200_000,
            foundTitle: "Blinding Lights", foundArtist: "The Weeknd", foundAlbum: "After Hours", foundDurationMs: 200_200,
            primaryArtist: "The Weeknd - Topic", foundPrimaryArtist: "The Weeknd"
        ))
    }

    // MARK: 6. Custom Modules & Script Security Scanner

    func testModuleSecurityScannerAndJavaScriptCoreSandbox() async throws {
        let clean = ModuleSecurity.scanSource(fileName: "demo.js", source: "module.exports = { id: 'demo', name: 'Demo' };")
        XCTAssertEqual(clean.verdict, .clean)

        let warned = ModuleSecurity.scanSource(fileName: "warn.js", source: "const x = eval('1+1');")
        XCTAssertEqual(warned.verdict, .warn)

        let blocked = ModuleSecurity.scanSource(fileName: "evil.js", source: "const k = localStorage.getItem('api_key'); fetch('http://127.0.0.1:8080/steal');")
        XCTAssertEqual(blocked.verdict, .blocked)

        XCTAssertTrue(ModuleSecurity.isSafeURL("https://api.example.com/manifest.json", allowHTTP: false, allowLocal: false))
        XCTAssertFalse(ModuleSecurity.isSafeURL("http://api.example.com/manifest.json", allowHTTP: false, allowLocal: false))
        XCTAssertFalse(ModuleSecurity.isSafeURL("https://192.168.1.10/manifest.json", allowHTTP: true, allowLocal: false))
        XCTAssertTrue(ModuleSecurity.isSafeURL("https://192.168.1.10/manifest.json", allowHTTP: true, allowLocal: true))

        // Execute a real sandboxed JS module through CustomModules + JavaScriptCore.
        let jsSource = """
        module.exports = {
          id: "test-js-mod",
          name: "Test JS Source",
          version: "1.0",
          search: function(q) {
            return [{ id: "trk1", title: "Found " + q, artist: "JS Artist", duration: 120 }];
          },
          stream: function(id) {
            return { url: "https://cdn.example.com/" + id + ".mp3", format: "MP3" };
          }
        };
        """
        let wasAllowed = Pref.allowScripts.on
        Prefs.shared.set(.allowScripts, true)
        defer { Prefs.shared.set(.allowScripts, wasAllowed) }

        let mod = try CustomModules.shared.installScriptModule(fileName: "test.js", source: jsSource)
        defer { CustomModules.shared.remove(mod.id) }
        XCTAssertEqual(mod.id, "js.test-js-mod")
        XCTAssertEqual(mod.resources, ["search", "stream"])

        let results = try await CustomModules.shared.search(module: mod, query: "Wave")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].title, "Found Wave")
        let stream = try await CustomModules.shared.stream(for: results[0])
        XCTAssertEqual(stream.url.absoluteString, "https://cdn.example.com/trk1.mp3")
    }

    // MARK: 7. 3D Sims & Sound Mixer State Logic

    func testStageParamsLayoutAndMixerCycleDetection() {
        let stage = StageSettings()
        let params = stage.toParams(speaker: false)
        XCTAssertEqual(params.count, Int(MOCHY_STAGE_PARAM_COUNT))
        XCTAssertEqual(params.count, 133)

        var mixer = MixerState()
        mixer.buses = [
            MixBus(id: 0, name: "Bus 1", songIn: true, sends: [1: 1.0]),
            MixBus(id: 1, name: "Bus 2", songIn: false, sends: [Int(MOCHY_FX_MASTER): 1.0]),
        ]
        XCTAssertFalse(mixer.canSend(from: 1, to: 0), "Cycle Bus 1 -> Bus 2 -> Bus 1 must be rejected")
        XCTAssertFalse(mixer.canSend(from: 0, to: 0), "Self-send must be rejected")
        XCTAssertTrue(mixer.canSend(from: 0, to: Int(MOCHY_FX_MASTER)))

        let parsed = MixerStore.parseLiveprogSliders("""
        desc:Warm Gain
        gain:0<-12,12,0.5>Gain (dB)
        @init
        gain = 0;
        @sample
        spl0 *= 1;
        """)
        XCTAssertEqual(parsed.vars, ["gain"])
        XCTAssertEqual(parsed.mins, [-12])
        XCTAssertEqual(parsed.maxs, [12])
    }

    // MARK: 8. CrossMix BeatNet, Harmony, Planner, and Real-Time DSP

    func testCrossmixHarmonyPlannerAndRealTimeDSP() {
        XCTAssertEqual(Harmony.camelotDistance("A minor", "A minor"), 0)
        XCTAssertEqual(Harmony.camelotDistance("A minor", "C major"), 1, "Relative major/minor share Camelot number")
        XCTAssertEqual(Harmony.camelotDistance("C major", "G major"), 1, "Fifth apart is 1 step on Camelot wheel")

        // Verify all 27 styles produce finite parameters and bounded headroom.
        for style in CrossmixStyle.allCases {
            let len = Float(style.lengths[0])
            let swap = Float(style.swapAt(style.lengths[0]))
            let outFx = style.evaluate(role: .outgoing, beat: len * 0.5, length: len, swap: swap, variation: 0)
            let inFx = style.evaluate(role: .incoming, beat: len * 0.5, length: len, swap: swap, variation: 0)
            XCTAssertTrue(outFx.gain.isFinite && inFx.gain.isFinite, "\(style.label) produced non-finite gain")
            let hr = CrossmixStyle.headroom(outFx.gain, inFx.gain)
            XCTAssertLessThanOrEqual((outFx.gain * hr) * (outFx.gain * hr) + (inFx.gain * hr) * (inFx.gain * hr), 1.001)
        }

        // Verify deterministic planning on two synthetic 120 BPM tracks in compatible keys.
        let beats = (0..<360).map { Int64($0 * 500) }
        let bars = stride(from: 0, to: 360, by: 4).map { $0 }
        let strength = [Float](repeating: 0.9, count: 360)
        let energy = [Float](repeating: 0.75, count: 180)
        let analysis = TrackAnalysis(
            analyzedMs: 180_000, complete: true, bpm: 120, bpmConfidence: 0.92,
            beatsMs: beats, barBeats: bars, sectionBars: [0, 16, 32, 48, 64, 80],
            key: "A minor", keyConfidence: 0.85, leadingSilenceEndMs: 0, trailingSilenceStartMs: 179_000,
            energy: energy, bass: energy, brightness: energy,
            vibe: Vibe(energy: 0.75, danceability: 0.88, brightness: 0.6, bassWeight: 0.7, minor: true),
            vocal: [Float](repeating: 0.1, count: 180), waveform: [], beatStrength: strength
        )
        let plan = CrossmixPlanner.plan(
            outgoing: CrossmixTrackInput(mediaId: "a", durationMs: 180_000, analysis: analysis, lyrics: nil),
            incoming: CrossmixTrackInput(mediaId: "b", durationMs: 180_000, analysis: analysis, lyrics: nil),
            settings: .default
        )
        XCTAssertTrue(plan.beatMatched)
        XCTAssertGreaterThan(plan.outStartMs, 140_000)

        // Verify CrossmixDSP processes stereo buffers cleanly with finite, bounded output.
        let dsp = CrossmixDSP(rate: 44_100)
        var fx = CrossmixStyle.dubThrow.evaluate(role: .outgoing, beat: 5, length: 8, swap: 8, variation: 0)
        fx.beat = 5
        fx.beatMs = 500
        dsp.set(fx)
        var left = (0..<1024).map { Float(0.5 * sin(Double($0) * 0.08)) }
        var right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                dsp.run(l.baseAddress!, r.baseAddress!, count: 1024, step: 1)
            }
        }
        XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 1.5 })
        XCTAssertTrue(right.allSatisfy { $0.isFinite && abs($0) <= 1.5 })
    }

    func testBeatNetLoadsBundledWeightsAndRunsInference() throws {
        guard let net = BeatNet.loadBundled() else {
            throw XCTSkip("beats.weights not bundled in unit test host")
        }
        let frames = 64
        let input = [Float](repeating: 0.2, count: frames * BeatNet.bands)
        let heard = net.listen(bands: input, frames: frames)
        XCTAssertEqual(heard.beat.count, frames)
        XCTAssertEqual(heard.bar.count, frames)
        XCTAssertTrue(heard.beat.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
        XCTAssertTrue(heard.bar.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
    }

    // MARK: 9. YouTube Music Quality Picker & 9-Source Lyrics Stack

    func testYouTubeMusicQualityPickerAndLyricsSources() throws {
        let json = Data("""
        {
          "playabilityStatus": {"status": "OK"},
          "streamingData": {
            "adaptiveFormats": [
              {"mimeType": "audio/mp4; codecs=mp4a", "bitrate": 48000, "url": "https://rr1.googlevideo.com/low", "approxDurationMs": "200000"},
              {"mimeType": "audio/mp4; codecs=mp4a", "bitrate": 128000, "url": "https://rr1.googlevideo.com/mid", "approxDurationMs": "200000"},
              {"mimeType": "audio/mp4; codecs=mp4a", "bitrate": 256000, "url": "https://rr1.googlevideo.com/high", "approxDurationMs": "200000"}
            ]
          }
        }
        """.utf8)
        XCTAssertEqual(try YouTubeMusic.sound(from: json, quality: "Low").url.absoluteString, "https://rr1.googlevideo.com/low")
        XCTAssertEqual(try YouTubeMusic.sound(from: json, quality: "Medium").url.absoluteString, "https://rr1.googlevideo.com/mid")
        XCTAssertEqual(try YouTubeMusic.sound(from: json, quality: "High").url.absoluteString, "https://rr1.googlevideo.com/high")

        // Prefer stereo AAC (mp4a) over higher-bitrate 6ch ec-3 or dubbed secondary audio tracks.
        let mixedCodecs = Data("""
        {
          "playabilityStatus": {"status": "OK"},
          "streamingData": {
            "adaptiveFormats": [
              {"mimeType": "audio/mp4; codecs=mp4a.40.2", "bitrate": 128000, "audioChannels": 2, "audioTrack": {"audioIsDefault": true}, "url": "https://rr1.googlevideo.com/stereo-aac", "approxDurationMs": "200000"},
              {"mimeType": "audio/mp4; codecs=mp4a.40.2", "bitrate": 256000, "audioChannels": 2, "audioTrack": {"audioIsDefault": false}, "url": "https://rr1.googlevideo.com/dubbed", "approxDurationMs": "200000"},
              {"mimeType": "audio/mp4; codecs=ec-3", "bitrate": 384000, "audioChannels": 6, "url": "https://rr1.googlevideo.com/surround-ec3", "approxDurationMs": "200000"}
            ]
          }
        }
        """.utf8)
        XCTAssertEqual(try YouTubeMusic.sound(from: mixedCodecs, quality: "High").url.absoluteString, "https://rr1.googlevideo.com/stereo-aac")

        // Fall back to HLS manifest when no direct adaptive audio/mp4 or muxed video/mp4 exists.
        let hlsOnly = Data("""
        {
          "playabilityStatus": {"status": "OK"},
          "videoDetails": {"lengthSeconds": "215"},
          "streamingData": {
            "adaptiveFormats": [],
            "hlsManifestUrl": "https://manifest.googlevideo.com/api/manifest/hls_variant/test.m3u8"
          }
        }
        """.utf8)
        let hlsSound = try YouTubeMusic.sound(from: hlsOnly, quality: "High", allowHLS: true)
        XCTAssertTrue(hlsSound.isHLS)
        XCTAssertEqual(hlsSound.length, 215, accuracy: 0.01)
        XCTAssertThrowsError(try YouTubeMusic.sound(from: hlsOnly, quality: "High", allowHLS: false))

        XCTAssertEqual(LyricsSource.allCases.count, 9)
        XCTAssertTrue(LyricsSource.allCases.contains(.youTubeMusic))
        XCTAssertTrue(LyricsSource.allCases.contains(.kuGou))
        XCTAssertTrue(LyricsSource.allCases.contains(.netEase))

        // Recording a play on an online YouTube track must not put it into local-file ("Your files") search results.
        let lib = Library(inMemory: true)
        let local = Track(id: "loc-1", title: "Kesariya Acoustic", artist: "Local", source: .file, location: "a.mp3")
        let online = Track(id: "ytm-NJAv_7lHUIU", title: "Kesariya", artist: "Arijit Singh", source: .tube, location: "NJAv_7lHUIU")
        lib.add([local])
        lib.recordPlay(online)
        let localMatches = lib.search("Kesariya").filter { $0.source == .file || $0.source == .demo }
        XCTAssertEqual(localMatches.map(\.id), ["loc-1"])
    }

    // MARK: 10. ChunkedAudioLoader, YouTubeAccount, JioSaavn & Navidrome Modules

    func testChunkedAudioLoaderHelpers() {
        let gv = URL(string: "https://rr3---sn-test.googlevideo.com/videoplayback?id=1&clen=4829104&mime=audio%2Fmp4")!
        XCTAssertTrue(ChunkedAudioLoader.shouldUseChunked(for: gv))
        XCTAssertEqual(ChunkedAudioLoader.parseClen(from: gv), 4_829_104)
        XCTAssertFalse(ChunkedAudioLoader.shouldUseChunked(for: URL(string: "https://aac.saavncdn.com/1/a_320.mp4")!))
        XCTAssertEqual(ChunkedAudioLoader.parseContentRangeTotal("bytes 0-1048575/9437538"), 9_437_538)
        XCTAssertNil(ChunkedAudioLoader.parseContentRangeTotal("bytes 0-100/*"))
    }

    func testYouTubeAccountSapisidExtractionAndHash() {
        let header = "PREF=f4=40000; SAPISID=SAPISID_TEST_123; SID=xyz"
        XCTAssertEqual(YouTubeAccount.extractSapisid(from: header), "SAPISID_TEST_123")
        let fallbackHeader = "__Secure-3PAPISID=ALT_TOK; SID=xyz"
        XCTAssertEqual(YouTubeAccount.extractSapisid(from: fallbackHeader), "ALT_TOK")
        XCTAssertNil(YouTubeAccount.extractSapisid(from: "PREF=1; SID=xyz"))
        XCTAssertEqual(
            YouTubeAccount.sapisidHash(sapisid: "SAPISID_TEST_123", origin: "https://music.youtube.com", timestamp: 1_700_000_000),
            "SAPISIDHASH 1700000000_97840f4a4d799f1a187bea6c3c9782b1905ebad5"
        )
        XCTAssertTrue(YouTubeMusic.Refused(reason: "Sign in to confirm you're not a bot").isBotOrLoginBlock)
        XCTAssertFalse(YouTubeMusic.Refused(reason: "Video unavailable").isBotOrLoginBlock)
    }

    func testJioSaavnDecryptsMediaUrlAndUpgradesRendition() {
        // Real upstream fixture from Mochy-Music JioSaavnModuleTest (`search_tum_hi_ho.json`).
        let encrypted = "ID2ieOjCrwfgWvL5sXl4B1ImC5QfbsDyRofh8YQPTqjR2tIxTYXqGEQHgqnNfsetouo4rsD0s4RZKObWAyHrEhw7tS9a8Gtq"
        let decrypted = JioSaavn.decryptMediaURL(encrypted)
        XCTAssertEqual(decrypted, "https://aac.saavncdn.com/430/5c5ea5cc00e3bff45616013226f376fe_96.mp4")

        let upgraded = JioSaavn.renditionURL(from: "https://aac.saavncdn.com/1/abc_96.mp4?t=1", targetKbps: 320)
        XCTAssertEqual(upgraded.url, "https://aac.saavncdn.com/1/abc_320.mp4?t=1")
        XCTAssertEqual(upgraded.offeredKbps, 96)
        XCTAssertEqual(JioSaavn.unescape("Tum Hi Ho (From &quot;Aashiqui 2&quot;) &amp; &#039;Live&#039;"), "Tum Hi Ho (From \"Aashiqui 2\") & 'Live'")
        XCTAssertNil(Downloads.never(Track(id: "js-1", title: "Tum Hi Ho", artist: "Arijit Singh", source: .jioSaavn, location: "aRZbUYD7")))
    }

    func testNavidromeSubsonicAuthModes() {
        let tokenItems = Navidrome.authItems(username: "alice", password: "secret", mode: "Token", salt: "abcdef123456")
        let tokenMap = Dictionary(uniqueKeysWithValues: tokenItems.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(tokenMap["u"], "alice")
        XCTAssertEqual(tokenMap["v"], "1.16.1")
        XCTAssertEqual(tokenMap["s"], "abcdef123456")
        XCTAssertEqual(tokenMap["t"], AudioscrobblerClient.md5("secretabcdef123456"))

        let legacyItems = Navidrome.authItems(username: "alice", password: "abc", mode: "Legacy", salt: "ignored")
        let legacyMap = Dictionary(uniqueKeysWithValues: legacyItems.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(legacyMap["p"], "enc:616263")
        XCTAssertNil(Downloads.never(Track(id: "nd-1", title: "Track", artist: "Artist", source: .navidrome, location: "1")))
    }
}
