# Plan

An iPhone app in SwiftUI that recreates Mochy's UI and plays the user's own files, songs from YouTube Music and the open catalogue Audius, and YouTube videos in its official player. The look comes from [docs/UI_SPEC.md](docs/UI_SPEC.md).

## Decisions

- **Build new, not fork.** NatuneGroup's Mochy client compiles for iOS but it is Kotlin Compose, and it downloads songs, which this project must not do.
- **iOS 17+, Swift, SwiftUI, MVVM, no third-party packages.** XcodeGen makes the project file; the `.xcodeproj` is not committed.
- **One data path.** Fake data is a seeded in-memory library, started with the `-demo` launch argument. Every screen reads the same `Library` either way, so there are no separate mock screens.

## Architecture

| Layer | What it holds |
|---|---|
| `App/Design` | Colours, type, motion, glass, buttons, cover images and their colours, ambient shader |
| `App/Model` | `Track`, `Playlist`, `Library` (SwiftData behind it), file import, the Audius catalogue, demo data |
| `App/Playback` | `MusicSource` protocol, `LocalFileSource`, `StreamSource` (YouTube Music, Audius), `YouTubeSource`, `DemoSource`, `PlayQueue`, `PlayerModel`, lock screen controls |
| `App/Lyrics` | LRC and TTML readers, the five lyrics services, `LyricsModel` |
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
| YouTube changes or closes the way InnerTubeX uses | The song goes to YouTube's own player. A switch goes back to the official search and player |
| YouTube refuses some embeds, and the key has a daily quota | Clear error with Skip; search only when Search is pressed |
| Audius is down or lacks a song | Home and Search say so with a retry; own files keep working |
| A lyrics service is down, or has no match or a wrong one | Ask the next one; match on title, artist and duration; let the user switch; look again after a week |
| Free signing lasts 7 days | Say so in INSTALL.md |
| GPL-3.0 and Apple's App Store terms conflict | Sideload only; publish the source |

## Second recording: the full tour of Mochy 10.6.7

The owner recorded every page, from the first start to Storage, and wants the same pages here, Settings above all. The recording stays on the owner's PC. Sizes, wording and timings come from Mochy's source.

Rule for switches: a switch that can work on an iPhone works. One that can't is drawn the way Mochy draws a disabled row and says why when tapped, so nothing pretends.

- [ ] Mochy tab: ID card, scratch card, tiles, version, contributors, support, socials
- [ ] Settings: tiles, list view, search, recommendations
- [ ] App behaviour, Playback, Now playing, Security & privacy
- [ ] Audio Lab: Equalizer, Audio Effect, Transition, Audio Pass
- [ ] Audio Quality, Customize, Storage
- [ ] App Manager, Module Manager, Sources, module page, Module Store, Integrations, Socials, Device integration
- [ ] Listening stats
- [ ] Welcome flow, from the splash to "You're good to go"
- [ ] Player styles picker, Turntable, iPod, Full video
- [ ] Song, player and playlist menus
- [ ] Library: Offline, Imported and the import banner. Search: moods. Home: genre rows

Not copied: album covers in Mochy's tutorial (their licence isn't Mochy's to give), and downloads from YouTube or Monochrome. Songs whose artists offer them on Audius can be downloaded, on the owner's request of 2026-12-31. Playing YouTube Music's sound was ruled out at first. The owner asked for it later, after Mochy's InnerTubeX.
