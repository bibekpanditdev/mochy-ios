<img src="docs/readme/banner.jpg" alt="Mochy for iPhone: the home screen, the welcome page and the player" />

<div align="center">

  <sub>The unofficial iPhone version of <a href="https://github.com/realidkroo/Mochy-Music">Mochy Music</a> by realidkroo. Free and open source. It's still in development, so expect some bugs!! :3</sub>

  <div>
    <a href="https://github.com/bibekpanditdev/mochy-ios/stargazers"><img src="https://shieldcn.dev/github/stars/bibekpanditdev/mochy-ios.svg?mode=dark&radius=999&font=geist&split=true&height=28&fontSize=13&labelColor=1e1e2e&labelTextColor=ffffff&color=313244&valueColor=ffffff&logoColor=f9e2af" alt="Stars" /></a>
    <a href="INSTALL.md"><img src="https://shieldcn.dev/badge/iOS-17%2B-313244.svg?mode=dark&radius=999&font=geist&split=true&height=28&fontSize=13&labelColor=1e1e2e&labelTextColor=ffffff&color=313244&valueColor=ffffff&logo=apple&logoColor=94e2d5" alt="iOS 17 or later" /></a>
    <a href="LICENSE"><img src="https://shieldcn.dev/github/license/bibekpanditdev/mochy-ios.svg?mode=dark&radius=999&font=geist&split=true&height=28&fontSize=13&labelColor=1e1e2e&labelTextColor=ffffff&color=313244&valueColor=ffffff&logoColor=cba6f7" alt="GPL-3.0" /></a>
    <a href="#contributing"><img src="https://shieldcn.dev/badge/Help-wanted-313244.svg?mode=dark&radius=999&font=geist&split=true&height=28&fontSize=13&labelColor=1e1e2e&labelTextColor=ffffff&color=313244&valueColor=ffffff&logo=github&logoColor=fab387" alt="Help wanted" /></a>
  </div>
</div>

