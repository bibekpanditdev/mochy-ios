# Progress

An iPhone recreation of the UI of [Mochy Music](https://github.com/realidkroo/Mochy-Music) by realidkroo (GPL-3.0).
Mochy is based on ViviMusic and Metrolist. Those credits stay in the README and the About screen.

## Step 0: checks (2026-12-31)

- Windows 11, no Mac, so builds go to a GitHub Actions macOS runner.
- git, ffmpeg and gh are installed; gh is signed in with the `repo` and `workflow` scopes.
- adb is installed but not on PATH: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`. Nothing to install.
- Phone: connected and allowed. It refuses taps from the PC, so the owner tapped and recorded.
- `reference/Mochy-Music`: main at 079c5e5, version 10.6.7, package `com.mochy.mochymusic`.
- `reference/NatuneGroup-Mochy`: dev at e4cd647. Its Mochy UI is on `dev`; `main` is plain Metrolist.

## Step 1: study

- Done from source: [docs/UI_SPEC.md](docs/UI_SPEC.md).
- Four screenshots (home, artist, playlist, search results) and a 2:39 screen recording of the rest, in `docs/ui/android`. Git ignores them: they show a personal library.
- Measured values from them: UI_SPEC.md, sections 17 and 18. What is left out: [docs/DIFF.md](docs/DIFF.md).

## Decisions

- Build new in SwiftUI.
- The repository is public: https://github.com/bibekpanditdev/mochy-ios
- Player: Poster by default, as on the phone. Flagship stays, as a choice in Settings and for YouTube songs.

## Steps 3 and 4: the app

- Written: every screen in PLAN.md, file and YouTube playback, queue, lyrics, playlists and likes.
- Written: unit tests, a UI test that photographs every screen, the GitHub Actions workflow, README and INSTALL.
- Checked by hand: the lyrics services' answers with three songs, and the links in the credits.
- Online music from Audius: Home, Search, genres, artists and playlists. `testStreamsAnOnlineSong` plays a real one.
- Home's Random plays, Speed dial and account popup. Poster's sound bars listen to online songs too (`StreamTap.swift`).
- Mochy's Timeline and Lyrics player styles (`SplitPlayer.swift`) and Edit home (`EditHome.swift`).

## Step 5: build

- Green: Xcode 16.4, 23 unit tests and 7 screen tests on an iPhone 16 Pro simulator (iOS 18.5), and the unsigned IPA. `gh run list` shows the newest run.
- The screen tests run on four Macs at once and save their pictures as the artifacts `screenshots-ScreenTests`, `screenshots-SettingsTests`, `screenshots-SettingsPageTests` and `screenshots-PlayerTests`.
- By hand: `gh workflow run iOS -f quick=true` only looks for compile errors, `-f only=ScreenTests/testWelcome` runs one test.
- GitHub is often short of arm64 Macs. It drops a job after 15 minutes without one; rerun it with `gh run rerun <id> --failed`. `macos-15-intel` has the same Xcode and simulator but takes over an hour.
- Player load, measured in the simulator with the unoptimised build: the main thread is 28 to 60 % busy while the player is open, never stuck.

## Step 6: compare

- Six rounds done, see docs/DIFF.md: three against the first recording, three against the full tour. The recordings stay on the owner's PC.

## The full tour (branch `match-recording`)

The owner's second recording shows every page of Mochy 10.6.7. Section 19 of UI_SPEC.md lists what it added, PLAN.md has the checklist.

- Written: the welcome flow, the Mochy tab with its ID card, all of Settings, listening stats, the styles picker with Turntable, iPod, Full video, Bedside and Big clock, the menus, the new Library tabs and moods in Search.
- Every switch in Settings does something. What an iPhone can't do is dimmed and says why.
- `Sound.swift` holds the equalizer and effects, `StreamSource.swift` the fades between songs.
- Lyrics come from five services: LRCLIB, lrc.red, Better Lyrics, LyricsPlus and Unison (`LyricsSource.swift`). SimpMusic's answers only its own app.
- Of the music projects Mochy credits, AutoEq and song.link are used. Kurl's server is closed to other apps. Monochrome takes streams out of Tidal, which this app doesn't do.
- Lyrics on the island: `Island.swift` starts and feeds the Live Activity, the `MochyIsland` extension in `Island/` draws it, `SungLine.swift` is shared by both. Everything sent has to stay under 4 KB, so the cover is a tiny JPEG.
- A real iPhone takes no Live Activity updates from an app that only plays music behind others; the simulator does, so it can't show this fault. The whole song is therefore sent while the app is open, and timers in the extension uncover each line (`Reveal`, with the font `Island/reveal.ttf` made by `Scripts/reveal_font.py`). iOS leaves the whole island empty when its drawing takes more than 10 seconds or weighs more than 2 MB, so the lock screen card and the dimmed screen only show the song, and a long song gets fewer, longer parts and stops early when even those are too many (`SungLine.pack`). After the next song begins behind other apps, or after a pause or a jump there, the activity ends, and iOS's own music display goes on with the sung line as its title (`NowPlaying.swift`).
- Downloads are in `Downloads.swift`: supports YouTube Music (via InnerTubeX), Monochrome FLAC (with optional lossless upgrade), custom web/script modules, and artist-offered Audius files. `StreamSource` plays local downloaded files offline and in the background.
- InnerTubeX's way to YouTube Music is in `YouTubeMusic.swift`. `Pref.innerTube` switches back to official search and player.
- Monochrome lossless FLAC streaming and custom server discovery are in `Monochrome.swift` and `MonochromeViews.swift`; direct TIDAL playlist/favorites import is in `TidalImport.swift` and `TidalImportSheet.swift`.
- SimpMusic rich/synced/plain lyrics are integrated in `LyricsSource.swift` alongside LRCLIB, lrc.red, Better Lyrics, LyricsPlus, Unison, and custom-module lyrics.
- Discord Gateway v9 Rich Presence (`DiscordRPC.swift`, `DiscordSettingsView.swift`) and Last.fm / Libre.fm Audioscrobbler 2.0 (`Audioscrobbler.swift`) are wired into playback and Likes.
- Moving Covers (`MovingCovers.swift`, `MovingCoverView.swift`), PiP Floating Lyrics (`FloatingLyrics.swift`), and Flagship/Turntable Lock Screen mode (`LockScreenPlayer.swift`, `SungLineWidget.swift`) are wired into the player and settings.
- Custom HTTP Web Modules and sandboxed `JavaScriptCore` (`.js`) modules with static security scanning are in `ModuleSecurity.swift`, `CustomModules.swift`, and `CustomModuleSheets.swift`.
- Native C++17 3D Sims (`App/AudioNative/stage/` + `StageModel.swift` + `StageRoomView.swift`), native C++17 Sound Mixer + JamesDSP EEL2 LiveProg (`App/AudioNative/fx/` + `jamesdsp_eel2/` + `MixerModel.swift` + `MixerView.swift`), and pure Swift CrossMix (`App/Playback/Crossmix/` + `Transition.swift`) are wired into `StreamTap.swift`, `StreamSource.swift`, `PlayerModel.swift`, `project.yml`, and `.github/workflows/ios.yml`.
- Text sizes in the code are Mochy's own. `MochyType` in `Theme.swift` enlarges small text the way the recorded phone does.
- The app opens at a page with `-place <name>`, for pictures: `-demo -place equalizer`.

## Tested, and not tested

| Tested in the simulator | How |
| --- | --- |
| An online song streams, and goes on for 20 seconds in the background | `testStreamsAnOnlineSong`, `testOnlineMusic` |
| An audio file is imported and plays | Unit test with a real file |
| Synced lyrics from the real services, each on its own | `testFindsRealLyrics`, `testEveryLyricsServiceAnswers` |
| Queue, shuffle, repeat, playlists, likes, lyrics timing | Unit tests with a store in memory |
| Every screen opens and looks right | Screen tests and the pictures |

| Not tested | Why |
| --- | --- |
| A real iPhone: installing, sound, lock screen, headphones, calls | Needs the phone |
| A YouTube song playing | YouTube asks GitHub's computers to sign in. The player and its error message show up. |
| YouTube's official search | Needs the owner's key. Reading a reply is unit tested. |

## Step 7: hand over

[INSTALL.md](INSTALL.md) is the next step.
