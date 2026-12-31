import SwiftUI
import UniformTypeIdentifiers

/// Bringing music in: files, playlists of other apps, and a backup. Source: ImportProvidersScreen.kt, ImportProgressScreen.kt.
struct ImportsView: View {
    @Environment(Router.self) private var router
    @Environment(Library.self) private var library
    @State private var file: MusicFile?
    @State private var tidalSheet = false
    private let job = PlaylistImport.shared

    var body: some View {
        SettingsPage(title: "Import music") { _ in
            if job.total > 0 { progress.padding(.bottom, 26) }
            RowGroup(section: RowSection(title: "Direct accounts", rows: [
                .link("YouTube Music", "play", "Sign in to import Liked Music & playlists directly") { router.sheet = .youTubeAccount },
                .link("Spotify", "music_note", "Sign in to import Spotify playlists & liked songs without CSV") { router.sheet = .spotify },
                .link("Apple Music", "music_note", "Sign in to import Apple Music playlists & library songs") { router.sheet = .appleMusic },
                .link("TIDAL", "sync", "Sign in to TIDAL to import Favorites & playlists (matched to Monochrome FLAC first)") { tidalSheet = true },
                .link("Navidrome", "network_node", "Import playlists & starred songs from your Navidrome / OpenSubsonic server") { router.sheet = .navidrome },
            ]))
            RowGroup(section: RowSection(title: "From a file", rows: [
                .link("Import songs", "folder", "Audio files from the Files app. They play offline") { router.importing = true },
                .link("Import from .csv", "sync", "Playlists from TuneMyMusic, Exportify or Soundiiz") { file = .csv(from: MusicService.other.name) },
                .link("Mochy backup", "backup", "Likes, playlists, stats and settings from another phone") { file = .backup },
            ]))
            RowGroup(section: RowSection(title: "Other services", rows: MusicService.all.map { service in
                .link(service.name, service.icon, service.detail) { file = .service(service.name) }
            }))
            Text("Imported songs are looked up on Monochrome FLAC (when ready), YouTube Music, JioSaavn, Navidrome, and Audius. Songs none of them has are listed as not found.")
                .type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 6)
        }
        .readsMusicFile($file)
        .sheet(isPresented: $tidalSheet) { TidalImportSheet() }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(job.running ? "Importing" : job.stopped ? "Stopped" : "Done").type(17, .bold, em: -0.03)
                Spacer()
                Text("\(job.done) of \(job.total) songs").type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6))
            }
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.15)).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: geo.size.width * CGFloat(job.done) / CGFloat(max(job.total, 1))) }
            }
            .frame(height: 6).accessibilityHidden(true)
            line("Found", "\(job.found)")
            if !job.lists.isEmpty { line("New playlists", "\(job.lists.count)") }
            line("Not found", "\(job.missing.count)")
            if job.running { WideButton(title: "Stop import", dark: true, red: true) { job.stop() } }
            else if !job.missing.isEmpty {
                WideButton(title: "Copy songs not found", dark: true) { UIPasteboard.general.string = job.missing.joined(separator: "\n"); router.say("Copied \(job.missing.count) songs") }
            }
        }
        .foregroundStyle(.white).padding(18).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 24)).animation(Motion.fade, value: job.done)
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack { Text(name); Spacer(); Text(value).foregroundStyle(.white.opacity(0.6)) }.type(14, .medium, em: -0.02)
    }
}

/// What the user wants to bring in.
enum MusicFile: Equatable {
    /// From an app: first a word on how to get the file.
    case service(String)
    case csv(from: String)
    case backup
}

/// Picks a playlist .csv or a backup and starts bringing it in.
private struct ReadsMusicFile: ViewModifier {
    @Binding var file: MusicFile?
    let done: () -> Void
    @Environment(Router.self) private var router
    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL
    @State private var backup: Backup?
    @State private var service = MusicService.other.name
    private let job = PlaylistImport.shared

    private var asked: String? { if case .service(let name) = file { name } else { nil } }
    private var picking: Bool { file != nil && asked == nil }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Import from \(asked ?? "")", isPresented: Binding(get: { asked != nil }, set: { if !$0, asked != nil { file = nil } }), titleVisibility: .visible, presenting: asked) { name in
                Button("Choose the .csv") {
                    // The question must be gone before the Files app can open.
                    Task {
                        try? await Task.sleep(for: .seconds(0.5))
                        file = .csv(from: name)
                    }
                }
                Button("Open tunemymusic.com") { if let url = URL(string: "https://www.tunemymusic.com") { openURL(url) } }
            } message: { Text("Mochy can't sign in to \($0) on iPhone. Save your playlists as a .csv file with tunemymusic.com or Exportify, then choose that file here.") }
            .fileImporter(isPresented: Binding(get: { picking }, set: { if !$0, picking { file = nil } }), allowedContentTypes: file == .backup ? [.json] : [.commaSeparatedText, .plainText]) { read($0) }
            .onChange(of: file) { _, new in if case .csv(let name) = new { service = name } }
            .restores($backup, done: done)
    }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get(), scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if url.pathExtension.lowercased() == "json" { backup = try Backup(data: data); return }
            guard let wanted = SongList.read(String(decoding: data, as: UTF8.self), name: url.deletingPathExtension().lastPathComponent), !wanted.isEmpty else {
                return library.problem = "This .csv has no column with song names."
            }
            if job.running { return router.say("An import is already running") }
            job.start(wanted, from: service, library: library)
            done()
        } catch { library.problem = "This file could not be read. \(error.localizedDescription)" }
    }
}

private struct Restores: ViewModifier {
    @Binding var backup: Backup?
    let done: () -> Void
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    func body(content: Content) -> some View {
        content.confirmationDialog("Add this backup to your library?", isPresented: Binding(get: { backup != nil }, set: { if !$0 { backup = nil } }), titleVisibility: .visible, presenting: backup) { data in
            Button("Import user data") {
                let missing = data.restore(into: library)
                router.say(missing == 0 ? "Your data is here" : "Your data is here. \(missing) of your own files must be imported again, a backup holds no songs.")
                done()
            }
        } message: { Text("It adds \($0.songs.count) songs and \($0.playlists.count) playlists, and replaces your settings. Nothing you have here is deleted.") }
    }
}

extension View {
    func restores(_ backup: Binding<Backup?>, done: @escaping () -> Void = {}) -> some View { modifier(Restores(backup: backup, done: done)) }
    func readsMusicFile(_ file: Binding<MusicFile?>, done: @escaping () -> Void = {}) -> some View { modifier(ReadsMusicFile(file: file, done: done)) }
}
