import SwiftUI

/// The Settings tab: the profile card, then tiles on a sheet.
struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @AppStorage("profileName") private var name = ""
    @State private var naming = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header.id("top")
                    sheet
                }
            }
            .clearsBars()
            .ignoresSafeArea(edges: .top)
            .background { VStack(spacing: 0) { Color(hex: 0x0A0A0A); Color.black }.ignoresSafeArea() }
            .onChange(of: router.scrollToTop) {
                if router.tab == .settings { withAnimation(Motion.fade) { proxy.scrollTo("top", anchor: .top) } }
            }
        }
        .playlistNameAlert("Your name", isPresented: $naming, start: name) { name = $0 }
    }

    private var header: some View {
        ProfileCard(name: name, songs: library.tracks.count, plays: library.tracks.reduce(0) { $0 + $1.plays }) { naming = true }
            .padding(.horizontal, 36)
            .padding(.top, screen.top + 32).padding(.bottom, 56)
            .frame(maxWidth: .infinity)
            .background { DotGrid() }
            .background(Color(hex: 0x0A0A0A))
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("What you want to do?")
            HStack(spacing: 10) {
                tile("gearshape", "Open settings") { router.open(.preferences) }
                tile("square.and.arrow.down", "Import music") { router.importing = true }
            }
            heading("mochy stuff")
            HStack(spacing: 10) {
                tile("heart.fill", "Liked") { router.open(.liked) }
                tile("info.circle.fill", "About") { router.open(.about) }
            }
            Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                .type(12, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 26)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .top)
        .background(.black, in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32))
    }

    private func heading(_ text: String) -> some View {
        Text(text).type(20, .bold).foregroundStyle(Color(hex: 0xD6D6D6)).padding(.top, 12).padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func tile(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: {
            VStack(alignment: .leading) {
                Image(systemName: icon).font(.system(size: 21, weight: .semibold)).frame(height: 24)
                Spacer()
                Text(title).type(16, .semibold, em: -0.04)
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 114, maxHeight: 114, alignment: .leading)
            .background(Theme.profileCard, in: RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressBounce(scale: 0.96))
        .accessibilityIdentifier("tile-\(title)")
    }
}

/// Tilts after the finger.
struct ProfileCard: View {
    let name: String
    let songs: Int
    let plays: Int
    let edit: () -> Void
    @State private var tilt = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 16) {
            Avatar(size: 82)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Your name" : name).type(24, .bold).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(songs) songs · \(plays) plays").type(12, .medium, em: -0.02).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.leading, 18).padding(.trailing, 44)
        .frame(maxWidth: .infinity, minHeight: 170, maxHeight: 170)
        .overlay(alignment: .topLeading) {
            Image("mochyMark").resizable().scaledToFit().frame(width: 15, height: 15).foregroundStyle(.white.opacity(0.5)).padding(18)
        }
        .overlay(alignment: .trailing) {
            Text("MOCHY   MOCHY").type(14, .bold, em: 0.02).foregroundStyle(.white.opacity(0.85))
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 40)
                .accessibilityHidden(true)
        }
        .background(Theme.profileCard, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.06), lineWidth: 1) }
        .rotation3DEffect(.degrees(tilt.width / 14), axis: (0, 1, 0), perspective: 0.5)
        .rotation3DEffect(.degrees(-tilt.height / 14), axis: (1, 0, 0), perspective: 0.5)
        .onTapGesture(perform: edit)
        .gesture(DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !reduceMotion else { return }
                tilt = CGSize(width: min(max(value.translation.width, -160), 160), height: min(max(value.translation.height, -160), 160))
            }
            .onEnded { _ in withAnimation(Motion.spring(0.45, 180)) { tilt = .zero } })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Changes the name shown on this iPhone")
    }
}

struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for x in stride(from: 8.0, to: size.width, by: 16) {
                for y in stride(from: 8.0, to: size.height, by: 16) { dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6)) }
            }
            context.fill(dots, with: .color(.white.opacity(0.09)))
        }
        .accessibilityHidden(true)
    }
}

