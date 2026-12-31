import SwiftUI
import UniformTypeIdentifiers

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
    @State private var folder: SongFolder?
    @State private var picking = false
    @State private var backup: Backup?
    private let prefs = Prefs.shared
    private static let limits: [Double] = [0, 256, 512, 1024, 2048, 4096, 8192, -1]

    private enum Ask: String, Identifiable {
        case music = "Remove all downloads?", covers = "Clear the covers of your own songs?"
        var id: String { rawValue }
    }

    private func bytes(_ n: Int64) -> String { n.storageSize }
    private let downloads = Downloads.shared
    private var own: [Track] { library.tracks.filter { $0.source == .file } }

    var body: some View {
        SettingsPage(title: "Storage") { _ in
            overall
            sentence(use.map { "Mochy uses \(share($0)) of your storage (\(bytes($0.total))), which is split into" } ?? "Working out how much room Mochy takes…")
            breakdown
            sentence("So, here's a list of things you can do to cut the junk", top: 26, bottom: hint == nil ? 14 : 6)
            if let hint {
                Text(hint).type(13, .medium, em: -0.015).foregroundStyle(Self.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2).padding(.bottom, 14)
            }
            limit
            VStack(spacing: 10) {
                button("Remove all downloads", red: true, off: own.isEmpty && downloads.files.isEmpty) { asking = .music }
                button("Remove all music & cover cache", red: true) { clearCache() }
                button("Clear local song covers", detail: use.map { "\(bytes($0.covers)) of pictures saved from your music files" }, red: true, off: !own.contains { !$0.artwork.isEmpty }) { asking = .covers }
                button("Clear Canvas GIFs", detail: "No GIFs saved", red: true, off: true) {}
                button("Clear animated covers", detail: MovingCovers.shared.keptBytes > 0 ? bytes(MovingCovers.shared.keptBytes) + " cached" : "Nothing kept", red: true, off: MovingCovers.shared.keptBytes == 0) {
                    MovingCovers.shared.clearCache()
                    router.say("Animated covers cleared")
                    Task { await measure() }
                }
                button("Manage downloads", off: own.isEmpty && downloads.files.isEmpty) { router.open(.songs) }
            }
            .padding(.top, 10)
            sentence("Or", top: 26)
            VStack(spacing: 10) {
                button("Choose where downloads are saved", blocked: "iPhone gives every app one folder of its own, so there is nothing to choose.") {}
                button("Choose where the cache is saved", blocked: "iPhone gives every app one folder of its own, so there is nothing to choose.") {}
                button("Export downloaded songs as a folder", blocked: downloads.files.isEmpty ? "Nothing is downloaded yet. The songs you imported are still in the Files app." : nil) {
                    folder = SongFolder(library.tracks.compactMap { track in downloads.files[track.id].map { (name: "\(track.artist) - \(track.title)", file: $0) } })
                }
                .fileExporter(isPresented: Binding(get: { folder != nil }, set: { if !$0 { folder = nil } }), document: folder, contentType: .folder, defaultFilename: "Mochy songs") { result in
                    switch result {
                    case .success: router.say("Songs exported")
                    case .failure(let error): library.problem = "The songs could not be exported. \(error.localizedDescription)"
                    }
                }
            }
            sentence("Moving to a new phone? Take everything with you", top: 26)
            VStack(spacing: 10) {
                button("Export user data") { do { export = try Backup(library) } catch { library.problem = "The backup could not be made. \(error.localizedDescription)" } }.accessibilityIdentifier("export-data")
                button("Import user data", red: true) { picking = true }
            }
        }
        .task { await measure() }
        .confirmationDialog(asking?.rawValue ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { ask in
            if ask == .covers { Button("Clear covers", role: .destructive) { clearCovers() } } else {
                if !downloads.files.isEmpty { Button("Remove downloads", role: .destructive) { for id in downloads.files.keys { downloads.remove(id) }; Task { await measure() } } }
                if !own.isEmpty { Button("Delete imported music", role: .destructive) { deleteMusic() } }
            }
        } message: { Text($0 == .music ? "Downloaded songs stay in your library and stream again. Imported songs also leave your playlists and liked songs, and that can't be undone. The originals in Files stay." : "They come back when you import the songs again.") }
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

    private static let muted = Color(hex: 0x8E8E93), green = Color(hex: 0x86EF7F), grey = Color(hex: 0x6E6E73)

    private func sentence(_ text: String, top: CGFloat = 22, bottom: CGFloat = 14) -> some View {
        Text(text).type(17, .semibold, em: -0.03).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).padding(.top, top).padding(.bottom, bottom).padding(.horizontal, 2)
    }

    /// One line about the biggest easy win, and a nudge when the phone is nearly full.
    private var hint: String? {
        guard let use else { return nil }
        let big: Int64 = 50_000_000
        let full = use.free * 10 < use.disk ? "Your phone is nearly full." : nil
        let win = use.cache >= use.music && use.cache > big ? "The cache is the easy one. Clearing it frees \(bytes(use.cache)) and songs simply stream again."
            : !own.isEmpty && use.music > big ? "Downloads take the most room. Manage downloads shows the biggest ones and the ones you barely play." : nil
        let text = [full, win].compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 18).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 24))
    }

    private var overall: some View {
        card {
            Text("Overall").type(17, .bold, em: -0.03).padding(.bottom, 14)
            let disk = Double(use?.disk ?? 1), mine = Double(use?.total ?? 0) / disk, taken = use.map { 1 - Double($0.free) / disk } ?? 0
            bar([(Self.green, mine), (Self.grey, max(taken - mine, 0))]).padding(.bottom, 14)
            HStack(spacing: 8) {
                legend(Self.green, "Mochy", 16).padding(.trailing, 8)
                legend(Self.grey, "Your storage", 16)
                Spacer(minLength: 0)
                Text(use.map { bytes($0.free) + " free" } ?? "").type(12, .medium, em: 0).foregroundStyle(Self.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private var breakdown: some View {
        let parts: [(Color, String, Int64)] = [(Color(hex: 0xF5B26B), "Cache", use?.cache ?? 0), (Self.green, "Downloaded music & local", use?.music ?? 0), (Color(hex: 0xEE6E5E), "Database", use?.database ?? 0),
                                               (Color(hex: 0xE9D86A), "Local song covers", use?.covers ?? 0), (Color(hex: 0x6878F0), "App data", use?.other ?? 0)]
        let all = Double(max(use?.total ?? 1, 1))
        return card {
            Text("Mochy app data usage").type(17, .bold, em: -0.03).padding(.bottom, 14)
            bar(parts.map { ($0.0, Double($0.2) / all) }).padding(.bottom, 16)
            VStack(spacing: 10) {
                ForEach(parts, id: \.1) { part in
                    HStack { legend(part.0, part.1, 17); Spacer(); Text(use == nil ? "" : bytes(part.2)).type(12, .medium, em: 0).foregroundStyle(Self.muted) }
                }
            }
        }
    }

    private func bar(_ parts: [(Color, Double)]) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) { ForEach(Array(parts.enumerated()), id: \.offset) { _, part in part.0.frame(width: part.1 > 0 ? max(geo.size.width * CGFloat(min(part.1, 1)), 3) : 0) } }
                .frame(width: geo.size.width, alignment: .leading)
        }
        .frame(height: 10).background(Color(hex: 0x3A3A3C)).clipShape(Capsule()).animation(.timingCurve(0.2, 0, 0, 1, duration: 1.1), value: use?.total).accessibilityHidden(true)
    }

    private func legend(_ color: Color, _ name: String, _ size: CGFloat) -> some View {
        HStack(spacing: size == 17 ? 10 : 8) { RoundedRectangle(cornerRadius: 6).fill(color).frame(width: 20, height: 20); Text(name).type(size, .semibold, em: -0.03).lineLimit(1) }
    }

    private var limit: some View {
        let now = prefs.number(.cacheLimit)
        return card {
            HStack(spacing: 12) {
                Ic("cached", 16).foregroundStyle(Color(hex: 0x1C1C1E)).frame(width: 26, height: 26).background(Color(hex: 0xDADADA), in: Circle())
                Text("Set music cache limit").type(15, .semibold, em: -0.033)
                Spacer(minLength: 0)
                Text(Self.name(now)).type(15, .bold, em: -0.033)
            }
            .padding(.bottom, 12)
            StepSlider(steps: Self.limits, value: now) { prefs.set(.cacheLimit, $0); Pref.applyCacheLimit() }
                .accessibilityLabel("Music cache limit").accessibilityValue(Self.name(now)).accessibilityIdentifier("cache-limit")
            HStack { Text("No cache"); Spacer(); Text("Unlimited") }.type(10, .medium, em: 0).foregroundStyle(Self.muted).padding(.horizontal, 4).padding(.top, 4).accessibilityHidden(true)
        }
    }

    private static func name(_ megabytes: Double) -> String {
        megabytes < 0 ? "Unlimited" : megabytes == 0 ? "Off" : megabytes < 1024 ? "\(Int(megabytes)) MB" : "\(Int(megabytes) / 1024) GB"
    }

    private func button(_ title: String, detail: String? = nil, red: Bool = false, off: Bool = false, blocked: String? = nil, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); if let blocked { router.say(blocked) } else { action() } } label: {
            VStack(spacing: 1) {
                Text(title).type(15, .semibold, em: -0.027).foregroundStyle(red ? Color(hex: 0xF07A70) : .white)
                if let detail { Text(detail).type(11, .medium, em: 0).foregroundStyle(Self.muted).multilineTextAlignment(.center) }
            }
            .padding(.horizontal, 20).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: 0x1C1C1E), in: Capsule())
        }
        .buttonStyle(PressBounce(scale: 0.97)).disabled(off).opacity(off || blocked != nil ? 0.45 : 1).accessibilityHint(blocked ?? "")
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

