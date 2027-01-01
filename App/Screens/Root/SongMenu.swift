import SwiftUI
import Translation

/// The sheet behind every "more" button and long press. Sources: ui/player/menu/PlayerActionMenu.kt and ui/menu/YouTubeSongMenu.kt.
struct SongMenu: View {
    let target: MenuTarget
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(SearchModel.self) private var search
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page?
    @State private var link: URL?
    /// Whether the artist offers the song as a download. Nil until Audius has answered.
    @State private var offered: Bool?
    @State private var translating = false
    @State private var confirmingDelete = false
    private let prefs = Prefs.shared

    private enum Page: String, Identifiable {
        case playlists, words, offset, sources, devices, sleep, speed, info, details
        var id: String { rawValue }
    }

    private var track: Track { library.track(target.track.id) ?? target.track }

    var body: some View {
        MenuSheet(low: target.fromPlayer && player.isYouTube) {
            MenuHeader(cover: track.cover, title: track.title, detail: line) {
                if !target.fromPlayer { MenuHeart(on: track.liked) { library.toggleLike(track) } }
            }
        } content: {
            if target.fromPlayer { playing } else { listed }
        }
        .task {
            switch track.source {
            case .audius: if let about = try? await Audius.about(song: track.location) { link = about.page; offered = about.download }
            case .youtube: link = URL(string: "https://www.youtube.com/watch?v=\(track.location)")
            case .tube: link = URL(string: "https://music.youtube.com/watch?v=\(track.location)")
            case .monochrome: link = URL(string: "https://tidal.com/browse/track/\(track.location)")
            case .jioSaavn: link = URL(string: "https://www.jiosaavn.com/song/_/\(track.location)")
            case .navidrome, .webModule: link = nil
            case .file: link = ImportedMusic.folder.appending(path: track.location)
            case .demo: break
            }
        }
        .onAppear { if target.choosingPlaylist { page = .playlists } }
        .sheet(item: $page) { sheet($0) }
        .modifier(SystemTranslation(text: words, shown: $translating))
        .confirmationDialog("Delete “\(track.title)”?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                player.forget(track)
                library.delete(track)
                dismiss()
            }
        } message: {
            Text(track.source == .file ? "This also deletes the copy stored in the app. The original in Files stays." : "It is removed from your library and playlists.")
        }
    }

    private var line: String {
        if target.fromPlayer { return track.album.isEmpty ? "by \(track.artist)" : "by \(track.artist) on \(track.album)" }
        return track.duration > 0 ? "\(track.artist) • \(track.duration.clock)" : track.artist
    }

    /// The whole lyrics, without their times.
    private var words: String {
        switch player.lyrics.state {
        case .synced(let lines): lines.map(\.text).joined(separator: "\n")
        case .plain(let text): text
        default: ""
        }
    }

    // MARK: From the player

    @ViewBuilder private var playing: some View {
        lyrics
        cards
        video
        sound
        song
        MenuButton("tune", "Edit player") { leave { router.styles = true } }.padding(.top, 8)
    }

    @ViewBuilder private var lyrics: some View {
        let offset = library.lyricsOffset(for: track.id)
        MenuPair {
            MenuCard("translate", "AI translation", why: "This needs an AI service with a key of its own. Lyrics translation below works without one.")
            MenuCard("edit", "Edit lyrics") { page = .words }
        }
        MenuButton("lyrics", "Lyrics provider") { page = .sources }
        MenuButton("fast_forward", "Lyrics offset", detail: offset == 0 ? nil : "\(Int((offset * 1000).rounded())) ms") { page = .offset }
        MenuButton("translate", "Lyrics translation", why: words.isEmpty ? "This song has no lyrics to translate." : SystemTranslation.missing) { translating = true }
            .padding(.bottom, 8)
    }

    @ViewBuilder private var cards: some View {
        MenuPair {
            MenuCard("radio", "Start radio") { radio() }
            MenuCard("playlist_add", "Add to playlist") { page = .playlists }
        }
        MenuPair {
            keeping
            ShareCard(item: link)
        }
        elsewhere.padding(.bottom, 8)
    }

    /// A page that opens the song in whatever music app the other person has.
    @ViewBuilder private var elsewhere: some View {
        if prefs.on(.shareLinks), let link, let page = URL(string: "https://song.link/" + link.absoluteString) {
            ShareLink(item: page) { MenuRow(icon: "link", title: "Share to streaming apps") }.buttonStyle(PressBounce(scale: 0.97))
        }
    }

    @ViewBuilder private var video: some View {
        let youTube = track.source == .youtube
        MenuButton("fullscreen", "Full video", why: youTube ? "Use the button in the corner of the video to fill the screen." : "This song comes without a video.")
        MenuButton("slow_motion_video", "Wrong video?", why: youTube ? nil : "This song doesn't come from a video.") {
            leave {
                player.expanded = false
                router.tab = .search
                router.paths[.search] = []
                search.text = "\(track.title) \(track.artist)"
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder private var sound: some View {
        VolumeCard()
        MenuButton("cast", "Change device output") { page = .devices }
        TimelineView(.periodic(from: .now, by: 1)) { now in
            MenuButton("sleep_timer", "Sleep timer", detail: player.sleepAt.map { left($0.timeIntervalSince(now.date)) }) { page = .sleep }
        }
        MenuButton("lock_open", "Keep screen on", on: prefs.on(.keepAwake)) { prefs.set(.keepAwake, !Pref.keepAwake.on) }
        MenuButton("lyrics", "Floating lyrics (PiP)", on: FloatingLyrics.shared.isActive || prefs.on(.floatingLyrics), why: FloatingLyrics.shared.isSupported ? nil : "Picture-in-Picture is not supported on this device.") {
            FloatingLyrics.shared.toggle()
            if let problem = FloatingLyrics.shared.lastProblem { router.say(problem) }
            dismiss()
        }
        MenuButton("lock", "Mochy lock screen") {
            leave { router.lockScreen = true }
        }
        MenuButton("speed", "Playback speed and tempo", detail: player.rate == 1 ? nil : "\(player.rate.formatted())×") { page = .speed }
        MenuButton("equalizer", "Equalizer") { leave { player.expanded = false; router.jump(to: .equalizer) } }
            .padding(.bottom, 8)
    }

    @ViewBuilder private var song: some View {
        MenuButton(track.liked ? "favorite" : "heart", track.liked ? "Remove from liked" : "Add to liked") { library.toggleLike(track) }
        keep
        MenuButton("edit", "Edit song info") { page = .info }
        taste
    }

    // MARK: From a list

    @ViewBuilder private var listed: some View {
        MenuPair {
            keeping
            MenuCard("playlist_play", "Play next") { player.playNext(track); done("Playing next") }
        }
        MenuButton("playlist_add", "Add to playlist") { page = .playlists }
        ShareCard(item: link, card: false)
        elsewhere
        if let album = track.albumID, library.albums.contains(where: { $0.id == album }) {
            MenuButton("album", "View album") { go(.album(album)) }
        }
        MenuButton("artist", "View artist") { go(track.artistRoute) }.padding(.bottom, 8)
        MenuButton("radio", "Start radio") { radio() }
        MenuButton("queue_music", "Add to queue") { player.enqueue(track); done("Added to the queue") }.padding(.bottom, 8)
        if let playlist = target.playlist {
            MenuButton("remove", "Remove from this playlist") {
                library.edit(playlist) { $0.trackIDs.removeAll { $0 == track.id } }
                dismiss()
            }
        }
        listedEnd
    }

    @ViewBuilder private var listedEnd: some View {
        keep
        taste
        MenuButton("info", "Details") { page = .details }
        if library.track(track.id) != nil {
            MenuButton("delete", "Delete from library", red: true) { confirmingDelete = true }.padding(.top, 8)
        }
    }

    // MARK: Lines both have

    @ViewBuilder private var keep: some View {
        if [.audius, .youtube, .tube, .monochrome, .jioSaavn, .navidrome, .webModule].contains(track.source) {
            MenuButton(track.saved ? "library_add_check" : "library_add", track.saved ? "Remove from library" : "Add to library") {
                library.change(track) { $0.saved.toggle() }
            }
        }
    }

    @ViewBuilder private var taste: some View {
        let notRec = TasteSignals.shared.isNotRecommended(track)
        let ai = prefs.list(.aiArtists).contains(track.artist), blocked = prefs.list(.blockedArtists).contains(track.artist)
        MenuButton(notRec ? "check" : "remove", notRec ? "Allow recommendations again" : "Don't recommend this song") {
            if notRec {
                TasteSignals.shared.unmarkNotRecommended(track)
                router.say("“\(track.title)” can be recommended again")
            } else {
                TasteSignals.shared.markNotRecommended(track)
                let wasCurrent = player.current?.id == track.id
                router.say("We won't recommend “\(track.title)” again")
                if wasCurrent {
                    dismiss()
                    player.next()
                }
            }
        }
        MenuButton("sparks", ai ? "This isn't AI music" : "This is AI music") {
            prefs.toggle(.aiArtists, track.artist)
            if !ai { prefs.set(.hideAI, true) }
            router.say(ai ? "\(track.artist) can be recommended again" : "We'll keep \(track.artist) out of your recommendations")
        }
        MenuButton("block", blocked ? "Unblock \(track.artist)" : "Block \(track.artist)") {
            prefs.toggle(.blockedArtists, track.artist)
            router.say(blocked ? "\(track.artist) can be recommended again" : "\(track.artist) won't show up in your recommendations")
        }
        .padding(.bottom, 8)
    }

    // MARK: Doing

    @ViewBuilder private var keeping: some View {
        let downloads = Downloads.shared
        if downloads.files[track.id] != nil {
            MenuCard("offline", "Remove download") { downloads.remove(track.id); done("Download removed") }
        } else {
            MenuCard("download", downloads.busy.contains(track.id) ? "Downloading" : "Download", why: noDownload) { startDownload([track], library, router); dismiss() }
        }
    }

    private var noDownload: String? {
        if let never = Downloads.never(track) { return never }
        if Downloads.shared.busy.contains(track.id) { return "This song is downloading." }
        return offered == false ? "The artist doesn't offer this song as a download." : nil
    }

    private func radio() {
        let track = track, library = library, player = player
        Task { await player.startRadio([track], name: track.title, library: library) }
        dismiss()
    }

    private func left(_ seconds: TimeInterval) -> String {
        let s = max(Int(seconds), 0)
        return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s"
    }

    private func done(_ text: String) {
        dismiss()
        router.say(text)
    }

    /// Closes the menu and goes on once it is gone.
    private func leave(_ next: @escaping () -> Void) {
        router.afterMenu = next
        dismiss()
    }

    private func go(_ route: Route) {
        leave { player.expanded = false; router.open(route) }
    }

    @ViewBuilder private func sheet(_ page: Page) -> some View {
        switch page {
        case .playlists: PlaylistPicker(tracks: [track]) { dismiss(); router.say("Added to \($0)") }
        case .words: LyricsEditor(track: track)
        case .offset: LyricsOffset(track: track)
        case .sources: LyricsProviderSheet(track: track)
        case .devices: DevicesSheet()
        case .sleep: SleepSheet()
        case .speed: SpeedSheet()
        case .info: SongInfoEditor(track: track)
        case .details: SongDetails(track: track, open: go)
        }
    }
}

/// iOS translates by itself from 17.4 on, on the phone.
private struct SystemTranslation: ViewModifier {
    let text: String
    @Binding var shown: Bool

    static var missing: String? { if #available(iOS 17.4, *) { nil } else { "Translation needs iOS 17.4 or later." } }

    func body(content: Content) -> some View {
        if #available(iOS 17.4, *) { content.translationPresentation(isPresented: $shown, text: text) } else { content }
    }
}

/// The menu of a whole list. Source: ui/menu/YouTubePlaylistMenu.kt.
struct ListMenu: View {
    let target: ListTarget
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var link: URL?
    @State private var choosing = false
    @State private var renaming = false
    @State private var deleting = false

    /// The list as it is now: a playlist of the user's own, or the copy they made of an online one.
    private var own: Playlist? { target.playlist.flatMap { library.playlist($0) } ?? library.playlists.first { $0.name == target.title && $0.trackIDs == target.tracks.map(\.id) } }

    var body: some View {
        let own = own, tracks = target.tracks
        MenuSheet {
            MenuHeader(cover: target.cover, title: own?.name ?? target.title, detail: tracks.count == 1 ? "1 song" : "\(tracks.count) songs", size: 60) {
                if target.playlist == nil {
                    MenuHeart(on: own != nil) { if let own { library.delete(own) } else { save() } }
                }
            }
        } content: {
            MenuPair {
                MenuCard("shuffle", "Shuffle") { player.shufflePlay(tracks, title: target.title); dismiss() }
                MenuCard("radio", "Start radio") {
                    let library = library, player = player
                    Task { await player.startRadio(tracks, name: target.title, library: library) }
                    dismiss()
                }
            }
            MenuButton("playlist_play", "Play next") { for track in tracks.reversed() { player.playNext(track) }; done("Playing next") }
            MenuButton("queue_music", "Add to queue") { for track in tracks { player.enqueue(track) }; done("Added to the queue") }
            MenuButton("playlist_add", "Add to playlist") { choosing = true }
            if target.playlist == nil {
                MenuButton("content_copy", "Import playlist", why: own == nil ? nil : "This one is already in your playlists.") { save(); done("Saved to your playlists") }
            } else {
                MenuButton("edit", "Edit playlist") { renaming = true }
            }
            MenuButton(own?.pinned == true ? "remove" : "add", own?.pinned == true ? "Unpin from library" : "Pin to library") {
                let list = own ?? save()
                library.edit(list) { $0.pinned.toggle() }
            }
            end
        }
        .task { if let id = target.online { link = await Audius.page(playlist: id) } }
        .sheet(isPresented: $choosing) { PlaylistPicker(tracks: tracks) { dismiss(); router.say("Added to \($0)") } }
        .playlistNameAlert("Edit playlist", isPresented: $renaming, start: own?.name ?? "") { name in if let own { library.edit(own) { $0.name = name } } }
        .confirmationDialog("Delete “\(own?.name ?? "")”?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) {
                router.afterMenu = { if let own { router.close(); library.delete(own) } }
                dismiss()
            }
        } message: { Text("The songs stay in your library.") }
    }

    @ViewBuilder private var end: some View {
        let songs = target.tracks, downloads = Downloads.shared
        if !songs.isEmpty, songs.allSatisfy({ downloads.files[$0.id] != nil }) {
            MenuButton("offline", "Remove download") { songs.forEach { downloads.remove($0.id) }; done("Downloads removed") }
        } else {
            MenuButton("download", "Download", why: songs.contains { Downloads.never($0) == nil } ? nil : songs.first.flatMap(Downloads.never) ?? "This list is empty.") {
                startDownload(songs, library, router)
                dismiss()
            }
        }
        if target.playlist == nil {
            MenuButton("link", "Copy playlist link", why: link == nil ? "There is no link for this one." : nil) {
                UIPasteboard.general.url = link
                router.say("Link copied")
            }
            ShareCard(item: link, card: false)
        } else {
            MenuButton("delete", "Delete playlist", red: true) { deleting = true }.padding(.top, 8)
        }
    }

    @discardableResult private func save() -> Playlist { library.createPlaylist(target.title, tracks: target.tracks) }

    private func done(_ text: String) {
        dismiss()
        router.say(text)
    }
}

struct PlaylistPicker: View {
    let tracks: [Track]
    let added: (String) -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false

    var body: some View {
        MenuSheet {
            Text("Add to playlist").type(20, .bold).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
        } content: {
            MenuButton("add", "New playlist") { naming = true }
            ForEach(library.playlists) { playlist in
                let new = tracks.filter { !playlist.trackIDs.contains($0.id) }
                Button {
                    Haptic.tap()
                    new.forEach { library.add($0, to: playlist) }
                    finish(playlist.name)
                } label: {
                    HStack(spacing: 12) {
                        PlaylistCover(playlist: playlist).frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name).type(14, .semibold, em: -0.02).lineLimit(1)
                            Text(new.isEmpty ? "Already added" : playlist.trackIDs.count == 1 ? "1 song" : "\(playlist.trackIDs.count) songs")
                                .type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer(minLength: 8)
                        if new.isEmpty { Ic("check", 18) }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PressBounce(scale: 0.98))
                .disabled(new.isEmpty)
                .opacity(new.isEmpty ? 0.5 : 1)
            }
        }
        .playlistNameAlert("New playlist", isPresented: $naming) { name in
            library.createPlaylist(name, tracks: tracks)
            finish(name)
        }
    }

    private func finish(_ name: String) {
        dismiss()
        added(name)
    }
}

/// The first song's cover stands for the playlist.
struct PlaylistCover: View {
    let playlist: Playlist
    var large = false
    @Environment(Library.self) private var library

    var body: some View {
        CoverImage(playlist.trackIDs.first.flatMap { library.track($0) }?.cover ?? .generated(playlist.name), large: large)
    }
}

private struct PlaylistNameAlert: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let start: String
    let save: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: $isPresented) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { save(name) }
                }
            }
            .onChange(of: isPresented) { _, shown in if shown { name = start } }
    }
}

extension View {
    func playlistNameAlert(_ title: String, isPresented: Binding<Bool>, start: String = "", save: @escaping (String) -> Void) -> some View {
        modifier(PlaylistNameAlert(title: title, isPresented: isPresented, start: start, save: save))
    }
}
