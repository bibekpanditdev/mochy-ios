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

    // MARK: 11. Recommendation Engine, Up Next Chips, Related Page & Taste Profile

    func testYouTubeMusicParsesUpNextChipsContinuationAndRelatedTab() {
        let json = Data("""
        {
          "contents": {
            "singleColumnMusicWatchNextResultsRenderer": {
              "tabbedRenderer": {
                "watchNextTabbedResultsRenderer": {
                  "tabs": [
                    {
                      "tabRenderer": {
                        "title": "Up next",
                        "content": {
                          "musicQueueRenderer": {
                            "subHeaderChipCloud": {
                              "chipCloudRenderer": {
                                "chips": [
                                  {
                                    "chipCloudChipRenderer": {
                                      "text": {"runs": [{"text": "All"}]},
                                      "isSelected": true,
                                      "navigationEndpoint": {
                                        "queueUpdateCommand": {
                                          "fetchContentsCommand": {
                                            "watchEndpoint": {"playlistId": "RDAMVMaaaaaaaaaaa"}
                                          }
                                        }
                                      }
                                    }
                                  },
                                  {
                                    "chipCloudChipRenderer": {
                                      "text": {"runs": [{"text": "Discover"}]},
                                      "isSelected": false,
                                      "navigationEndpoint": {
                                        "queueUpdateCommand": {
                                          "fetchContentsCommand": {
                                            "watchEndpoint": {"playlistId": "RDATpDiscover1", "params": "wAEB8gEC"}
                                          }
                                        }
                                      }
                                    }
                                  }
                                ]
                              }
                            },
                            "content": {
                              "playlistPanelRenderer": {
                                "contents": [
                                  {
                                    "playlistPanelVideoRenderer": {
                                      "videoId": "aaaaaaaaaaa",
                                      "title": {"runs": [{"text": "Blinding Lights"}]},
                                      "shortBylineText": {"runs": [{"text": "The Weeknd"}]},
                                      "longBylineText": {
                                        "runs": [
                                          {"text": "The Weeknd", "navigationEndpoint": {"browseEndpoint": {"browseId": "UC0WP5P-ufpRfjbNrmOWwLBQ"}}},
                                          {"text": " • "},
                                          {"text": "After Hours"}
                                        ]
                                      },
                                      "lengthText": {"runs": [{"text": "3:20"}]},
                                      "thumbnail": {"thumbnails": [{"url": "https://lh3.googleusercontent.com/cover=w120-h120"}]}
                                    }
                                  },
                                  {
                                    "playlistPanelVideoRenderer": {
                                      "videoId": "bbbbbbbbbbb",
                                      "title": {"runs": [{"text": "Save Your Tears"}]},
                                      "shortBylineText": {"runs": [{"text": "The Weeknd"}]},
                                      "lengthText": {"runs": [{"text": "3:36"}]}
                                    }
                                  },
                                  {
                                    "automixPreviewVideoRenderer": {
                                      "content": {
                                        "automixPlaylistVideoRenderer": {
                                          "navigationEndpoint": {
                                            "watchPlaylistEndpoint": {"playlistId": "RDAMVMauto123"}
                                          }
                                        }
                                      }
                                    }
                                  }
                                ],
                                "continuations": [
                                  {"nextRadioContinuationData": {"continuation": "4qmFsg_TEST_CONT"}}
                                ]
                              }
                            }
                          }
                        }
                      }
                    },
                    {
                      "tabRenderer": {
                        "title": "Related",
                        "endpoint": {"browseEndpoint": {"browseId": "MPTRt123456789"}}
                      }
                    }
                  ]
                }
              }
            }
          }
        }
        """.utf8)

        let parsed = YouTubeMusic.parseUpNext(from: json)
        XCTAssertEqual(parsed.tracks.count, 2)
        XCTAssertEqual(parsed.tracks[0].id, "ytm-aaaaaaaaaaa")
        XCTAssertEqual(parsed.tracks[0].artistID, "UC0WP5P-ufpRfjbNrmOWwLBQ")
        XCTAssertEqual(parsed.tracks[0].album, "After Hours")
        XCTAssertEqual(parsed.tracks[0].duration, 200, accuracy: 0.1)
        XCTAssertEqual(parsed.tracks[0].artwork, "https://lh3.googleusercontent.com/cover=w544-h544")
        XCTAssertEqual(parsed.continuation, "4qmFsg_TEST_CONT")
        XCTAssertEqual(parsed.relatedBrowseId, "MPTRt123456789")
        XCTAssertEqual(parsed.automixPlaylistId, "RDAMVMauto123")
        XCTAssertEqual(parsed.chips.count, 2)
        XCTAssertEqual(parsed.chips[0].title, "All")
        XCTAssertTrue(parsed.chips[0].selected)
        XCTAssertEqual(parsed.chips[1].title, "Discover")
        XCTAssertEqual(parsed.chips[1].playlistId, "RDATpDiscover1")
        XCTAssertEqual(parsed.chips[1].params, "wAEB8gEC")
    }

    func testYouTubeMusicParsesRelatedTabShelves() {
        let json = Data("""
        {
          "contents": {
            "sectionListRenderer": {
              "contents": [
                {
                  "musicCarouselShelfRenderer": {
                    "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "You might also like"}]}}},
                    "contents": [
                      {
                        "musicTwoRowItemRenderer": {
                          "title": {"runs": [{"text": "Starboy"}]},
                          "subtitle": {"runs": [{"text": "The Weeknd • 2016"}]},
                          "navigationEndpoint": {"watchEndpoint": {"videoId": "ccccccccccc"}}
                        }
                      }
                    ]
                  }
                },
                {
                  "musicCarouselShelfRenderer": {
                    "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "Other performances"}]}}},
                    "contents": [
                      {
                        "musicTwoRowItemRenderer": {
                          "title": {"runs": [{"text": "Blinding Lights (Live)"}]},
                          "subtitle": {"runs": [{"text": "The Weeknd"}]},
                          "navigationEndpoint": {"watchEndpoint": {"videoId": "ddddddddddd"}}
                        }
                      }
                    ]
                  }
                },
                {
                  "musicCarouselShelfRenderer": {
                    "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "Recommended playlists"}]}}},
                    "contents": [
                      {
                        "musicTwoRowItemRenderer": {
                          "title": {"runs": [{"text": "Synthwave Night Drive"}]},
                          "subtitle": {"runs": [{"text": "Playlist • YouTube Music"}]},
                          "navigationEndpoint": {"browseEndpoint": {"browseId": "VLRDCLAK5uy_test"}}
                        }
                      }
                    ]
                  }
                },
                {
                  "musicCarouselShelfRenderer": {
                    "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "Similar artists"}]}}},
                    "contents": [
                      {
                        "musicTwoRowItemRenderer": {
                          "title": {"runs": [{"text": "Kavinsky"}]},
                          "subtitle": {"runs": [{"text": "1.2M subscribers"}]},
                          "navigationEndpoint": {"browseEndpoint": {"browseId": "UCkavinsky123"}}
                        }
                      }
                    ]
                  }
                },
                {
                  "musicCarouselShelfRenderer": {
                    "header": {"musicCarouselShelfBasicHeaderRenderer": {"title": {"runs": [{"text": "More from The Weeknd"}]}}},
                    "contents": [
                      {
                        "musicTwoRowItemRenderer": {
                          "title": {"runs": [{"text": "Dawn FM"}]},
                          "subtitle": {"runs": [{"text": "Album • 2022"}]},
                          "navigationEndpoint": {"browseEndpoint": {"browseId": "MPREb_dawnfm"}}
                        }
                      }
                    ]
                  }
                }
              ]
            }
          }
        }
        """.utf8)

        let rel = YouTubeMusic.parseRelatedPage(from: json)
        XCTAssertEqual(rel.songs.map(\.location), ["ccccccccccc"], "Other performances must be excluded from recommended songs")
        XCTAssertEqual(rel.playlists.map(\.id), ["VLRDCLAK5uy_test"])
        XCTAssertEqual(rel.similarArtists.map(\.id), ["UCkavinsky123"])
        XCTAssertEqual(rel.albums.map(\.id), ["MPREb_dawnfm"])
    }

    func testTasteEngineRankUpNextFiltersNoiseDuplicatesSkipsAndCapsArtistRuns() {
        XCTAssertEqual(
            TasteEngine.normalizeKey(title: "Kesariya (Official Video)", artist: "Arijit Singh - Topic"),
            TasteEngine.normalizeKey(title: "Kesariya - Lyrical", artist: "Arijit Singh, Pritam")
        )

        let seed = Track(id: "seed", title: "Blinding Lights", artist: "The Weeknd", duration: 200, source: .tube, location: "seed1234567")
        let candidates: [Track] = [
            // Duplicate of seed with different ID & suffix -> must be dropped
            Track(id: "dup-seed", title: "Blinding Lights (Official Video)", artist: "The Weeknd", duration: 202, source: .tube),
            // YouTube Short (< 35s) -> must be dropped
            Track(id: "short", title: "Quick Clip", artist: "Artist A", duration: 22, source: .tube),
            // Giant jukebox (> 12 min) -> must be dropped
            Track(id: "juke", title: "Nonstop 1 Hour Mix", artist: "Artist A", duration: 1800, source: .tube),
            // Explicitly avoided song -> must be dropped
            Track(id: "bad-song", title: "Skipped One", artist: "Artist B", duration: 190, source: .tube),
            // Avoided artist -> must be dropped
            Track(id: "bad-artist", title: "Whatever", artist: "Muted Band", duration: 210, source: .tube),
            // 3 consecutive songs by SameArtist -> 3rd must be pushed after OtherArtist
            Track(id: "a1", title: "Song One", artist: "SameArtist", duration: 200, source: .tube),
            Track(id: "a2", title: "Song Two", artist: "SameArtist", duration: 200, source: .tube),
            Track(id: "a3", title: "Song Three", artist: "SameArtist", duration: 200, source: .tube),
            // Cross-provider duplicate of Song One -> must be dropped
            Track(id: "a1-dup", title: "Song One (Lyrics)", artist: "SameArtist", duration: 200, source: .jioSaavn),
            // Noisy slowed/reverb variant -> must be demoted below clean songs
            Track(id: "noisy", title: "Midnight City (Slowed + Reverb)", artist: "M83", duration: 240, source: .tube),
            // Clean tracks by different artists
            Track(id: "b1", title: "Nightcall", artist: "Kavinsky", duration: 258, source: .tube),
            Track(id: "c1", title: "Resonance", artist: "Home", duration: 213, source: .tube),
        ]

        let ranked = TasteEngine.rankUpNext(
            candidates: candidates,
            seed: seed,
            avoidSongIDs: ["bad-song"],
            avoidArtists: ["muted band"],
            sessionFinishedArtists: ["kavinsky": 2],
            limit: 10
        )

        let ids = ranked.map(\.id)
        XCTAssertFalse(ids.contains("dup-seed"))
        XCTAssertFalse(ids.contains("short"))
        XCTAssertFalse(ids.contains("juke"))
        XCTAssertFalse(ids.contains("bad-song"))
        XCTAssertFalse(ids.contains("bad-artist"))
        XCTAssertFalse(ids.contains("a1-dup"))
        // Noisy slowed variant must rank last, below all clean songs
        XCTAssertEqual(ids.last, "noisy")
        // Verify no 3 consecutive songs share the same primary artist
        for i in 2..<ranked.count {
            let p0 = TasteEngine.splitArtists(ranked[i - 2].artist).first
            let p1 = TasteEngine.splitArtists(ranked[i - 1].artist).first
            let p2 = TasteEngine.splitArtists(ranked[i].artist).first
            XCTAssertFalse(p0 == p1 && p1 == p2, "Found 3 consecutive songs by the same artist: \(ranked.map(\.artist))")
        }
    }

    func testTasteEngineTimeDecayProfileAndHomeFreshFamiliarMix() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let recentTrack = Track(id: "recent", title: "Recent Hit", artist: "New Fav", duration: 200, source: .tube, artistID: "UCnew1")
        let oldTrack = Track(id: "old", title: "Old Hit", artist: "Old Artist", duration: 200, source: .tube, artistID: "UCold1")
        var likedTrack = Track(id: "liked", title: "Always Loved", artist: "Core Artist", duration: 200, source: .tube, artistID: "UCcore1")
        likedTrack.liked = true
        let skippedTrack = Track(id: "skip", title: "Skip Me", artist: "Skip Artist", duration: 200, source: .tube)

        let listens = [
            Listen(track: "recent", date: now.addingTimeInterval(-1 * 86_400), seconds: 200),
            Listen(track: "old", date: now.addingTimeInterval(-60 * 86_400), seconds: 200),
            Listen(track: "skip", date: now.addingTimeInterval(-1 * 86_400), seconds: 180),
        ]

        let profile = TasteEngine.buildProfile(
            tracks: [recentTrack, oldTrack, likedTrack, skippedTrack],
            listens: listens,
            avoidSongIDs: ["skip"],
            now: now
        )
        // Liked (+1.5) and 1-day-old listen (~0.93) must outrank 60-day-old listen (~0.014); skipped must be absent.
        XCTAssertFalse(profile.songSeeds.map(\.id).contains("skip"))
        XCTAssertEqual(profile.songSeeds.first?.id, "liked")
        XCTAssertEqual(profile.songSeeds.dropFirst().first?.id, "recent")
        XCTAssertTrue(profile.favoriteArtists.contains("core artist"))

        // Home picker: excludes seed artist ("New Fav"), caps per-artist at 1, mixes mostly fresh with <= 25% familiar.
        let pool = [
            recentTrack, // excluded artist + familiar
            Track(id: "f1", title: "Fresh 1", artist: "Alpha", duration: 200, source: .tube),
            Track(id: "f2", title: "Fresh 2", artist: "Alpha", duration: 200, source: .tube), // 2nd by Alpha -> capped at perArtist: 1
            Track(id: "f3", title: "Fresh 3", artist: "Beta", duration: 200, source: .tube),
            Track(id: "f4", title: "Fresh 4", artist: "Gamma", duration: 200, source: .tube),
            oldTrack, // familiar
        ]
        let picked = TasteEngine.pickHomeTracks(candidates: pool, profile: profile, excludeArtist: "New Fav", limit: 4, perArtist: 1)
        XCTAssertEqual(picked.map(\.id), ["f1", "f3", "f4", "old"])
    }

    func testPlayQueueFollowPreservingManualAndAppendToTail() {
        let seed = Track(id: "s0", title: "Seed", artist: "A", source: .tube)
        let manualNext = Track(id: "m1", title: "Manual Next", artist: "B", source: .tube)
        let manualQueued = Track(id: "m2", title: "Manual Queued", artist: "C", source: .tube)
        let r1 = Track(id: "r1", title: "Radio 1", artist: "D", source: .tube)
        let r2 = Track(id: "r2", title: "Radio 2", artist: "E", source: .tube)
        let r3 = Track(id: "r3", title: "Radio 3", artist: "F", source: .tube)

        var q = PlayQueue()
        q.start([seed], at: 0, title: "Seed radio")
        q.playNext(manualNext)
        q.enqueue(manualQueued)

        // Radio populates behind manual items and deduplicates manualNext.
        q.followPreservingManual(with: [manualNext, r1, r2], title: "Seed radio")
        XCTAssertEqual(q.current?.track.id, "s0")
        XCTAssertEqual(q.upcoming.map(\.track.id), ["m1", "m2", "r1", "r2"])
        XCTAssertTrue(q.upcoming.first?.manual == true)

        // Endless continuation appends fresh tracks only, leaving current & manual untouched.
        q.appendToTail([r2, r3])
        XCTAssertEqual(q.upcoming.map(\.track.id), ["m1", "m2", "r1", "r2", "r3"])
    }
}
