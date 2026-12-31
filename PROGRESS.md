# Progress

An iPhone recreation of the UI of [Mochy Music](https://github.com/realidkroo/Mochy-Music) by realidkroo (GPL-3.0).
Mochy is based on ViviMusic and Metrolist. Those credits stay in the README and the About screen.

## Step 0: checks (2026-12-31)

- Windows 11, no Mac, so builds go to a GitHub Actions macOS runner.
- git, ffmpeg and gh are installed; gh is signed in with the `repo` and `workflow` scopes.
- adb is installed but not on PATH: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`. Nothing to install.
- Phone: connected and allowed. It refuses taps from the PC (Xiaomi's "USB debugging (Security settings)" is off).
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
- Checked by hand: LRCLIB's search and its "not found" answer, and the links in the credits.
- Online music from Audius: Home, Search, genres, artists and playlists. `testStreamsAnOnlineSong` plays a real one.
- Home's Random plays, Speed dial and account popup. Poster's sound bars listen to online songs too (`StreamTap.swift`).
- Mochy's Timeline and Lyrics player styles (`SplitPlayer.swift`) and Edit home (`EditHome.swift`).

## Step 5: build

- The app compiles with Xcode 16.4, all unit tests pass on an iPhone 16 Pro simulator (iOS 18.5), and the unsigned IPA is an artifact of each run.
- Screen tests: the first run stopped early in three of seven (the tests, not the app). Fixed in `8521303`.
- GitHub is short of arm64 Macs. It drops a job after 15 minutes without one; rerun it (`gh run rerun <id> --failed`). `macos-15-intel` has the same Xcode and simulator but takes over an hour.
- A temporary branch `syntax-check` measures how busy the player keeps the processor. Delete it afterwards.

## Step 6: compare

- Round 1 done, see docs/DIFF.md. Reference frames come from `docs/ui/android/walkthrough.mp4`, on the PC only.

## Then

Two more rounds, tick PLAN.md's checklist, step 7: hand over.