// MARK: Pages

struct SettingsCard<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).type(14, .semibold, em: -0.03).foregroundStyle(Theme.secondary).padding(.leading, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 20))
        }
        .padding(.horizontal, 20).padding(.bottom, 22)
    }
}

struct SettingsRow<Trailing: View>: View {
    let icon: String
    let title: String
    var detail: String?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.black.opacity(0.85))
                .frame(width: 32, height: 32).background(Color(hex: 0xE5E5EA), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).type(16, .semibold, em: -0.03).foregroundStyle(.white)
                if let detail {
                    Text(detail).type(13, .medium, em: -0.02).foregroundStyle(Theme.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

struct PreferencesView: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @AppStorage(LyricsModel.lookupKey) private var lookup = true
    @AppStorage(PlayerStyle.key) private var style = PlayerStyle.poster
    @State private var key = ""
    @State private var hasKey = false
    @State private var size = ""
    @State private var clearing = false

    var body: some View {
        PlainPage(title: "Settings") {
            SettingsCard(title: "Player") {
                SettingsRow(icon: "circle.dashed", title: "Player style", detail: "YouTube songs always use Flagship, because their video needs the room.") { EmptyView() }
                Picker("Player style", selection: $style) { ForEach(PlayerStyle.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20).padding(.bottom, 16)
            }
            SettingsCard(title: "YouTube") {
                SettingsRow(icon: "key.fill", title: "Your YouTube Data API key",
                            detail: hasKey ? "A key is saved in this iPhone's Keychain." : "Needed to search YouTube. It stays in this iPhone's Keychain.") {
                    if hasKey {
                        Button("Remove") { APIKey.save(""); hasKey = false }.type(14, .semibold, em: -0.02).foregroundStyle(Color(hex: 0xFF6B6B))
                    }
                }
                if !hasKey {
                    HStack(spacing: 10) {
                        SecureField("Paste the key", text: $key)
                            .type(15, .medium, em: -0.02)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(.horizontal, 14).frame(height: 44)
                            .background(Theme.fieldFocused, in: Capsule())
                            .accessibilityIdentifier("youtube-key")
                        LightPill(title: "Save", action: save).disabled(key.isEmpty)
                    }
                    .padding(.horizontal, 20).padding(.bottom, 14)
                }
                Text("YouTube songs play in YouTube's own player, which has to stay on screen. They stop when you close the player, lock the iPhone or switch apps. This app does not download YouTube songs, play them in the background or block their ads. Your imported files and the online songs from Audius do play in the background.")
                    .type(13, .medium, em: -0.02).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20).padding(.bottom, 16)
                if let link = URL(string: "https://developers.google.com/youtube/v3/getting-started") {
                    Link(destination: link) {
                        SettingsRow(icon: "questionmark", title: "How to get a key") { chevron }
                    }
                }
            }
            SettingsCard(title: "Lyrics") {
                Toggle(isOn: $lookup) {
                    SettingsRow(icon: "quote.bubble.fill", title: "Look up lyrics", detail: "Sends the song's title, artist and length to lrclib.net.") { EmptyView() }
                }
                .tint(.green)
                .padding(.trailing, 20)
                Button { library.forgetLyrics(); router.say("Saved lyrics cleared") } label: {
                    SettingsRow(icon: "eraser.fill", title: "Clear saved lyrics") { EmptyView() }
                }
                .buttonStyle(RowPress(corner: 20, spill: 0))
            }
            SettingsCard(title: "Storage") {
                SettingsRow(icon: "internaldrive.fill", title: "Imported music", detail: size) { EmptyView() }
                Button(role: .destructive) { clearing = true } label: {
                    SettingsRow(icon: "trash.fill", title: "Delete imported music", detail: "The originals in Files stay.") { EmptyView() }
                }
                .buttonStyle(RowPress(corner: 20, spill: 0))
                .disabled(!library.tracks.contains { $0.source == .file })
            }
        }
        .onAppear { hasKey = APIKey.read() != nil; measure() }
        .confirmationDialog("Delete all imported music?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Delete imported music", role: .destructive) { deleteImports() }
        } message: { Text("The songs also leave your playlists and liked songs. This can't be undone.") }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.35))
    }

    private func save() {
        if APIKey.save(key) { hasKey = true; key = ""; router.say("Key saved") } else { library.problem = "The Keychain did not accept the key." }
    }

    private func measure() {
        let songs = library.tracks.filter { $0.source == .file }.count
        size = "\(songs == 1 ? "1 song" : "\(songs) songs") · \(ImportedMusic.size().formatted(.byteCount(style: .file)))"
    }

    @Environment(PlayerModel.self) private var player
    private func deleteImports() {
        for track in library.tracks where track.source == .file {
            player.forget(track)
            library.delete(track)
        }
        measure()
    }
}

