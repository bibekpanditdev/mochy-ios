import SwiftUI
import UniformTypeIdentifiers

/// Bringing music in: files, playlists of other apps, and a backup. Source: ImportProvidersScreen.kt, ImportProgressScreen.kt.
struct ImportsView: View {
    @Environment(Router.self) private var router
    @Environment(Library.self) private var library
    @State private var picking: UTType?
    private let job = PlaylistImport.shared

    var body: some View {
        SettingsPage(title: "Import music") { _ in
            if job.total > 0 { progress.padding(.bottom, 26) }
            RowGroup(section: RowSection(title: "From a file", rows: [
                .link("Import songs", "folder", "Audio files from the Files app. They play offline") { router.importing = true },
                .link("Import from .csv", "sync", "Playlists from TuneMyMusic, Exportify or Soundiiz") { picking = .commaSeparatedText },
                .link("Mochy backup", "backup", "Likes, playlists, stats and settings from another phone") { picking = .json },
            ]))
            RowGroup(section: RowSection(title: "Other services", rows: ["Spotify", "Apple Music", "YouTube Music", "Tidal", "Amazon Music, SoundCloud, Pandora…"].map { name in
                .link(name, "music_note", "Export it to .csv first, then pick it above") {
                    router.say("Open tunemymusic.com, choose \(name.contains(",") ? "your service" : name), export to a file, then tap Import from .csv.")
                }
            }))
            Text("Songs from a .csv are looked up on Audius, where artists upload their own music. Many chart songs are not there, and those are listed as not found.")
                .type(12.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 6)
        }
        .readsMusicFile($picking)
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
            line("Found on Audius", "\(job.found)")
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

/// Picks a playlist .csv or a backup and starts bringing it in.
private struct ReadsMusicFile: ViewModifier {
    @Binding var picking: UTType?
    let done: () -> Void
    @Environment(Router.self) private var router
    @Environment(Library.self) private var library
    @State private var backup: Backup?
    private let job = PlaylistImport.shared

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }), allowedContentTypes: picking == .json ? [.json] : [.commaSeparatedText, .plainText]) { read($0) }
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
            job.start(wanted, library: library)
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
    func readsMusicFile(_ picking: Binding<UTType?>, done: @escaping () -> Void = {}) -> some View { modifier(ReadsMusicFile(picking: picking, done: done)) }
}
