# Progress

An iPhone recreation of the UI of [Mochy Music](https://github.com/realidkroo/Mochy-Music) by realidkroo (GPL-3.0).
Mochy is based on ViviMusic and Metrolist. Those credits stay in the README and the About screen.

## Step 0: checks (2026-12-31)

- Windows 11, no Mac, so builds go to a GitHub Actions macOS runner.
- git, ffmpeg and gh are installed; gh is signed in with the `repo` and `workflow` scopes.
- adb is installed but not on PATH: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`. Nothing to install.
- Phone: NOT detected. Windows lists no phone on USB, so step 1 on the device has not started.
- `reference/Mochy-Music`: main at 079c5e5, version 10.6.7, package `com.mochy.mochymusic`.
- `reference/NatuneGroup-Mochy`: dev at e4cd647. Its Mochy UI is on `dev`; `main` is plain Metrolist.

## Waiting on

1. Phone connected and authorised for USB debugging.
2. Decision: use the NatuneGroup client, or build new in SwiftUI.

## Next

Step 1: capture every screen to `docs/ui/`, then write `docs/UI_SPEC.md`.
