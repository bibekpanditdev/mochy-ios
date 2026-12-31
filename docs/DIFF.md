# Differences from Mochy 10.6.7

Reference: four screenshots and a screen recording of Mochy on an Android phone. They show a personal library, so they are not in this repository.

## Left out on purpose

| In Mochy | Here |
| --- | --- |
| Audio Lab: equalizer, effects, transitions | Not built. The brief is the player, home, search, library, lyrics, queue and settings. |
| App Manager, Module Manager, Module Store, device integration | Not built. |
| Streaming order, downloads, Offline tab | Not built. This app does not stream or download from YouTube. |
| Discord, Last.fm and other accounts | Not built. |
| Turntable, Bedside, iPod and Full video player styles | Poster, Flagship, Timeline and Lyrics only. |
| Rotate and Edit player in the player menu | Not built. The style is chosen in Settings. |
| Socials in the account popup | The popup has Settings and About there instead. |

## Differences inside the screens that exist

| Screen | Difference |
| --- | --- |
| Poster and lyrics | LRCLIB times lines, not words. The words light up at an estimated pace. |
| Poster | Words light up as a whole from left to right. Mochy moves single letters. |
| Timeline and Lyrics | Upright only. The menu also has the queue, which these styles leave out in Mochy. |
| Poster, Timeline, Lyrics | YouTube songs use Flagship, because the video needs a clear rectangle. |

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