struct AboutView: View {
    @Environment(Router.self) private var router

    private static let credits: [(name: String, by: String, link: String)] = [
        ("Mochy Music", "realidkroo. The design and the logo come from here", "https://github.com/realidkroo/Mochy-Music"),
        ("ViviMusic", "vivizzz007", "https://github.com/vivizzz007/vivi-music"),
        ("Metrolist", "Mostafa Alagamy", "https://github.com/MetrolistGroup/Metrolist"),
        ("InnerTune", "Zion Huang", "https://github.com/z-huang/InnerTune"),
        ("SimpMusic", "maxrave-dev", "https://github.com/maxrave-dev/SimpMusic"),
        ("RiMusic", "fast4x", "https://github.com/fast4x/RiMusic"),
        ("ArchiveTune", "Rukamori", "https://github.com/rukamori/ArchiveTune"),
        ("Tryptify", "tryptz", "https://github.com/tryptz/Tryptify"),
    ]

    var body: some View {
        PlainPage(title: "About") {
            VStack(alignment: .leading, spacing: 12) {
                Image("mochyMark").resizable().scaledToFit().frame(height: 48).foregroundStyle(.white).accessibilityHidden(true)
                Text("An unofficial iPhone version of the Mochy Music interface, made for personal, non-commercial use. It is not made or approved by Mochy's authors.")
                    .type(14, .medium, em: -0.02).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, Theme.pageInset).padding(.bottom, 26)

            SettingsCard(title: "Credits") {
                ForEach(Self.credits, id: \.name) { credit in
                    Link(destination: URL(string: credit.link)!) { row(credit.name, credit.by) }
                }
            }
            SettingsCard(title: "Also used") {
                row("Online music", "Audius, audius.co. The songs belong to the artists who share them there")
                row("Lyrics", "LRCLIB, lrclib.net")
                row("Inter typeface", "Copyright 2016 The Inter Project Authors")
            }
            SettingsCard(title: "Licences") {
                licence("GNU General Public License 3", "This app and the projects above", "LICENSE")
                licence("SIL Open Font License 1.1", "Inter", "OFL.txt")
            }
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        SettingsRow(icon: "music.note", title: title, detail: detail) { EmptyView() }
    }

    private func licence(_ title: String, _ detail: String, _ file: String) -> some View {
        Button { router.open(.licence(file)) } label: {
            SettingsRow(icon: "doc.text.fill", title: title, detail: detail) {
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(.white.opacity(0.35))
            }
        }
        .buttonStyle(RowPress(corner: 20, spill: 0))
    }
}

struct LicencePage: View {
    let file: String
    var body: some View {
        PlainPage(title: "Licence") {
            // One Text per paragraph, because a single one this long is too tall to draw.
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, text in
                    Text(text).font(.system(size: 12, design: .monospaced)).foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private var paragraphs: [String] {
        guard let url = Bundle.main.url(forResource: file, withExtension: nil), let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ["The licence text is missing from this build. Read it at gnu.org/licenses/gpl-3.0 and openfontlicense.org."]
        }
        return text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
    }
}
