# Put the app on your iPhone

You need a Windows PC or a Mac, a USB cable and an Apple ID. A free Apple ID works.

**With a free Apple ID the app stops opening after 7 days.** Install it again, or let Sideloadly or AltStore refresh it, before then. Refreshing keeps your music and playlists. Deleting the app removes them.

## 1. Get the IPA

1. Open the repository on GitHub and go to **Actions**.
2. Open the newest green run of **iOS**.
3. Under **Artifacts**, download **MochyIOS-unsigned** and unzip it. You get `MochyIOS-unsigned.ipa`.

## 2. Install it

Pick one tool. On Windows they need different versions of iTunes, so don't set up both.

### Sideloadly

1. On Windows, install iTunes and iCloud **from Apple's website**. Sideloadly does not work with the Microsoft Store versions.
2. Install [Sideloadly](https://sideloadly.io).
3. Connect the iPhone, unlock it and tap **Trust**.
4. Drag the IPA into Sideloadly, enter your Apple ID and press **Start**. You sign in yourself. Nobody else needs your password.
   The app has a small second part that draws the lyrics on the Dynamic Island. If Sideloadly or AltStore offers to remove app extensions, say no. That part counts as one more of the 10 app IDs a free Apple ID may use in 7 days.

### AltStore

1. On Windows, install iTunes **from the Microsoft Store**.
2. Follow [AltStore's guide](https://faq.altstore.io) to install AltServer and AltStore.
3. Send the IPA to the iPhone, for example with iCloud Drive.
4. In AltStore, open **My Apps**, tap **+** and choose the IPA.

## 3. Allow it on the iPhone

1. Go to **Settings > General > VPN & Device Management**, tap your Apple ID and tap **Trust**.
2. Go to **Settings > Privacy & Security > Developer Mode**, turn it on and restart when asked.

## 4. First run

- **Online music:** Search finds songs from YouTube Music and Audius straight away, and Home has songs from Audius. Nothing to set up.
- **Your own music:** open **Library > Local** and choose files or a whole folder. MP3, AAC, ALAC, FLAC, WAV and AIFF should work. DRM-protected files don't.
- **YouTube:** if its songs stop working one day, open the **Mochy tab > Open settings > Sources > YouTube** and switch **InnerTubeX** off. Then the app uses YouTube's official search, which needs your own free key, and its own player, which has to stay on screen.

- **A playlist from Spotify, YouTube Music, Apple Music or Tidal:** save it as a .csv file, for example with TuneMyMusic, then open **Library > Imported**. Songs that neither YouTube Music nor Audius has stay out, and the app says how many.
- **An update:** drag the new IPA into Sideloadly and press **Start** again. It goes over the old app and keeps your music, playlists and settings.

## If something goes wrong

| Problem | Fix |
|---|---|
| "Unable to verify app" or the app won't open | Do step 3 again. After 7 days, install the app again. |
| "Maximum number of apps" | A free Apple ID allows three sideloaded apps at a time. Remove one. |
| The iPhone doesn't show up | Unlock it, tap **Trust**, and check that iTunes sees it. |
