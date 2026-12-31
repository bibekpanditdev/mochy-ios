# Mochy for iPhone (unofficial)

An iPhone app that recreates the interface of [Mochy Music](https://github.com/realidkroo/Mochy-Music), an open-source Android music player by realidkroo. It is a personal, non-commercial project. Mochy's authors did not make or approve it.

## What it plays

| Source | How it plays | In the background |
|---|---|---|
| Your own audio files, imported from the Files app | AVFoundation | Yes, with lock screen controls |
| Full songs from [Audius](https://audius.co), an open catalogue. No key or account needed | Streamed with AVFoundation | Yes, with lock screen controls |
| YouTube songs, found with your own Data API key | YouTube's official embedded player, always visible | No |

Audius holds songs that artists share there themselves, so many chart and film songs are missing or exist only as covers.

Mochy itself takes the sound out of YouTube. This app doesn't: it does not extract, download or cache YouTube streams, and it does not block ads. Playlists, likes and lyrics are stored on the iPhone.

## Lyrics

The app asks these services one after another, until one has the song with times. None needs a key, and each can be switched off. The first four time many songs word by word.

| Service | By |
| --- | --- |
| [lrc.red](https://lrc.red) | w4v |
| [Better Lyrics API](https://github.com/better-lyrics/api) | Boidushya |
| [LyricsPlus](https://github.com/ibratabian17/LyricsPlus) | Ibra Al Tabian |
| [Unison Lyrics](https://github.com/better-lyrics/unison) | Boidushya and its community |
| [LRCLIB](https://lrclib.net) | tranxuanthang and its community |

SimpMusic's lyrics service only answers SimpMusic's own app, so it isn't used.

## What is in it

Mochy's welcome pages, Home, Search, Library, playlists and artists, the full player in nine styles, lyrics, the queue, both song menus, listening stats, and the whole of Settings: Audio Lab with equalizer, effects and transitions, Audio Quality, Customize, Now playing, App Manager, modules, storage and security.

Settings an iPhone can't do, and settings that need downloading or taking the sound out of YouTube, are shown dimmed as in Mochy. A tap on one says why.

## Build

You need a Mac with Xcode 16 or later, or the GitHub Actions workflow in `.github/workflows/ios.yml`.

```sh
brew install xcodegen
xcodegen generate
open MochyIOS.xcodeproj
```

To run with invented demo songs, start the app with the argument `-demo`. `-empty` starts it with an empty library, `-fresh` as a new user with online music, and `-welcome` with the welcome pages. None of them touches your saved music. `-place equalizer` opens a settings page at once; the names are in `Place` in `Router.swift`.

The workflow runs the tests, takes a screenshot of every screen and builds an unsigned IPA. [INSTALL.md](INSTALL.md) explains how to put that on an iPhone.

## YouTube key

Type it on the YouTube source: **Mochy tab > Open settings > Sources > YouTube**. It is stored in the iPhone's Keychain. Do not put a key in this repository.

## Docs

- [docs/UI_SPEC.md](docs/UI_SPEC.md): Mochy's screens, sizes, colours and animations, with the source file of each
- [PLAN.md](PLAN.md): architecture, screen checklist and risks
- [PROGRESS.md](PROGRESS.md): what is done and what was tested

## Credits

The design, the logo, the icons and the drawings of Mochy's characters come from **Mochy Music** by realidkroo (GPL-3.0). Pictures in Mochy that belong to others were left out, and the logos of music services are plain coloured tiles here. Mochy builds on these GPL-3.0 projects, and their credits stay with it:

- [ViviMusic](https://github.com/vivizzz007/vivi-music) by vivizzz007
- [Metrolist](https://github.com/MetrolistGroup/Metrolist) by Mostafa Alagamy
- [InnerTune](https://github.com/z-huang/InnerTune) by Zion Huang
- [SimpMusic](https://github.com/maxrave-dev/SimpMusic) by maxrave-dev
- [RiMusic](https://github.com/fast4x/RiMusic) by fast4x
- [ArchiveTune](https://github.com/rukamori/ArchiveTune) by Rukamori
- [Tryptify](https://github.com/tryptz/Tryptify) by tryptz

Mochy also thanks Monochrome, InnerTubeX, [Kurl](https://github.com/johnshields/kurl) and [Redomi](https://github.com/acszo/Redomi). This app has no code from them: the first two take songs out of Tidal and YouTube, and links to other music apps come from [song.link](https://song.link), as in Redomi.

The Inter typeface is copyright 2016 The Inter Project Authors, under the [SIL Open Font License 1.1](App/Resources/Fonts/OFL.txt). Headphone corrections come from [AutoEq](https://github.com/jaakkopasanen/AutoEq) by Jaakko Pasanen, under the MIT licence. Online music comes from Audius and belongs to the artists who share it there. Listens can be sent to ListenBrainz, if you turn that on with your own token. The demo songs, artists, lyrics and covers are invented.

## Licence

[GPL-3.0](LICENSE), the same as Mochy Music.
