# Plan

An iPhone app in SwiftUI that recreates Mochy's UI and plays the user's own files, songs from the open catalogue Audius, and YouTube in its official player. The look comes from [docs/UI_SPEC.md](docs/UI_SPEC.md).

## Decisions

- **Build new, not fork.** NatuneGroup's Mochy client compiles for iOS but extracts YouTube streams and downloads, which this project must not do. It is Kotlin Compose, too.
- **iOS 17+, Swift, SwiftUI, MVVM, no third-party packages.** XcodeGen makes the project file; the `.xcodeproj` is not committed.
- **One data path.** Fake data is a seeded in-memory library, started with the `-demo` launch argument. Every screen reads the same `Library` either way, so there are no separate mock screens.

## Architecture

| Layer | What it holds |
|---|---|
| `App/Design` | Colours, type, motion, glass, buttons, cover images and their colours, ambient shader |
| `App/Model` | `Track`, `Playlist`, `Library` (SwiftData behind it), file import, the Audius catalogue, demo data |
| `App/Playback` | `MusicSource` protocol, `LocalFileSource`, `StreamSource` (Audius), `YouTubeSource`, `DemoSource`, `PlayQueue`, `PlayerModel`, lock screen controls |
| `App/Lyrics` | LRC parser, LRCLIB client, `LyricsModel` |
| `App/Screens` | One folder per area: root, player, home, search, library, detail, settings |
| `Tests` | Queue, LRC, title clean-up, library storage, YouTube reply parsing |
| `UITests` | Walks the app by tapping and saves a screenshot of every screen |

Rules that shape the code:

- `PlayerModel` talks only to `MusicSource`. A source says whether it may play in the background; YouTube says no, so the player pauses it when its video is hidden or the app leaves the screen.
- The YouTube player is Google's own embed, at least 200×200, with nothing drawn over it.
- The YouTube key is typed in Settings and kept in the Keychain, so it never reaches git or the build.

## Screen checklist

| Screen | UI | Reads the real library and sources | Simulator screenshot |
|---|---|---|---|
| Tab bar and mini player | [x] | [x] | [x] |
| Full player | [x] | [x] | [x] |
| Player menu | [x] | [x] | [x] |
| Home | [x] | [x] | [x] |
| Home, empty library | [x] | [x] | [x] |
| Search | [x] | [x] | [x] |
| Search results | [x] | [x] | [x] |
| Library | [x] | [x] | [x] |
| Library lists | [x] | [x] | [x] |
| Playlist | [x] | [x] | [x] |
| Album | [x] | [x] | [x] |
| Artist | [x] | [x] | [x] |
| Lyrics | [x] | [x] | [x] |
| Queue | [x] | [x] | [x] |
| Settings tab and pages | [x] | [x] | [x] |
| About | [x] | [x] | [x] |
| Song menu | [x] | [x] | [x] |
| Home's speed dial, Random plays and account popup | [x] | [x] | [x] |
| Online playlist, genre and artist | [x] | [x] | [x] |

## Risks

| Risk | What we do |
|---|---|
| No Mac, so nothing compiles locally | GitHub Actions builds and tests every push; keep the code to well-known APIs |
| The spec comes from source, not the real screen | Compare with phone screenshots before calling anything a match |
| Simulator can't prove background audio, lock screen or real speakers | List them as untested until tried on the iPhone |
| YouTube refuses some embeds, and the key has a daily quota | Clear error with Skip; search only when Search is pressed |
| Audius is down or lacks a song | Home and Search say so with a retry; own files keep working |
| LRCLIB has no match, or a wrong one | Match on duration; show "No lyrics found" |
| Free signing lasts 7 days | Say so in INSTALL.md |
| GPL-3.0 and Apple's App Store terms conflict | Sideload only; publish the source |
