import SwiftUI

/// The sheets a song's menu opens on top of itself. Sources: ui/player/menu/*Sheet.kt and ui/menu/songedit.
private struct SheetTitle: View {
    let text: String
    var body: some View {
        Text(text).type(20, .bold).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

private struct SheetButton: View {
    let title: String
    var light = false
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title).type(14, .bold, em: -0.02).foregroundStyle(light ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(light ? Color.white : Theme.menuCard, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressBounce(scale: 0.97))
    }
}

// MARK: Speed

struct SpeedSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let prefs = Prefs.shared

    /// The setting is in semitones, Mochy's slider in times the pitch.
    private var pitch: Binding<Double> {
        Binding(get: { pow(2, prefs.number(.pitch) / 12) }, set: { prefs.set(.keepPitch, true); prefs.set(.pitch, 12 * log2($0)) })
    }

    var body: some View {
        MenuSheet {
            SheetTitle(text: "Playback speed and tempo")
        } content: {
            slider("Speed", Binding(get: { prefs.number(.speed) }, set: { prefs.set(.speed, $0) }), 0.25...3)
            slider("Pitch", pitch, 0.5...2)
            SheetButton(title: "RESET TO NORMAL") { prefs.set(.speed, 1.0); prefs.set(.pitch, 0.0) }.padding(.top, 10)
            SheetButton(title: "OK", light: true) { dismiss() }
        }
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text(String(format: "%.2f×", value.wrappedValue)).monospacedDigit()
            }
            .type(14, .semibold, em: -0.02).foregroundStyle(.white)
            MochySlider(value: value, range: range, step: 0.05).accessibilityLabel(name).accessibilityValue(String(format: "%.2f times", value.wrappedValue))
        }
        .padding(14)
        .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: Lyrics

struct LyricsOffset: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var offset = 0.0

    var body: some View {
        MenuSheet {
            SheetTitle(text: "Lyrics offset")
        } content: {
            Text("\(Int((offset * 1000).rounded())) ms").type(44, .bold).monospacedDigit().foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityIdentifier("offset-value")
            HStack {
                nudge("−", "Later", -0.05)
                Spacer()
                nudge("+", "Earlier", 0.05)
            }
            .padding(.top, 14)
            MochySlider(value: Binding(get: { offset }, set: set), range: -10...10, step: 0.05).accessibilityLabel("Offset")
            Text(player.lyrics.isSynced ? "More than zero shows each line earlier, less shows it later." : "Only lyrics with times can be moved, and this song has none.")
                .type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            SheetButton(title: "Done") { dismiss() }
        }
        .onAppear { offset = library.lyricsOffset(for: track.id) }
    }

    private func nudge(_ sign: String, _ label: String, _ by: Double) -> some View {
        Button { Haptic.tick(); set(offset + by) } label: { Text(sign).type(28, .bold).foregroundStyle(.white).frame(width: 56, height: 44).contentShape(Rectangle()) }
            .buttonStyle(PressBounce(scale: 0.84)).accessibilityLabel(label)
    }

    private func set(_ new: Double) {
        offset = min(max((new * 20).rounded() / 20, -10), 10)
        library.setLyricsOffset(offset, for: track.id)
        if player.current?.id == track.id { player.lyrics.load(track) }
    }
}

struct LyricsEditor: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        MenuSheet {
            SheetTitle(text: "Edit lyrics")
        } content: {
            TextEditor(text: $text)
                .font(.system(size: 14, design: .monospaced)).foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .autocorrectionDisabled()
                .padding(10)
                .frame(height: 280)
                .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityLabel("Lyrics")
            Text("A time such as [01:23.45] in front of a line keeps it in step with the song.")
                .type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
            SheetButton(title: "Look them up again") { save(nil) }
            SheetButton(title: "Save", light: true) { save(LyricsCredit(source: LyricsCredit.edited).line + "\n" + text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        .onAppear { text = LyricsCredit.split(library.lyrics(for: track.id) ?? "").words }
    }

    /// Nil forgets what is stored, so they are looked up again.
    private func save(_ new: String?) {
        library.add([track])
        library.setLyrics(new, for: track.id)
        if player.current?.id == track.id { player.lyrics.load(track) }
        dismiss()
    }
}

// MARK: Song

struct SongInfoEditor: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""

    var body: some View {
        MenuSheet {
            SheetTitle(text: "Edit song info")
        } content: {
            field("Title", $title)
            field("Artist", $artist)
            field("Album", $album)
            SheetButton(title: "Save", light: true) {
                library.change(track) { $0.title = clean(title); $0.artist = clean(artist); $0.album = clean(album) }
                if let new = library.track(track.id) { player.rename(new) }
                dismiss()
            }
            .disabled(clean(title).isEmpty).opacity(clean(title).isEmpty ? 0.4 : 1).padding(.top, 8)
        }
        .onAppear { title = track.title; artist = track.artist; album = track.album }
    }

    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func field(_ name: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).type(13, .semibold, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.leading, 4)
            TextField(name, text: text).type(15, .medium, em: -0.03).foregroundStyle(.white).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(minHeight: 46)
                .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(.bottom, 6)
    }
}