> [!NOTE]
> This is a personal, non-commercial project that recreates [Mochy Music](https://github.com/realidkroo/Mochy-Music), the open-source Android music player, for the iPhone. Mochy's authors did not make or approve it, so please don't send them bugs from this app. Send them [here](https://github.com/bibekpanditdev/mochy-ios/issues).

> [!WARNING]
> <details>
>   <summary>The use of this app to access YouTube Music may violate YouTube's Terms of Service.</summary>
>   <p>You use it at your own risk. You are solely responsible for any consequences. The contributors are not liable for damages, claims or actions against your account.</p>
> </details>

---

## How do I install the app?

It is not in the App Store. You put it on your iPhone yourself with a computer, and a free Apple ID is enough.

1. Download **`MochyIOS-unsigned.ipa`** from the [latest Release](https://github.com/bibekpanditdev/mochy-ios/releases/latest) (or grab the newest artifact from [Actions](https://github.com/bibekpanditdev/mochy-ios/actions/workflows/ios.yml)).
2. Put it on your iPhone with Sideloadly or AltStore. [INSTALL.md](INSTALL.md) shows every step.
3. Open Mochy. The app walks you through the rest.

> [!TIP]
> With a free Apple ID the app stops opening after 7 days. Install it again over the old one, and your music and settings stay.

## Screenshots!!!

<img src="docs/readme/browse.jpg" alt="Home, an album, the library and search" />
<img src="docs/readme/player.jpg" alt="Four of the player's styles" />
<img src="docs/readme/lyrics.jpg" alt="Lyrics in different looks and the style picker" />
<img src="docs/readme/settings.jpg" alt="Equalizer, Audio FX, Customize and the Module Manager" />

<sub>From the iPhone simulator. The songs, artists, covers and lyrics in them are invented.</sub>

## What is in it

Mochy's welcome pages, Home, Search, Library, playlists and artists, the full player in nine styles with **Moving Covers** (animated editorial artwork), **Floating Lyrics** (native iOS Picture-in-Picture), **Mochy Lock Screen** mode (Flagship & Turntable in-app + styled Lock Screen Live Activity), **Discord Rich Presence**, **Last.fm & Libre.fm** scrobbling + love sync, **Custom Web & JavaScriptCore Modules** with static security scanning, **3D Sims** (native C++17 HRTF 6-band spatializer), **Sound Mixer** (native C++17 16-bus routing, 13 built-in effects, and sandboxed JamesDSP EEL2 LiveProg scripts), and **CrossMix** (BeatNet CNN beat/bar detection, Camelot KeyFinder, 27 DJ styles, and real-time stereo DSP).

Hardware/OS features iOS forbids (USB bit-perfect DAC passthrough, Android `.apk`/`.so` dynamic code loading, replacing the OS lock screen) remain clearly documented and dimmed where applicable.

## What it plays

| Source | How it plays | In the background |
|---|---|---|
| Your own audio files, imported from the Files app | AVFoundation | Yes, with lock screen controls |
| Songs from YouTube Music, found and played the way [InnerTubeX](https://github.com/MetrolistGroup/innertubex) does it (1 MB chunked streaming + optional YouTube Music account sign-in) | Streamed & downloadable with AVFoundation | Yes, with lock screen controls |
| Plain AAC up to 320 kbps from JioSaavn (no account or API key needed; also acts as automatic fallback) | Streamed & downloadable with AVFoundation | Yes, with lock screen controls |
| Lossless FLAC songs via Monochrome (official & custom servers) | Streamed & cached with AVFoundation | Yes, with lock screen controls |
| Self-hosted Navidrome / OpenSubsonic servers (Subsonic API v1.16.1, Raw lossless or transcoded) | Streamed & downloadable with AVFoundation | Yes, with lock screen controls |
| Full songs from [Audius](https://audius.co), an open catalogue. No key or account needed | Streamed with AVFoundation | Yes, with lock screen controls |
| Custom HTTP Web Modules & sandboxed JavaScriptCore (`.js`) modules | Streamed & downloadable with AVFoundation | Yes, with lock screen controls |
| YouTube videos, when InnerTubeX is switched off or YouTube refuses a song | YouTube's official embedded player, always visible | No |

Audius holds songs that artists share there themselves, so many chart and film songs are missing or exist only as covers. **Download** in the song menu saves songs from YouTube Music (when InnerTubeX is on), JioSaavn, Monochrome (lossless FLAC), Navidrome, custom web/script modules, and artist-offered Audius tracks so they play offline.

Monochrome searches and streams lossless FLAC via Conductor v2 / Relay servers (plus custom self-hosted servers). When the default Monochrome server asks for a browser verification check, Mochy presents a visible web sheet for you to finish and save the session in Keychain. Playlists and favorites can be imported directly from **Settings > Imports** or **Settings > Integrations** via YouTube Music, Spotify, Apple Music, TIDAL, Navidrome, or CSV files.

## Lyrics

The app asks nine lyrics services one after another, until one has the song with times. None needs a key, and each can be switched off. Custom modules can also supply lyrics as a fallback.

| Service | By |
| --- | --- |
| [SimpMusic Lyrics](https://github.com/maxrave-dev/SimpMusic) | maxrave-dev (rich word-synced, line-synced & plain) |
| [lrc.red](https://lrc.red) | w4v |
| [Better Lyrics API](https://github.com/better-lyrics/api) | Boidushya |
| [LyricsPlus](https://github.com/ibratabian17/LyricsPlus) | Ibra Al Tabian |
| [Unison Lyrics](https://github.com/better-lyrics/unison) | Boidushya and its community |
| [LRCLIB](https://lrclib.net) | tranxuanthang and its community |
| YouTube Music | Built-in InnerTube lyrics |
| NetEase Cloud Music | Synced LRC lyrics |
| KuGou | Synced KRC/LRC lyrics |

## FAQ

<details>
  <summary>Q: Do I need to log in?</summary>
  <p>A: No. Songs, lyrics and your own files work without an account. A login is only for extras such as Last.fm, Discord or importing from TIDAL.</p>
</details>

<details>
  <summary>Q: Is this the official Mochy?</summary>
  <p>A: No. It is a separate app, based on Mochy's design and source code and rewritten in Swift. The real one is <a href="https://github.com/realidkroo/Mochy-Music">Mochy Music</a> for Android.</p>
</details>

<details>
  <summary>Q: Why did the app stop opening?</summary>
  <p>A: Apple's 7 days for free Apple IDs are over. Install it again over the old one.</p>
</details>

<details>
  <summary>Q: Something from Mochy is missing!!!</summary>
  <p>A: iOS forbids a few things, and others are not done yet. Open an issue, or build it and send it. :3</p>
</details>

<details>
  <summary>Q: Does everything work on a real iPhone?</summary>
  <p>A: Not everything has been tried on one. Its tests run in the simulator, so reports from real iPhones help a lot.</p>
</details>

## How do I build it myself?

You need a Mac with Xcode 16 or later, or the GitHub Actions workflow in `.github/workflows/ios.yml`.

```sh
brew install xcodegen
xcodegen generate
open MochyIOS.xcodeproj
```

To run with invented demo songs, start the app with the argument `-demo`. `-empty` starts it with an empty library, `-fresh` as a new user with online music, and `-welcome` with the welcome pages. None of them touches your saved music. `-place equalizer` opens a settings page at once; the names are in `Place` in `Router.swift`.

The workflow runs the tests, takes a screenshot of every screen and builds an unsigned IPA. [INSTALL.md](INSTALL.md) explains how to put that on an iPhone.

### YouTube key

Only needed with InnerTubeX switched off. Type it on the YouTube source: **Mochy tab > Open settings > Sources > YouTube**. It is stored in the iPhone's Keychain. Do not put a key in this repository.

### Docs

- [docs/UI_SPEC.md](docs/UI_SPEC.md): Mochy's screens, sizes, colours and animations, with the source file of each
- [PLAN.md](PLAN.md): architecture, screen checklist and risks
- [PROGRESS.md](PROGRESS.md): what is done and what was tested

## Contributing

Want to work on Mochy for iPhone? Everyone is welcome, for a big feature or a one-line fix.

1. Fork this repo and make a branch with a short name, for example `fix/player-crash`.
2. Make one fix or feature per pull request, and match the code around it.
3. Run the tests. No Mac? Turn on **Actions** in your fork and start the **iOS** workflow there. It builds the app, runs the tests and takes the screenshots.
4. Open a pull request against `main` and say what you changed and how you tried it. Add a screenshot or a recording if it can be seen.

Good places to start:

- **Try it on a real iPhone** and report what breaks: lyrics on the Dynamic Island, the lock screen, Picture in Picture, background playback, how the audio effects sound.
- **Compare it with Mochy.** [docs/DIFF.md](docs/DIFF.md) lists what still looks different.
- **Pick an [issue](https://github.com/bibekpanditdev/mochy-ios/issues)**, or open one with your idea.

> [!WARNING]
> AI written code is fine, blind AI slop is not. Read it, run it and understand it before you send it. Parts of this app were written with AI too.

Found a bug? Report it on [issues](https://github.com/bibekpanditdev/mochy-ios/issues) with your iPhone model, iOS version and what went wrong. A screenshot or recording helps a lot. Never post passwords, tokens or API keys.

## Credits

The design, the logo, the icons and the drawings of Mochy's characters come from **Mochy Music** by realidkroo (GPL-3.0). Pictures in Mochy that belong to others were left out, and the logos of music services are plain coloured tiles here. Mochy builds on these GPL-3.0 projects, and their credits stay with it:

- [ViviMusic](https://github.com/vivizzz007/vivi-music) by vivizzz007
- [Metrolist](https://github.com/MetrolistGroup/Metrolist) by Mostafa Alagamy
- [InnerTune](https://github.com/z-huang/InnerTune) by Zion Huang
- [SimpMusic](https://github.com/maxrave-dev/SimpMusic) by maxrave-dev
- [RiMusic](https://github.com/fast4x/RiMusic) by fast4x
- [ArchiveTune](https://github.com/rukamori/ArchiveTune) by Rukamori
- [Tryptify](https://github.com/tryptz/Tryptify) by tryptz

The way to YouTube Music's songs comes from [InnerTubeX](https://github.com/MetrolistGroup/innertubex) by MetrolistGroup (GPL-3.0), rewritten in Swift in `App/Model/YouTubeMusic.swift`.

Mochy also credits [Monochrome](https://monochrome.tf), [JamesDSP](https://github.com/james34602/JamesDSPManager), [JDSP4Linux](https://github.com/Audio4Linux/JDSP4Linux), [Kurl](https://github.com/johnshields/kurl) and [Redomi](https://github.com/acszo/Redomi). Monochrome FLAC support, native C++ 3D Sims / Sound Mixer / JamesDSP EEL2 LiveProg, CrossMix BeatNet + DSP, and [song.link](https://song.link) links are built in.

The Inter typeface is copyright 2016 The Inter Project Authors, under the [SIL Open Font License 1.1](App/Resources/Fonts/OFL.txt). Headphone corrections come from [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen, under the MIT licence. Online music comes from Audius and belongs to the artists who share it there. Listens can be sent to ListenBrainz, if you turn that on with your own token. The demo songs, artists, lyrics and covers are invented.

## Contributors

<a href="https://github.com/bibekpanditdev/mochy-ios/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=bibekpanditdev/mochy-ios" alt="Contributors" />
</a>

## Licence

[GPL-3.0](LICENSE), the same as Mochy Music.

<div align="center">
  <sub>Go star <a href="https://github.com/realidkroo/Mochy-Music">the original</a> too, it deserves it! :3c</sub>
</div>
