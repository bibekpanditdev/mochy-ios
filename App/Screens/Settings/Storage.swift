import SwiftUI

/// Bytes Mochy uses, by kind.
struct Usage {
    var cache: Int64 = 0, music: Int64 = 0, database: Int64 = 0, covers: Int64 = 0, other: Int64 = 0
    var free: Int64 = 0, disk: Int64 = 1
    var total: Int64 { cache + music + database + covers + other }

    static func measure() -> Usage {
        var use = Usage()
        use.cache = size(.cachesDirectory) + size(.temporaryDirectory)
        use.music = size(ImportedMusic.folder)
        use.covers = size(Artwork.folder)
        let support = (try? FileManager.default.contentsOfDirectory(at: .applicationSupportDirectory, includingPropertiesForKeys: nil)) ?? []
        use.database = support.filter { $0.lastPathComponent.contains(".store") }.reduce(0) { $0 + size($1) }
        use.other = max(size(.libraryDirectory) + size(.documentsDirectory) - size(.cachesDirectory) - use.music - use.covers - use.database, 0)
        let disk = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        use.free = disk?.volumeAvailableCapacityForImportantUsage ?? 0
        use.disk = max(Int64(disk?.volumeTotalCapacity ?? 1), 1)
        return use
    }

    private static func size(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if let own = try? url.resourceValues(forKeys: keys), own.isRegularFile == true { return Int64(own.totalFileAllocatedSize ?? 0) }
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        return files.reduce(0) { $0 + Int64((try? ($1 as? URL)?.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0) }
    }
}

extension Pref {
    /// Covers and answers from Audius that stay on the iPhone. -1 is unlimited.
    static func applyCacheLimit() {
        let limit = cacheLimit.number
        URLCache.shared.diskCapacity = limit < 0 ? 64 << 30 : Int(limit) << 20
        if limit == 0 { URLCache.shared.removeAllCachedResponses() }
    }
}

/// Source: ui/screens/settings/storage.
struct StorageView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @State private var use: Usage?
    @State private var asking: Ask?
    @State private var export: Backup?
    @State private var picking = false
    @State private var backup: Backup?
    private let prefs = Prefs.shared
    private static let limits: [(Double, String)] = [(0, "Off"), (256, "256 MB"), (512, "512 MB"), (1024, "1 GB"), (2048, "2 GB"), (4096, "4 GB"), (8192, "8 GB"), (-1, "Unlimited")]

    private enum Ask: String, Identifiable {
        case music = "Delete all imported music?", covers = "Clear the covers of your own songs?"
        var id: String { rawValue }
    }

    private func bytes(_ n: Int64) -> String { n.formatted(.byteCount(style: .file, spellsOutZero: false)) }
    private var own: [Track] { library.tracks.filter { $0.source == .file } }

