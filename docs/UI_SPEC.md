# Mochy UI spec

What the iOS app has to look and move like, with the file each value came from.

- **Source:** [realidkroo/Mochy-Music](https://github.com/realidkroo/Mochy-Music) v10.6.7, commit `079c5e5`, GPL-3.0.
- **Paths** are relative to `app/src/main/kotlin/com/mochyy/mochymusic/` unless they start with `res/`.
- **Units:** Android dp and sp are written as pt. ζ is the damping ratio, s the stiffness.
- **Status:** read from source only. No screen has been checked on the phone yet. Anything marked *(check on phone)* is a reading of the code that a screenshot should confirm.

## 1. Rules that apply everywhere

| Topic | Value | Source |
|---|---|---|
| Appearance | Dark only: `ForceDarkTheme = true`. There is no light mode to copy. | `ui/theme/Theme.kt` |
| Easing | Every move eases in and out on `bezier(.4,0,.2,1)` and never overshoots, unlike Mochy. Where this file names a spring ζ/s, the app takes `Motion.ease(2π/√s)`, or the shorter time of its motion group | our change |
| Bounce setting | Springs built with a motion group's plain `spring()` get half the bounce: ζ' = 1 − (1 − ζ)·0.5 | `ui/motion/*` |
| Tween setting | Standard-easing tweens run 1.25× longer than written | `ui/motion/*` |
| Reduce Motion | iOS only: replace moves, parallax and the ambient loop with fades | our addition |

### Motion groups (`ui/motion/*`, `ui/utils/MochyMotion.kt`)

| Group | Duration (s) | Curve | Used for |
|---|---|---|---|
| SHEETS | .32 | ease | sheets and overlays; closing never overshoots |
| PLAYER | .40 | ease | player opening and closing |
| PAGES | .30 | ease | page slides; the crossfade is 0.9× as long |
| BARS | .26 | ease | collapsing headers, bars |
| TABS | .26 | ease | pills, page switches, morphs |
| TAPS | .18 | ease | presses, badges |
| FADES | .20 | ease | fades |

## 2. Design tokens

### Colour (`ui/theme/Theme.kt`, `ui/screens/search/SearchDesign.kt`, `ui/component/detail/PlaylistDetail.kt`)

| Token | Value |
|---|---|
| Background, surface | `#000000` |
| Text | white |
| Primary / on primary | `#E0E0E0` / black |
| Primary container | `#333333` |
| Secondary / container | `#B0B0B0` / `#2C2C2C` |
| Surface variant | `#1A1A1A` |
| Default theme colour | `#8E8E8E` |
| Skeleton "bone" | `#D9D9D9` at 22% |
| Gradient fallback | `#595959` → `#0D0D0D` |
| Search field / focused | `#141416` / `#1E1E21` |
| Tile / high tile | `#121214` / `#1C1C1F` |
| Divider | `#232326` |
| Secondary text / placeholder | `#9A9AA0` / `#77777D` |
| Light pill fill / content | white 64% / `#2F2F2F` |
| Chip track / chip / selected | `#161618` / `#232326` / `#3D3D41` |
| Settings card / selected | `#171718` / `#2B2B2F` |
| Profile card | `#131313` |

### Type (`ui/theme/Type.kt`)

Inter, bundled, SIL Open Font License 1.1 (`app/src/main/assets/licenses/ofl-1.1.txt`), so it may be reused with its licence text. Default weight SemiBold, letter spacing −0.05em.

| Style | Size / line |
|---|---|
| Display | 57/64, 45/52, 36/44 |
| Headline | 32/40, 28/36, 24/32 |
| Title | 22/28, 16/24, 14/20 |
| Body | 16/24, 14/20, 12/16 |
| Label | 14/20, 12/16, 11/16 |

### Shape and size (`constants/Dimensions.kt`, `ui/component/ContainerTransform.kt`)

Corner scale 4, 8, 12, 16, 28. Home card corner 25. List thumbnail 48 with corner 6. Grid thumbnail corner 12. Mini player and tab bar 64 high. Player side padding 32.

### Glass chrome (`ui/component/FrostedGlass.kt`, `GlassKit.kt`)

Fill `#131313` at 78% over a blur of radius 48. Inside edge: 2 physical px, white 5%. Shadow: radius 6.3, spread 2, black 12%. Top highlight white 10%. Grain alpha .035.

### Press feedback

- `pressBounce`: scales down with ζ1 s1600, back up with ζ.38 s520.
- `press3D`: tilts 7° and scales to .97 toward the finger, ζ1 s420. The tab bar uses 4° and .985.

### Icons

The tab icons, play, skip, heart and Mochy mark are vector paths in the GPL-3.0 repo (`res/raw/*.svg`, `res/drawable/*.xml`) and are redrawn as SwiftUI shapes. Other icons are Material Symbols on Android; iOS uses SF Symbols instead. The anime artwork and brand logos in `res/drawable-nodpi` are **not** copied, because their reuse rights are unclear.

## 3. Tab bar

`ui/component/AppNavigation.kt`, `ui/component/NavPill.kt`, `ui/screens/Screens.kt`

- Tabs: Home, Search, Library, Settings. Icons only, 22 for the first two and 24 for the last two.
- Glass capsule 64 high, 24 from the sides, 8 from the bottom inset.
- Unlit icons 70% opacity. The lit (filled) icon crossfades in over 200ms.
- Lit pill sits 8 inside the bar with a gap of 4. Its leading edge uses ζ.93 s560 and its trailing edge ζ.95 s270, so it stretches as it travels.
- Touching the pill lifts it (ζ.74 s420): it grows 3 and gets 1.7× brighter. It settles with ζ.88 s260. It can be dragged across tabs, with a haptic tick at each.
- A tapped icon bounces to .85.
- Tapping the current tab pops to its root, then scrolls to the top. Double-tapping Search focuses the field.

## 4. Mini player

`ui/player/MorphingCover.kt`, `ui/component/BottomSheet.kt`

- Same glass, 64 high, 4 above the tab bar.
- Art 48×48, 8 from the edge. Text starts 12 after it. Play and skip have 36pt targets, 8 apart, 12 from the end.
- The art is the full player's cover: it grows with the sheet's progress.
- Swipe up or tap to open. Swipe sideways to change song: commits at 40pt or a 500–600pt/s fling.

## 5. Full player ("Flagship", the default)

`ui/player/BottomSheetPlayer.kt`, `ui/player/flagship/*`

### Layout, top to bottom

1. **Handle** (`PlayerHandle.kt`): 100×5 bar, its centre 10 below the status bar. Bends into a 44×10 chevron while dragged (ζ.82 s420). Opacity .6, fading to .15 after 4s. Target 150×28. Tap closes.
2. **Cover:** edge to edge, top 63% of the height (limits .42 to .74). Scale 1.05 playing. The alternative square card is width − 64, corner 22, scale .94 paused.
3. **Frost** over the cover's lower part: starts at .50H, 70% at .565H, full just below, radius 40. Black shade from 0 to .34, smoothstep .45H to .6H.
4. **Song row:** padding 32. Title 22 bold white, artist 16 white 70%. Format badge 8 after the title. Two 34pt round buttons 7 apart (like, menu): fill white 22%, lit 38%; press .86, ζ.54 s720. The menu chevron turns 180° (ζ.55 s380).
5. **Seek bar**, 16 below (`PlayerProgressSlider.kt`, `SeekBarStyles.kt`): row 28; track 7, growing to 14 while held (ζ.72 s520). Played part white, rest white 34%. Times 12pt white 85%, inset 36; they drop 4 and grow 10% while held. Pulling past an end stretches it up to 26 and springs back (ζ.45 s420).
6. **Transport:** unit = width/1172, clamped to .18–.42. Button centres at .215, .5 and .785 of the width, 76pt targets.
   - Play/pause swap: squash to .5 in 110ms, swap, spring back (ζ.34 s420).
   - Skip triangles travel one step per tap (ζ.6 s320). Disabled opacity .36.
   - Hold previous for 0.5× and next for 2×, with a badge (13 bold black on white 92%).
7. **Card deck** (`PlayerBottomCardStack.kt`): see below.

### Card deck

- Two stacked cards at the bottom, Lyrics and Queue. Front card 46 high, corner 24; the back card peeks 7 above it, scaled .94, inset 10. Both run off the bottom of the screen.
- Front: fill white 2.5%, border 1.15 white 8%. Back: fill 1.2%, border 4%.
- Swipe up flips the deck: travel 70, commits at 35% or 1.8 progress/s; ζ.78 s340; tick haptic.
- Tap opens the front card's page. The card grows into the page.
- Lyrics card: the current line, inset 18. Queue card: next song with 28pt art, corner 8.4, inset 14.

### Ambient background (`AmbientBackdrop.kt`)

A 4×4 grid of colours taken from the cover, drifting on a 100s loop at 30fps and quarter resolution. Formula, with p the point relative to the centre and t the loop phase:

- rotate by `.32·sin(t) + .12·sin(3t+1.1)`, scale by `1 + .07·sin(2t+.6)`
- warp by `.06·(sin(4.5y+2t), cos(4x−3t)) + .035·(sin(7(x+y)−4t), cos(6(x−y)+5t))`
- blend grid colours with weights `exp(−1.25·d²)`, then darken by `1 − .16·smoothstep(.6, 1, y)`

### Opening and closing

Sheet springs ζ.90 s320 and ζ1 s420. The Lyrics and Queue pages open with ζ.92 s230 and close with ζ.98 s260 (`PlayerPageTransition.kt`). While a page opens, the player behind dims by up to 22%. Page rows rise from 120 lower, plus 26 for each further row, and fade in between 14% and 69% of the move.

## 6. Home

`ui/screens/HomeScreen.kt`, `ui/component/HomeCards.kt`, `HeroCarousel.kt`, `RevealOnAppear.kt`

- Content inset 36, card spacing 15, 34 between sections.
- **Top bar:** Mochy mark 31×34 at the left, 14 below the status bar; 36 round avatar at the right. Row 44.
- **Hero:** 60% of the screen height, edge to edge. Advances every 5.5s; the slide takes 1150ms with bezier(.32,0,.15,1). Dimmed 36% with top and bottom scrims.
  - Text is bottom left, 64 from the bottom: label (white 69%), title 24/28 bold up to 2 lines, then 11 below a 33pt pill (white 64%, content `#2F2F2F`). The pill resizes with ζ.75 s520. Page dots below.
- **Speed dial card** (`SpeedDialHero.kt`): the second card. A wall of covers, 44% of the width each, 5% apart, tilted −17°, over a blurred cover. "Summon / speed dial", 36 bold, and a "Summon" pill.
  - Its sheet (`SpeedDialSheet.kt`): avatar 52, "Name's / Speed Dial", nine tiles a page with corner 12 in a card with corner 26. "Random" hops nine times, 45 ms plus 20 ms more each time, and plays the pick.
- **Random plays card** (`HeroCarousel.kt`): the third card. A vertical reel of ten covers, 221 in the middle and 187 beside it, 207 apart, tilted up to 50°. A coral pointer knocks back 9° for each cover that passes. A roll takes 3.5 to 9 s with bezier(.15,.45,.2,1). The colours come from the two nearest covers.
- **Account popup:** the avatar opens it. 251 wide, corner 32, avatar 68, name 20 bold, a "Mochy page" pill, then rows 46 high.
- **Edit home** (`EditHomeSheet.kt`): a sheet with a row per section, corner 18, 8 apart, icon in a 36 circle, minus and drag handle at the right. Swipe left to remove (red `#D9383A`), removed ones under "Add back" (green `#2E9E5B`), Reset when changed.
- **Section title:** 16/19 bold, −.06em, white 69%, with an 18pt chevron at 55%.
- **Cover card:** 137 wide, corner 25, circular for artists. 8 below: title 14/17 semibold 92%, subtitle 12/15 medium 50%.
- **Track grid:** 3 rows, scrolling sideways with snapping, columns 39 apart. Row 54 high, cover 54 with corner 14, title 15, 24pt more button (white 14%). Ranked rows add a 37pt-wide number, 22 bold.
- **Video card:** aspect 314:247.
- **Section order:** Recently played, Pinned, Most played, Recommendations, community, History, Live shows, Artists, Your playlists, Don't forget these songs, Music videos, All-time hits, Discover.
- **Reveal:** skeletons fade out in 280ms, then content fades in over 520ms with bezier(.2,0,0,1), sliding up 20. Items follow 60ms apart, for the first 6.

## 7. Search

`ui/screens/search/SearchDesign.kt`, `SearchScreen.kt`, `OnlineSearchResult.kt`

- Side padding 24. Title "Search" 34 bold in a 62pt block, 18 below the status bar; the avatar is at the right.
- **Field:** capsule 48 high, `#141416`, `#1E1E21` when focused (220ms). Padding 16, text 15.
- **Collapsing header** (Search, Library and Settings): past 24pt of scroll the title fades (gone at 62%), shrinks to 82% and moves up, and the field takes its place beside the avatar. It comes back below 6pt. BARS spring. A glass fade sits behind.
- **Browse tiles:** 76 high, corner 14, two columns 10 apart. Horizontal gradient of the mood tint, 55% to 16%, over `#121214`. Title 15/17 semibold at 14; two fanned covers, −24° at 44pt and −6° at 48pt, at the right.
- **Section header:** 1pt rule, 18 gap, 22 bold, 16 gap.
- **While typing**, sections in order: from your library, top matches, suggestions, top result.
- **Results:** top result card, songs, artists, albums, playlists. Rows: card with corner 18, 48pt art, padding 12/10.
- **Empty field:** search history with remove buttons (48pt art, corner 8).

## 8. Library

`ui/screens/library/LibraryDesign.kt`, `LibraryHomeScreen.kt`, `LibraryTabs.kt`

- Title "Library" with the Search header. The field filters the library.
- **Tabs:** All, Local, Offline, History, Genres, Imported. Pills in a track (padding 3, gap 4), 13 semibold, minimum height 28.
- **All tab, in order:** pinned grid (3 wide, corner 18, art only), category cards two across, then wide cards.
  - Category card: 78 high, corner 16, `#121214`; label 15 bold, count 34/36 bold `#9A9AA0`; two fanned covers tucked into the bottom-right corner, 46pt, rotated −9° and 7°, the back one at 55%.
  - Wide card: 104 high, corner 18, 60pt covers. Used for Liked and Recently added.
- **Lists** (songs, albums, artists, playlists): the Home track row with a 54pt cover, grouped under 22 bold letter headers.
- **Empty states:** "Nothing to show" centred, 14 medium `#9A9AA0`.

In the iOS app **Offline** holds your own files and the songs downloaded from Audius.

## 9. Playlist, album and artist

`ui/component/detail/PlaylistDetail.kt` holds the pages in use. `PlaylistScreenHeader.kt`, `DetailActionRow.kt`, `DetailTrackRow.kt` and `DetailCollapsingTopBar.kt` are referenced nowhere else in the UI folder, so they are ignored.

### Playlist and album

- Page colour comes from the cover. The cover is edge to edge at 60% of the screen height, with a black 34% fade over its top 24%, melting into the page colour from 56% to 100%.
- It moves up at 80% of scroll speed and softens as it leaves.
- **Header text**, inset 36, bottom left: title 24/28 bold −.06em, creators 15 bold with 16pt avatars overlapping at 11, stats 11 semibold white 62%.
- **Buttons**, 16 below: 33pt play pill (icon 15, label 16 bold, white 64%), then round 33pt shuffle (spins 360° in 520ms), search and save.
- **Track row:** 39pt cover, corner 9, padding 9. Title 14/17 semibold white 94%, subtitle 11.5/14 medium 55%. More button 36. A press lights a pill across the row.
- **Collapsed bar:** the 30pt back circle grows into a 99×47 pill holding a small cover.
- **End of list:** a till-receipt line in monospace type, with the song count and total time.

### Artist (`ui/screens/artist/ArtistScreen.kt`, `ArtistDesign.kt`)

- Banner with frosted edges. Avatar 96 round, then name 36/40 bold, stats, and play and like pills.
- Latest release card: 98 high, corner 22, white 8% with a 13% border.
- Then: top songs (Home track grid), albums, singles and EPs, videos, featured on, similar artists, in your library, about.

## 10. Lyrics

`ui/player/LyricsScreen.kt`, `LyricsGlowLine.kt`, `LyricsInterludeDots.kt`, `LyricsStagger.kt`

- Header: the cover shrinks to 60×60 at x 36, 28 below the status bar, corner 12, with title and artist beside it.
- Lines 32/40 bold, padding 44.

| Line | Opacity | Scale |
|---|---|---|
| Current (extra bold) | 100% | 1.06 |
| Next | 50% | .98 |
| Sung | 24% | .93 |
| Others | 38% | .95 |

- Lines blur with distance from the current one: 0, 5, then 12 px.
- The list recentres over 950ms with bezier(.5,.45,0,1). Each row starts 55ms after the one above, for up to 9 rows.
- The current line sits near the top. The list fades out over its top 10% and its last 38%.
- After 3.5s without a touch the controls hide, and a scrolled list returns to the current line. Tap a line to seek.
- Gaps of 4s or more show three 12pt dots, 7 apart, that fill and bob 1.8pt on a 2.6s cycle.
- Lyrics with no timing show every line at full strength.

## 11. Queue

`ui/player/QueueScreen.kt`

- Same header as Lyrics, with a like button at the right.
- Sections: History (dimmed 60%, with a Clear pill), Now playing, Next in queue, Continue playing ("From …"), Autoplay.
- Section title 17/22 bold; subtitle 13/17 white 60%.
- Row 60 high: 44pt art, corner 8; title 15/19 semibold, artist 13/17 at 60%. Now playing has a white 7% highlight, corner 14, and moving bars over its art.
- Drag handle: three bars, 22pt, in a 44pt target, on songs still to come. A lifted row is scaled 1.02 with white 12%.
- Swipe one way to remove, the other to play next.
- The list fades over its top 18 and bottom 96. Scrolling down 24pt hides the controls.

Autoplay suggests songs from a streaming catalogue, so iOS leaves it out.

## 12. Settings

`ui/screens/settings/ProfileScreen.kt`, `SettingsGridView.kt`, `ui/component/SettingsGroup.kt`

- **Tab page:** a dark header (`#0A0A0A`, dot grid) with a tilting profile card (corner 22) and a giant "MOCHY" sliding up the right edge. Below, a sheet with corner 32: section headings 20 bold `#D6D6D6`, then tiles 114 high on `#131313` with a 24pt icon and 16 semibold label, then version, developer and social cards.
- **Settings page:** a two-column grid of cards 108 high, corner 20, `#171718`, 10 apart, inset 20: 19pt icon, title 14.5 semibold.
- **Sub-pages:** rows on `#141416` cards, corner 20 or 28. Row padding 20/14, a 32pt round icon badge `#E5E5EA` with a 16pt dark icon, title 16, description below.

The profile card on Android is tied to a Mochy account and a monthly recap. iOS keeps the look with a local name only.

## 13. Menus and sheets

`ui/component/PopupSheet.kt`, `ui/menu/SongMenu.kt`, `ui/player/menu/PlayerActionMenu.kt`

- Sheets rise with the SHEETS spring, up to 86% of the height. The page behind scales down 8% and dims 50%. Closes at 35% of a drag or 1200pt/s.
- **Song menu:** header with 52pt art (corner 12), title 16 and artist 12 `#B3B3B3`; then rows with padding 14/14, corner 16, text 14.
- Items kept on iOS: play next, add to queue, add to playlist, like, view album, view artist, share, remove from playlist. The player's menu adds sleep timer and playback speed.

## 14. States

- **Loading:** bone shapes the size of the real content.
- **Empty:** centred 64pt icon, 12 gap, body text (`ui/component/EmptyPlaceholder.kt`).
- **Error:** message with a Retry button.

## 15. Left out on purpose

Mochy has around 270,000 lines of UI code. These are outside the request: other player and home styles, theme editor, Audio Lab, modules, TV and tablet layouts, video mode, listening rooms, recap stories, account sign-in, downloads and stream extraction.

## 16. To confirm on the phone

- Edge-to-edge cover against the square card, and exactly where the frost begins
- Where the current lyric line sits
- Fanned cover positions on the Library cards
- Settings tab header
- Tab bar brightness over bright artwork

## 17. Measured on the phone

Android 15, Mochy 10.6.7, 1080×2400 at 440 dpi (393×873 dp), system font scale 1.1. Where this section and the ones above disagree, this one is right.

Android enlarges small text more than headings. Measured against the full tour by fitting rendered Inter to its frames: text up to 14 sp is shown 8 % larger than the source says, falling to 0 % at 24 sp. Letters stand −0.05em apart wherever the source sets nothing else. The app does the same in `Theme.swift` (`MochyType`), so sizes in the code are Mochy's own.

- **Mini player:** 24 from both sides, 64 high, corner 20 (not a capsule), cover corner 9. Title and artist are both near white.
- **Home banner:** no page dots. Labels seen: "On repeat", "From your playlists", "Gacha here!".
- **Playlist:** play pill 94×33, then round 33pt buttons 4 apart: shuffle, search, save. Below them a sort menu, "custom order", 13 semibold. Row covers have corner 5. The second line is "artist • length". Back and more sit in dark 30pt circles.
- **Artist:** bare back chevron, avatar at the top right, page tinted by the cover, heart button beside Play. Without an artist photo there is no round avatar above the name.
- **Search results:**
  - The field gets a back arrow and stays under the title.
  - Filter chips below it: 34 high, 8 apart, padding 16, 15 medium. The selected one is white with black text, the others `#141416`.
  - Top result card: 345×200, corner 16, padding 16, blurred cover as background. Cover 108 with corner 8, title 18 bold, 46pt white play button at the bottom right.
  - Rows: cover 46 with corner 6, "artist • length" below the title, 1pt rules between rows.

## 18. From the screen recording

A 2:39 walk through Mochy 10.6.7, kept on the PC only. The numbers come from the source files named here and were checked against its frames.

### Poster player (`AlternatePlayerStyles.kt`, `CoverRing.kt`, `TurntableControls.kt`)

- **Disc:** centre 0.13 × width, 0.06 × width; radius 1.14 × width. The cover fills a box 1.22 × width high and is cropped to the circle. Rim shade: clear at 82 % of the radius, black 28 % at the edge.
- **Seek bar:** on the rim. At rest: 15 inside it, 3 thick, 30 % ink. Touched: 22 outside, 7 thick, full ink, times at both ends, 12 semibold, turned along the rim. Out: spring 0.7 / 340. Back: spring 0.9 / 170, 3 s after a song starts, 1.4 s after a touch.
- **Sound bars:** one every 21 of rim, 5 thick, 4 to 50 long, white 55 %, 13 outside the rim (47 while the seek bar is out). They rise with a 45 ms time constant and fall with 170 ms. Off in a fresh Mochy, on in the recording.
- **Words:** left 28, right 97, top 1.24 × width + 60. Base size 0.12 × width (34 to 56), shrunk by 12 % steps until the line fits. The shortest word of three letters or more is 1.55 × as large and grows while it is sung. Words come in 420 ms early, 65 ms apart, each over 560 ms, blurred and from below. They leave over 460 ms, 40 ms apart. Unsung words 32 %. Two lines stack when they overlap.
- **Credits:** artist 0.034 × width semibold, title 0.05 × width bold, both soft white. Without synced lyrics the title takes the place of the words.
- **Pills:** 59 × 42, 11 apart, white 8 %, right 22, bottom 36. Like, back, play, forward.
- **Menu:** 43 pt chevron, top right, 16 below the status bar. Rows 49 pt circles, 10 apart, labels 13 semibold on their left, black 72 % behind. Lyrics, Queue, Shuffle, Repeat, Other menu, Rotate, Edit player.

### Timeline and Lyrics players (`AlternatePlayerStyles.kt`, `StyleKit.kt`)

- **Split:** two flat tones of the cover meet at a line that moves down with the song. Hue of the cover, HSL saturation 42 % of it (0.06 to 0.24), lightness 0.45 above and 0.30 below. White 8 % fading down from the top, black 18 % under the line over 18 % of the height, the line 1.5 high in white 10 %.
- **Times:** 0.185 × width bold (56 to 96), 24 from the left. The played time stands on the line, the length hangs under it at 78 %. Ink `#F1ECEC`.
- **Timeline:** cover 0.15 × width (50 to 72), corner 26 % of it, at 22 / 20 below the status bar. Title 0.04 × width bold and artist 0.034 × width medium beside it.
- **Lyrics:** the words in the top 30 %, base size 0.118 × width (34 to 58). Without synced lyrics the title at 55 % and a small note.
- **Buttons:** three circles 0.078 × width (28 to 40), 8 apart, white 22 %, centred at the bottom. Double tap plays or pauses.

### Lyrics and queue pages

- No buttons beside the title on the lyrics. The queue has the heart there.
- Round 34 pt buttons in a column, 7 apart, right 32, just above the seek bar. Lyrics: menu, heart. Queue: menu, shuffle, endless play.
- Seek bar at 0.708 × height. The card at the bottom stays and leads to the other page.
- Lyric lines start 36 from the left. Words light up from left to right.
- Queue headers: "Now Playing", "Continue Playing", "Queue from …".

### Library and settings

- Tabs: All, Local, Offline, History, Genres, Imported.
- Songs, Playlists, Albums and Artists 78 high, then Recently added and Liked across the full width, 104 high, all with a count.
- History is grouped by day. Genres is a list with 54 pt covers and "n songs".
- Settings tab: 170-high ID card with an 82 pt avatar and the word MOCHY down its right side. Below it "What you want to do?" and "mochy stuff".

## 19. From the full tour

A 5:49 recording of a first start and every page of Settings, kept on the PC only. Sources are under `ui/`.

| Page | What it looks like | Source |
| --- | --- | --- |
| Page change | A tapped card or tile grows into its page. Going back shrinks it again. | `component/ContainerTransform.kt` |
| Welcome | Nine sheets on `#1C1C1C`, corner 32: hello, terms, two questions, import, profile with an ID card, style packs, permissions. Then three lessons on a drawn phone: hold the cover, the four gestures, the menu. A note says what to do for 2 seconds, then the view slides to the part that matters. The arrow opens once the lesson is done. | `screens/setup/onboarding/` |
| Mochy tab | ID card on dots. Pulled down it turns over and can be scratched. The bar then reads "Hello again, name!". | `screens/settings/ProfileScreen.kt` |
| Settings | Mark, title 34, search field 48. Folds into a search field beside the picture. Tiles or a list, chosen at the end. | `screens/settings/MochySettingsScreen.kt`, `SettingsGridView.kt` |
| Every page below | Round back button 40 at 20, title 32 that shrinks to 18 beside it, search field 52 that folds into a round button. | `component/SubSettingsScaffold.kt` |
| Audio Lab | See below. Equalizer with a draggable curve, Audio FX cards, Transition with its two curves, Audio Pass as a chain of boxes. | `screens/audiolab/`, `screens/equalizer/` |
| Customize | Cards with a live preview each: icons, font, corners, player, playlist and home styles, blur, animation, lyrics, gestures. | `screens/gesture/GestureScreen.kt` and its neighbours |
| App Manager | A map of boxes and lines to drag and zoom. A box switches its part of the app off. | `screens/settings/appmanager/` |
| Listening stats | Ruler of months, then cards that open. | `screens/recap/StatsScreen.kt`, `StatsRuler.kt`, `StatsCharts.kt` |
| Styles picker | The player shrinks to a card in a row of styles, with the name above and "Use" below. | `player/studio/PlayerSelector.kt` |

### Audio Lab (`ui/screens/audiolab/`, `ui/screens/settings/CrossmixSettingsScreen.kt`)

- **Page:** two-line title on dots, 46 per line (Audio FX: 40 and 84, the first line grey). The content slides over it on a black sheet with corner 40 and 24 side margins, while the title sinks back and blurs. Card 1C1C1E, corner 26, padding 14. Picture window 0E0E10, height 132.
- **Hub:** two cards 128 high (title 30 bold) and two rows 60 high (title 18 bold). Status in a fixed-width font, 10, with a 7 dot that is 8BE07A when on.
- **Equalizer:** Graph, Bands or AutoEQ. Nodes in ten colours, dragged by finger, a second finger changes the width. A double tap adds one. Low shelf, peak and high shelf, gain ±12 dB, 20 Hz to 20 kHz. Automatic preamp leaves room for the loudest band.
- **AutoEQ:** the index of the AutoEq project (8,850 measurements), a search, up to 32 filters, limit in Hz, bass and tilt.
- **Audio FX:** 3D Sims, Sound Mixer, Reverb (8 rooms), 8D, Loudness and normalization, Spatial audio (Crossfeed or Speakers), Mono, Atmos, Playback speed, Exponential volume. A card opens in 0.3 s.
- **Transition:** three cards 136 high. The chosen one grows to the full width below, spring 0.86/360, picture 156 high. Length 1 to 20 s. The fade picture is 150 high, its effect is F26B6B, moved by (7, -10).
- **Pictures:** they follow the loudness of the song that plays, and stand still when switched off, off the screen or with Reduce Motion.
