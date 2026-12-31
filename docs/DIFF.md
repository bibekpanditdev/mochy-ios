# Differences from Mochy 10.6.7

Reference: four screenshots and a screen recording of Mochy on an Android phone. They show a personal library, so they are not in this repository.

## Left out on purpose

These show dimmed, with the reason, where Mochy has them.

| In Mochy | Here |
| --- | --- |
| Downloads | Not built. Songs you import from Files are on the iPhone already and fill the Offline tab. |
| Signing in to Spotify, Apple Music, Tidal, Discord, Last.fm | Not built. A playlist comes in as a .csv file, and listens can go to ListenBrainz. |
| 3D Sims, Sound Mixer, CrossMix, Audio Pass's USB modes | Drawn, dimmed. They need Mochy's own sound engine or Android's USB access. The first choice under Transition is Auto Crossfade, not CrossMix. |
| Animated covers, music videos with their own sound | Not possible without taking them out of YouTube or Spotify. |
| Floating lyrics, own lock screen, transparent icons, app language | An iPhone app can't draw over other apps or replace the lock screen. The app is in English. |
| Modules from others, scripts | iPhone apps may not run code from outside. Audius, YouTube, five lyrics services and ListenBrainz are built in as modules. |
| Translated lyrics | The iPhone's own translation opens from the song menu. |

## Differences inside the screens that exist

| Screen | Difference |
| --- | --- |
| Home, Search | Rows, moods and genres come from Audius, so they differ from YouTube Music's. |
| Poster and lyrics | Words light up when they are sung if the service timed them. With line times only, at an estimated pace. |
| Lyrics | Five services instead of ten: those Mochy's README names, without SimpMusic's, which only answers SimpMusic's own app. |
| Lyrics | Backing vocals and translations that come with the timed lyrics are left out. |
| Poster | Words light up as a whole from left to right. Mochy moves single letters. |
| Lyrics | Style 1 lifts the words but doesn't swell held notes. That needs iOS 18. |
| Player | YouTube songs use Flagship or Full video, because the video needs a clear rectangle. |
| Styles | "Edit" opens the Now playing settings. Mochy has an editor to drag the parts around. |
| Local tab | A list of songs. Mochy shows the phone's folders, which an iPhone app can't read. |
| App Manager | Boxes can be moved, but cables can't be pulled to another socket. |
| Pages of Settings | A page opened from a tile grows out of it. The others slide in the way every iPhone page does. |
| AutoEQ | No strip of letters beside the list. The search finds a model faster. |

## Rounds

Each round puts simulator screenshots (iPhone 16 Pro, iOS 18.5) next to frames of the recording at the same scale, measures the gaps, and checks the numbers in Mochy's source.

### Round 1

| Screen | Difference | Source | Fixed |
| --- | --- | --- | --- |
| Player | Background a third too bright. Mochy maps each cover colour to lightness 0.1 + 0.42 × L with stronger saturation. | `AmbientColors.kt` | Yes |
| Player | The dots in a break were 12 points, Mochy's Poster shows them at 19. | Recording | Yes |
| Lyrics | Lines 20 apart instead of 32. | `LyricsGlowLine.kt` | Yes |
| Lyrics | Waiting lines were plain white. Mochy sets them in soft light, so they take the background's colour. | `LyricsSoftLight.kt` | Yes, with one tint for the page |
| Lyrics | Far lines too blurred. | `LyricsGlowLine.kt` | Yes |
| Lyrics, queue | Card at the bottom reached the screen edges. It sits 26 from both. | `BottomSheetPlayer.kt` | Yes |
| Lyrics, queue | Poster's pages have a smaller, tighter button row than Flagship. | `PlayerControls.kt` | Yes |
| Home | First row 30 too low, titles 4 too far from their covers. | `HomeScreen.kt`, `HomeCards.kt` | Yes |
| Home | Mochy's mark lay over the songs while scrolling. In Mochy it turns into the word Home, on glass. | `HomeScreen.kt` | Yes |
| Home | "Recently Played" has a chevron and opens a page with all of them. | `HomeScreen.kt` | Yes |
| Search | Field had a magnifier. Mochy has none, and a back arrow while a search is on. | `SearchScreen.kt` | Yes |
| Search | Rule under "Genres" missing, content 12 too high. | `SearchDesign.kt` | Yes |
| Search | "Hip-Hop/Rap" ran under the pictures. | | Yes |
| Library | Chips had no background of their own, numbers 5 too high. | `LibraryTabs.kt` | Yes |
| Playlist | Rows 62 high instead of 57. | Screenshot | Yes |

### Round 2

| Screen | Difference | Fixed |
| --- | --- | --- |
| Album, playlist | The blurred cover showed as a coloured band under the first song while scrolling. | Yes |
| Songs, albums, artists | Rows ran into the clock and the back button while scrolling. | Yes |
| YouTube songs | Covers had YouTube's black bars, which also darkened the colours taken from them. | Yes |
| YouTube songs | The error blamed the video's owner even when YouTube asks for a sign-in. | Yes |
| Account popup | Edit home had a grid icon. Mochy has a pencil. | Yes |

### Round 3

| Screen | Difference | Source | Fixed |
| --- | --- | --- | --- |
| Lyrics | After a break the current line stood 40 too high, and it moved with the length of the line before. | `LyricsInterludeDots.kt` | Yes |
| Lyrics, queue | The card at the bottom showed its line in plain white and cut long lines off. In Mochy the words light up and the line slides along. | `MiniLyricsTicker.kt` | Yes |
| Search | "Hip-Hop/Rap" still ran under the pictures after round 1. | | Yes, it breaks after the slash |