extension Int64 {
    /// As Mochy writes it: powers of 1000, and one decimal below 10.
    var storageSize: String {
        var value = Double(Swift.max(self, 0)), unit = 0
        while value >= 1000, unit < 4 { value /= 1000; unit += 1 }
        return (value >= 10 || unit == 0 ? "\(Int(value.rounded()))" : String(format: "%.1f", value)) + " " + ["B", "KB", "MB", "GB", "TB"][unit]
    }
}

/// The downloaded songs under their own names, for the Files app.
private struct SongFolder: FileDocument {
    static let readableContentTypes: [UTType] = [.folder]
    let songs: [(name: String, file: URL)]

    init(_ songs: [(name: String, file: URL)]) { self.songs = songs }
    init(configuration: ReadConfiguration) { songs = [] }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let folder = FileWrapper(directoryWithFileWrappers: [:])
        for song in songs {
            let wrapper = try FileWrapper(url: song.file)
            wrapper.preferredFilename = song.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + "." + song.file.pathExtension
            folder.addFileWrapper(wrapper)
        }
        return folder
    }
}

/// A thick pill whose white part grows with the finger and springs onto the nearest step. Source: StorageParts.kt.
private struct StepSlider: View {
    let steps: [Double]
    let value: Double
    let pick: (Double) -> Void
    @State private var held: CGFloat?
    private let pill: CGFloat = 32

