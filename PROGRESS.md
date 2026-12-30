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
- **Nothing has been compiled or run yet.** This PC has no Swift compiler; the first build happens on GitHub.
- Checked by hand: LRCLIB's search and its "not found" answer, and the links in the credits.
- Online music from Audius: Home, Search, genres, artists and playlists. Checked from the PC with real requests, not yet in the app.
- Home's Random plays, Speed dial and account popup. Poster's sound bars listen to online songs too (`StreamTap.swift`).
- Mochy's Timeline and Lyrics player styles (`SplitPlayer.swift`) and Edit home (`EditHome.swift`).

## Step 5: build

- GitHub's macOS runners were delayed on the evening of 30 December (UTC). Runs waited for hours without starting.
- Next: read the log of the newest run (`gh run list`), fix, push, until it is green. `testStreamsAnOnlineSong` and `testOnlineMusic` show whether online music really plays.

- A temporary branch `syntax-check` runs Swift's parser on a Linux runner. Delete it once the iPhone build works.

## Then

Step 6: three rounds against the recording, in docs/DIFF.md. Tick PLAN.md's checklist. Step 7: hand over.