    var body: some View {
        SettingsPage(title: "Storage") { _ in
            overall
            sentence(use.map { "Mochy uses \(share($0)) of your storage (\(bytes($0.total))), which is split into" } ?? "Working out how much room Mochy takes…")
            breakdown
            sentence("So, here's a list of things you can do to cut the junk")
            limit
            VStack(spacing: 9) {
                button("Remove all downloads", detail: own.isEmpty ? "No imported songs" : "\(own.count) imported songs", red: true, off: own.isEmpty) { asking = .music }
                button("Remove all music & cover cache", detail: use.map { bytes($0.cache) }, red: true) { clearCache() }
                button("Clear local song covers", detail: use.map { bytes($0.covers) }, red: true, off: !own.contains { !$0.artwork.isEmpty }) { asking = .covers }
                button("Clear saved lyrics", red: true) { library.forgetLyrics(); router.say("Saved lyrics cleared") }
                button("Clear Canvas GIFs", detail: "No GIFs saved", red: true, off: true) {}
                button("Clear animated covers", detail: "None kept", red: true, off: true) {}
                button("Manage downloads", off: own.isEmpty) { router.open(.songs) }
            }
            .padding(.top, 12)
            sentence("Or")
            VStack(spacing: 9) {
                button("Choose where downloads are saved", blocked: "iPhone gives every app one folder of its own, so there is nothing to choose.") {}
                button("Choose where the cache is saved", blocked: "iPhone gives every app one folder of its own, so there is nothing to choose.") {}
                button("Export downloaded songs as a folder", blocked: "Your originals are still in the Files app, where you imported them from.") {}
            }
            sentence("Moving to a new phone? Take everything with you")
            VStack(spacing: 9) {
                button("Export user data") { do { export = try Backup(library) } catch { library.problem = "The backup could not be made. \(error.localizedDescription)" } }.accessibilityIdentifier("export-data")
                button("Import user data", red: true) { picking = true }
            }
        }
        .task { await measure() }
        .confirmationDialog(asking?.rawValue ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { ask in
            Button(ask == .music ? "Delete imported music" : "Clear covers", role: .destructive) { ask == .music ? deleteMusic() : clearCovers() }
        } message: { Text($0 == .music ? "The songs also leave your playlists and liked songs. This can't be undone. The originals in Files stay." : "They come back when you import the songs again.") }
        .fileExporter(isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }), document: export, contentType: .json, defaultFilename: "Mochy backup") { result in
            switch result {
            case .success: router.say("Backup saved. It has no song files in it.")
            case .failure(let error): library.problem = "The backup could not be saved. \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(), scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                backup = try Backup(data: Data(contentsOf: url))
            } catch { library.problem = "This is not a Mochy backup." }
        }
        .restores($backup)
    }

    private func share(_ use: Usage) -> String {
        let part = Double(use.total) / Double(use.disk) * 100
        return part < 0.1 ? "<0.1%" : part.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    // MARK: Cards

    private func sentence(_ text: String) -> some View {
        Text(text).type(16, .semibold, em: -0.03).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.top, 24).padding(.bottom, 14).padding(.horizontal, 2)
    }

    private var overall: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Overall").type(17, .semibold, em: -0.03)
            let disk = Double(use?.disk ?? 1), mine = Double(use?.total ?? 0) / disk, taken = use.map { 1 - Double($0.free) / disk } ?? 0
            bar([(Color(hex: 0x8BF08B), mine), (.white.opacity(0.4), max(taken - mine, 0))])
            HStack(spacing: 14) {
                legend(Color(hex: 0x8BF08B), "Mochy"); legend(.white.opacity(0.4), "Your storage"); Spacer(minLength: 0)
                Text(use.map { bytes($0.free) + " free" } ?? "").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(.white).padding(18).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 24))
    }

    private var breakdown: some View {
        let parts: [(Color, String, Int64)] = [(Color(hex: 0xF2B06B), "Cache", use?.cache ?? 0), (Color(hex: 0x8BF08B), "Downloaded music & local", use?.music ?? 0), (Color(hex: 0xEF6C6C), "Database", use?.database ?? 0),
                                               (Color(hex: 0xEFE06C), "Local song covers", use?.covers ?? 0), (Color(hex: 0x7C78F2), "App data", use?.other ?? 0)]
        let all = Double(max(use?.total ?? 1, 1))
        return VStack(alignment: .leading, spacing: 13) {
            Text("Mochy app data usage").type(17, .semibold, em: -0.03)
            bar(parts.map { ($0.0, Double($0.2) / all) })
            ForEach(parts, id: \.1) { part in
                HStack { legend(part.0, part.1); Spacer(); Text(use == nil ? "" : bytes(part.2)).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.5)) }
            }
        }
        .foregroundStyle(.white).padding(18).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 24))
    }

    private func bar(_ parts: [(Color, Double)]) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) { ForEach(Array(parts.enumerated()), id: \.offset) { _, part in part.0.frame(width: part.1 > 0 ? max(geo.size.width * CGFloat(min(part.1, 1)), 2) : 0) } }
                .frame(width: geo.size.width, alignment: .leading)
        }
        .frame(height: 9).background(.white.opacity(0.12)).clipShape(Capsule()).animation(.easeOut(duration: 0.6), value: use?.total).accessibilityHidden(true)
    }

    private func legend(_ color: Color, _ name: String) -> some View {
        HStack(spacing: 9) { RoundedRectangle(cornerRadius: 6).fill(color).frame(width: 19, height: 19); Text(name).type(15, .semibold, em: -0.03).lineLimit(1) }
    }

    private var limit: some View {
        let now = prefs.number(.cacheLimit)
        return Menu {
            ForEach(Self.limits, id: \.0) { value, name in Button { prefs.set(.cacheLimit, value); Pref.applyCacheLimit() } label: { if value == now { Label(name, systemImage: "checkmark") } else { Text(name) } } }
        } label: {
            HStack(spacing: 14) {
                Ic("cached", 17).foregroundStyle(.black).frame(width: 30, height: 30).background(Color(hex: 0xE5E5EA), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set music cache limit").type(15, .semibold, em: -0.03)
                    Text("Covers and song lists from Audius").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Text(Self.limits.first { $0.0 == now }?.1 ?? "").type(14, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 66).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 24))
        }
        .accessibilityIdentifier("cache-limit")
    }

    private func button(_ title: String, detail: String? = nil, red: Bool = false, off: Bool = false, blocked: String? = nil, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); if let blocked { router.say(blocked) } else { action() } } label: {
            VStack(spacing: 1) {
                Text(title).type(15, .semibold, em: -0.03).foregroundStyle(red ? Color(hex: 0xFF5D73) : .white)
                if let detail { Text(detail).type(11, .medium, em: -0.01).foregroundStyle(.white.opacity(0.5)) }
            }
            .frame(maxWidth: .infinity, minHeight: 52).background(Color(hex: 0x1C1C1E), in: Capsule())
        }
        .buttonStyle(PressBounce(scale: 0.98)).disabled(off).opacity(off || blocked != nil ? 0.38 : 1).accessibilityHint(blocked ?? "")
    }

    // MARK: Doing it

    private func measure() async { use = await Task.detached(priority: .userInitiated) { Usage.measure() }.value }

    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        router.say("Cache cleared")
        Task { try? await Task.sleep(for: .seconds(0.5)); await measure() }
    }

    private func deleteMusic() {
        for track in own { player.forget(track); library.delete(track) }
        Task { await measure() }
    }

    private func clearCovers() {
        try? FileManager.default.removeItem(at: Artwork.folder)
        library.forgetCovers()
        Task { await measure() }
    }
}
