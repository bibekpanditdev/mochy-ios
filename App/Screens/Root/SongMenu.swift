import SwiftUI

/// The sheet behind every "more" button and long press.
struct SongMenu: View {
    let target: MenuTarget
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var choosingPlaylist = false
    @State private var confirmingDelete = false

    private var track: Track { library.track(target.track.id) ?? target.track }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    group {
                        row("text.line.first.and.arrowtriangle.forward", "Play next") { player.playNext(track); done("Playing next") }
                        row("text.append", "Add to queue") { player.enqueue(track); done("Added to the queue") }
                    }
                    group {
                        row("plus.square.on.square", "Add to playlist") { choosingPlaylist = true }
                        row(track.liked ? "heart.slash" : "heart", track.liked ? "Remove from liked" : "Add to liked") {
                            library.toggleLike(track)
                            dismiss()
                        }
                        if let playlist = target.playlist {
                            row("minus.circle", "Remove from this playlist") {
                                library.edit(playlist) { $0.trackIDs.removeAll { $0 == track.id } }
                                dismiss()
                            }
                        }
                    }
                    group {
                        if let album = track.albumID { row("square.stack", "View album") { go(.album(album)) } }
                        row("music.mic", "View artist") { go(.artist(track.artist)) }
                        if track.source == .youtube, let link = URL(string: "https://www.youtube.com/watch?v=\(track.location)") {
                            ShareLink(item: link) { MenuRow(icon: "square.and.arrow.up", title: "Share") }.buttonStyle(RowPress(corner: 16, spill: 0))
                        }
                    }
                    if target.fromPlayer { playback }
                    if library.track(track.id) != nil {
                        group {
                            row("trash", "Delete from library", role: .destructive) { confirmingDelete = true }
                        }
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.sheet)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $choosingPlaylist) {
                PlaylistPicker(track: track) { dismiss(); router.say("Added to \($0)") }
            }
        }
        // Full height would cover the YouTube video.
        .presentationDetents(target.fromPlayer && player.isYouTube ? [.medium] : [.medium, .large])
        .presentationCornerRadius(32)
        .presentationBackground(Theme.sheet)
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

    private var header: some View {
        HStack(spacing: 14) {
            CoverImage(track.cover).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).type(16, .bold).foregroundStyle(.white).lineLimit(1)
                Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
                    .type(12, .medium, em: -0.02).foregroundStyle(Color(hex: 0xB3B3B3)).lineLimit(1)
            }
            Spacer()
        }
    }

    private var playback: some View {
        group {
            Menu {
                Picker("Speed", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { Text("\($0.formatted())×").tag($0) }
                }
            } label: { MenuRow(icon: "speedometer", title: "Playback speed", detail: "\(player.rate.formatted())×") }
            Menu {
                if player.sleepAt != nil { Button("Turn off") { player.sleep(after: nil) } }
                ForEach([10, 20, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) minutes") { player.sleep(after: minutes) }
                }
            } label: {
                MenuRow(icon: "moon.zzz", title: "Sleep timer", detail: player.sleepAt.map { "Stops at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Off")
            }
        }
    }

    private func group(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
    }

    private func row(_ icon: String, _ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role) { Haptic.tap(); action() } label: { MenuRow(icon: icon, title: title, red: role == .destructive) }
            .buttonStyle(RowPress(corner: 16, spill: 0))
    }

    private func done(_ text: String) {
        dismiss()
        router.say(text)
    }

    private func go(_ route: Route) {
        dismiss()
        player.expanded = false
        router.open(route)
    }
}

struct MenuRow: View {
    let icon: String
    let title: String
    var detail: String?
    var red = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).frame(width: 24)
            Text(title).type(14, .semibold, em: -0.02)
            Spacer()
            if let detail { Text(detail).type(12, .medium, em: -0.02).foregroundStyle(Theme.secondary) }
        }
        .foregroundStyle(red ? Color(hex: 0xFF6B6B) : .white)
        .padding(14)
        .contentShape(Rectangle())
    }
}

struct PlaylistPicker: View {
    let track: Track
    let added: (String) -> Void
    @Environment(Library.self) private var library
    @State private var naming = false

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                Button { naming = true } label: { MenuRow(icon: "plus", title: "New playlist") }
                    .buttonStyle(RowPress(corner: 16, spill: 0))
                ForEach(library.playlists) { playlist in
                    Button {
                        library.add(track, to: playlist)
                        added(playlist.name)
                    } label: {
                        HStack(spacing: 14) {
                            PlaylistCover(playlist: playlist).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 10))
                            Text(playlist.name).type(15, .semibold, em: -0.03)
                            Spacer()
                            if playlist.trackIDs.contains(track.id) { Text("Already added").type(12, .medium, em: -0.02).foregroundStyle(Theme.secondary) }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    .buttonStyle(RowPress(corner: 16, spill: 0))
                    .disabled(playlist.trackIDs.contains(track.id))
                }
            }
            .padding(20)
        }
        .background(Theme.sheet)
        .navigationTitle("Add to playlist")
        .navigationBarTitleDisplayMode(.inline)
        .playlistNameAlert("New playlist", isPresented: $naming) { name in
            library.createPlaylist(name, tracks: [track])
            added(name)
        }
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