    private var index: Int { steps.firstIndex(of: value) ?? 0 }

    var body: some View {
        GeometryReader { geo in
            let room = geo.size.width - pill, last = CGFloat(steps.count - 1)
            let share = held ?? CGFloat(index) / last
            let height = held == nil ? pill : pill + 6
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x3A3A3C))
                ForEach(steps.indices, id: \.self) { step in
                    let at = CGFloat(step) / last
                    Circle().fill(.white.opacity(0.35)).frame(width: 4, height: 4).offset(x: pill / 2 - 2 + at * room).opacity((at - share) * room > pill / 2 ? 1 : 0)
                }
                Capsule().fill(.white).frame(width: pill + share * room)
                    .overlay(alignment: .trailing) { Capsule().fill(Color(hex: 0x1C1C1E).opacity(0.6)).frame(width: 3, height: height * 0.42).padding(.trailing, pill / 2 - 1.5) }
            }
            .frame(height: height).frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onSlide { x in held = ((x - pill / 2) / room).clamped; choose(held! * last) } ended: { held = nil }
            .gesture(SpatialTapGesture().onEnded { choose((($0.location.x - pill / 2) / room).clamped * last) })
            .animation(Motion.spring(0.8, 420), value: index)
            .animation(Motion.spring(0.8, 420), value: held == nil)
        }
        .frame(height: pill + 8)
        .accessibilityElement()
        .accessibilityAdjustableAction { choose(CGFloat(index + ($0 == .increment ? 1 : -1))) }
    }

    private func choose(_ at: CGFloat) {
        let next = Int(at.rounded())
        guard steps.indices.contains(next), next != index else { return }
        Haptic.tick()
        pick(steps[next])
    }
}