struct SongDetails: View {
    let track: Track
    let open: (Route) -> Void
    @Environment(PlayerModel.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var stream = false

    private var facts: [(String, String)] {
        let source = switch track.source {
        case .file: "Your files"
        case .audius: "Audius"
        case .youtube: "YouTube"
        case .tube: "YouTube Music"
        case .monochrome: "Monochrome"
        case .jioSaavn: "JioSaavn"
        case .navidrome: "Navidrome"
        case .webModule: CustomModules.shared.moduleName(for: track) ?? "Custom module"
        case .demo: "Example"
        }
        var facts = [("Source", source)]
        if track.duration > 0 { facts.append(("Duration", track.duration.clock)) }
        if !track.format.isEmpty { facts.append(("Format", track.format)) }
        if !track.genre.isEmpty { facts.append(("Genre", track.genre)) }
        facts.append(("Played", track.plays == 1 ? "1 time" : "\(track.plays) times"))
        facts.append(("Added", track.added.formatted(date: .abbreviated, time: .omitted)))
        return facts
    }

    var body: some View {
        MenuSheet {
            MenuHeader(cover: track.cover, title: track.title, detail: track.artist) { EmptyView() }
        } content: {
            VStack(spacing: 12) {
                ForEach(facts, id: \.0) { name, value in
                    HStack {
                        Text(name).foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text(value).foregroundStyle(.white).lineLimit(1)
                    }
                    .type(14, .semibold, em: -0.02)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(16)
            .background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 20))
            MenuButton("artist", "View \(track.artist)") { dismiss(); open(track.artistRoute) }
            if let album = track.albumID, library.albums.contains(where: { $0.id == album }) {
                MenuButton("album", "View \(track.album)") { dismiss(); open(.album(album)) }
            }
            MenuButton("graphic_eq", "Stream info", why: player.current?.id == track.id ? nil : "Play this song to see its stream.") { stream = true }
            SheetButton(title: "Done") { dismiss() }.padding(.top, 14)
        }
        .sheet(isPresented: $stream) { StreamInfoSheet() }
    }
}

// MARK: Lyrics provider

/// Asks every service for this song at once and takes the one you tap. Source: LyricsProviderSheet in LyricsToolSheets.kt.
struct LyricsProviderSheet: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var answers: [LyricsSource: Answer] = [:]

    private struct Answer {
        /// Nil when the service doesn't have the song.
        let text: String?
        let status: String
        init(_ text: String?) {
            self.text = text
            let lines = LRC.parse(text ?? "")
            status = text == nil ? "Not found" : lines.isEmpty ? "Plain" : lines.contains { !$0.words.isEmpty } ? "Word synced" : "Line synced"
        }
    }

    /// The ones with lyrics first, then those still looking.
    private var rows: [LyricsSource] {
        let asked = LyricsSource.inUse
        func rank(_ source: LyricsSource) -> Int {
            guard asked.contains(source) else { return 3 }
            return answers[source].map { $0.text == nil ? 2 : 0 } ?? 1
        }
        return LyricsSource.allCases.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    var body: some View {
        let used = LyricsCredit.split(library.lyrics(for: track.id) ?? "").credit?.source
        MenuSheet {
            Text("Lyrics Provider").type(15, .bold).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
        } content: {
            ForEach(rows) { row($0, used: $0.rawValue == used) }
        }
        .task(id: track.id) {
            answers = [:]
            await withTaskGroup(of: (LyricsSource, Answer).self) { group in
                for source in LyricsSource.inUse { group.addTask { (source, Answer(try? await source.ask(track))) } }
                for await (source, answer) in group { withAnimation(Motion.fade) { answers[source] = answer } }
            }
        }
    }

    private func row(_ source: LyricsSource, used: Bool) -> some View {
        let answer = answers[source], text = answer?.text
        let status = used ? "In use" : answer?.status ?? (LyricsSource.inUse.contains(source) ? "Checking…" : "Off")
        return Button {
            guard let text else { return }
            Haptic.tap()
            player.lyrics.use(text, for: track)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Circle().fill(Color(hex: text != nil ? 0x4CD964 : answer != nil ? 0xFF5A5F : 0x6A6A6A)).frame(width: 8, height: 8)
                Text(source.rawValue).type(14, .semibold).foregroundStyle(.white.opacity(text != nil ? 1 : 0.5)).lineLimit(1)
                Spacer(minLength: 0)
                Text(status).type(11, .semibold).foregroundStyle(used ? .white : Color(hex: 0x9A9A9A))
            }
            .padding(14).background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressBounce(scale: 0.98)).disabled(text == nil || used).accessibilityIdentifier("provider-" + source.rawValue)
    }
}
