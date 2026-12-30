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

## Step 1: study

- Done from source: [docs/UI_SPEC.md](docs/UI_SPEC.md).
- Not done: phone screenshots and clips in `docs/ui/`. The phone was still not detected on the last check.

## Decisions

- Build new in SwiftUI. Do the phone capture when the phone is connected.

## Next

Step 3: SwiftUI design system, then the screens in [PLAN.md](PLAN.md).

## Waiting on

- Phone connected with USB debugging allowed.
