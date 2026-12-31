import AVKit
import SwiftUI

/// A person or project Mochy thanks, with their GitHub picture.
private struct Credit: Identifiable {
    var id: String { name }
    let name: String, detail: String, user: String, link: String
}

/// The app, the people who made Mochy and the licences. Source: AboutSheet.kt.
struct ContributorsSheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private static let bases = [
        Credit(name: "vivizzz007", detail: "Vivimusic dev, The base of Mochy", user: "vivizzz007", link: "https://github.com/vivizzz007/vivi-music"),
        Credit(name: "Mostafa Alagamy", detail: "Metrolist dev, The base of vivimusic too", user: "mostafaalagamy", link: "https://github.com/MetrolistGroup/Metrolist"),
        Credit(name: "Zion Huang", detail: "InnerTune, where Metrolist began", user: "z-huang", link: "https://github.com/z-huang/InnerTune"),
    ]
    private static let more = [
        Credit(name: "maxrave-dev", detail: "SimpMusic", user: "maxrave-dev", link: "https://github.com/maxrave-dev/SimpMusic"),
        Credit(name: "Rukamori", detail: "ArchiveTune · design & architecture inspiration", user: "rukamori", link: "https://github.com/rukamori/ArchiveTune"),
        Credit(name: "fast4x", detail: "RiMusic", user: "fast4x", link: "https://github.com/fast4x/RiMusic"),
        Credit(name: "tranxuanthang", detail: "LRCLIB · synchronized LRC lyrics provider", user: "tranxuanthang", link: "https://github.com/tranxuanthang/lrclib"),
        Credit(name: "w4v", detail: "lrc.red · lyrics timed word by word", user: "", link: "https://lrc.red"),
        Credit(name: "Ibra Al Tabian", detail: "LyricsPlus · open source lyrics server", user: "ibratabian17", link: "https://github.com/ibratabian17/LyricsPlus"),
        Credit(name: "Boidushya", detail: "Better Lyrics API · synced syllable lyrics", user: "boidushya", link: "https://github.com/better-lyrics/api"),
        Credit(name: "Unison's community", detail: "Unison · lyrics people wrote down and voted on", user: "better-lyrics", link: "https://unison.betterlyrics.org"),
        Credit(name: "MetrolistGroup", detail: "InnerTubeX · the way to YouTube Music's songs", user: "MetrolistGroup", link: "https://github.com/MetrolistGroup/innertubex"),
        Credit(name: "Jaakko Pasanen", detail: "AutoEq · headphone equalizer database", user: "jaakkopasanen", link: "https://github.com/jaakkopasanen/AutoEq"),
        Credit(name: "James Fung", detail: "JamesDSP · sound effects", user: "james34602", link: "https://github.com/james34602/JamesDSPManager"),
        Credit(name: "Tim Schneeberger", detail: "JDSP4Linux & RootlessJamesDSP", user: "ThePBone", link: "https://github.com/Audio4Linux/JDSP4Linux"),
        Credit(name: "tryptz", detail: "Tryptify · mixer, FX chain and decay graph inspiration", user: "tryptz", link: "https://github.com/tryptz/Tryptify"),
        Credit(name: "Audius", detail: "The open catalogue behind Home, moods and genres. The songs belong to their artists", user: "AudiusProject", link: "https://audius.co"),
        Credit(name: "Monochrome", detail: "Lossless FLAC streaming & custom server protocol", user: "", link: "https://monochrome.tf"),
    ]

    var body: some View {
        SheetFrame {
            Image("mochyMark").resizable().scaledToFit().frame(height: 46).foregroundStyle(.white).padding(.bottom, 16).accessibilityHidden(true)
            Text("Mochy Music is a music app but\nkinda cool.").type(24, .bold, em: -0.04).foregroundStyle(.white)
            Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") for iPhone. An unofficial iPhone version of Mochy Music's interface, made for personal, non-commercial use. It is not made or approved by Mochy's authors, whose design, logo and drawings it uses under the GPL.")
                .type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 8)
            title("Meet the lead dev")
            person(Credit(name: "Roo", detail: "realidkroo · made Mochy Music", user: "realidkroo", link: "https://github.com/realidkroo/Mochy-Music"))
            person(Credit(name: "Key", detail: "realkeichi", user: "realkeichi", link: "https://github.com/realkeichi"))
            title("We wont exist without these guys")
            ForEach(Self.bases, content: person)
            title("Credits")
            ForEach(Self.more, content: person)
            title("License")
            licence("GNU General Public License v3.0", "This app, Mochy with its icons and drawings, and the projects it comes from", "LICENSE")
            licence("SIL Open Font License 1.1", "Inter · Copyright 2016 The Inter Project Authors", "OFL.txt")
            if let link = URL(string: "https://github.com/bibekpanditdev/mochy-ios") {
                Link(destination: link) { Text("View on GitHub →").type(15, .semibold, em: -0.03).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(.white.opacity(0.08), in: Capsule()) }.padding(.top, 8)
            }
            WideButton(title: "Done") { dismiss() }.padding(.top, 10)
        }
    }

    private func title(_ text: String) -> some View { Text(text).type(17, .bold, em: -0.03).foregroundStyle(.white).padding(.top, 26).padding(.bottom, 12).accessibilityAddTraits(.isHeader) }

    private func person(_ credit: Credit) -> some View {
        Link(destination: URL(string: credit.link)!) {
            HStack(spacing: 12) {
                CoverImage(.remote(URL(string: "https://github.com/\(credit.user).png?size=160")!)).frame(width: 42, height: 42).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(credit.name).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                    Text(credit.detail).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
        }
        .padding(.bottom, 8)
    }

    private func licence(_ name: String, _ detail: String, _ file: String) -> some View {
        ChoiceRow(title: name, detail: detail, chosen: false) { dismiss(); router.open(.licence(file)) }.accessibilityIdentifier("licence-" + file)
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

/// Source: DonateSheet.kt. The links are those of Mochy's makers.
struct SupportSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SheetFrame {
            Image("mochy/donate_character").resizable().scaledToFit().frame(maxWidth: 230).frame(maxWidth: .infinity).padding(.bottom, -18).accessibilityHidden(true)
            Text("Arigatou! :3").type(36, .bold, em: -0.035).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            Text("Here’s a way to support and donate to us!").type(14, .bold, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 4).padding(.bottom, 24)
            row("Support us on Ko-fi", nil, "cup.and.saucer.fill", "https://ko-fi.com/realidkroo")
            row("Support us on SociaBuzz", "Recommended for some SEA and LATAM countries", "link", "https://sociabuzz.com/realidkroo/tribe")
            row("Support us on Buy Me a Coffee", nil, "mug.fill", "https://buymeacoffee.com/realkeichii")
            Text("your donation, no matter how small it is, will always be very very useful for us :3").type(14, .bold, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 14)
            Text("These links go to the makers of the original Mochy Music.").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.45)).padding(.top, 8).padding(.bottom, 18)
            WideButton(title: "what no i dont want to", dark: true) { dismiss() }
        }
    }

    private func row(_ title: String, _ detail: String?, _ symbol: String, _ link: String) -> some View {
        Link(destination: URL(string: link)!) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).frame(width: 34, height: 34).background(.white, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).type(15, .semibold, em: -0.03).foregroundStyle(.white)
                    if let detail { Text(detail).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).frame(minHeight: 54).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(.bottom, 10)
    }
}

/// Source: ui/screens/devices/DeviceIntegrationSheet.kt. iPhone's own way to other devices is AirPlay.
struct DevicesSheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var route = AudioRoute.now()

    var body: some View {
        SheetFrame {
            Text("Device integration").type(24, .bold, em: -0.04).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
            Text("Play on your speakers, TV, headphones and car. Mochy on Android also links phones and computers with each other. That needs Mochy on both, and it can't talk to this app.")
                .type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 8).padding(.bottom, 22)
            Text("My devices").type(15, .bold, em: -0.03).foregroundStyle(.white).padding(.bottom, 10)
            HStack(spacing: 12) {
                Ic(route.external ? "headset_applemusic" : "smartphone", 20).frame(width: 40, height: 40).background(.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 2) { Text(route.name).type(15, .semibold, em: -0.03); Text("\(route.kind) · playing here").type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)) }
                Spacer()
            }
            .foregroundStyle(.white).padding(14).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20)).padding(.bottom, 10)
            AirPlayButton().frame(height: 52).frame(maxWidth: .infinity).background(.white.opacity(0.06), in: Capsule())
                .overlay { Text("Add more devices here").type(15, .semibold, em: -0.03).foregroundStyle(.white).allowsHitTesting(false).accessibilityHidden(true) }
            Text("Options").type(15, .bold, em: -0.03).foregroundStyle(.white).padding(.top, 24).padding(.bottom, 10)
            ForEach(["Stay reachable in the background", "Show my devices in the player menu"], id: \.self) { name in
                Button { Haptic.tap(); dismiss(); router.say("This belongs to linking phones that both run Mochy for Android.") } label: {
                    HStack { Text(name).type(15, .semibold, em: -0.03).foregroundStyle(.white); Spacer(); MochySwitch(on: false) }.padding(14).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(PressBounce(scale: 0.98)).opacity(0.38).padding(.bottom, 8)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in route = AudioRoute.now() }
    }
}

/// Apple's own list of speakers. Its button is drawn by the app, so the system's icon is clear.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.accessibilityLabel = "Choose a speaker"
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Source: the Socials page of the recording.
struct SocialsView: View {
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    private let rpc = DiscordRPC.shared
    private static let whyRooms = "Listen Together rooms use Mochy Android's private relay server, which only talks to the Android build."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RoundIcon(icon: "arrow_back_ios", label: "Back") { router.close() }.accessibilityIdentifier("back").padding(.bottom, 16)
                HStack {
                    Text("Socials").type(34, .bold).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { Haptic.tap(); router.say("Discord tokens and API keys stay in this iPhone's Keychain only.") } label: {
                        Text("Privacy policies").type(13, .semibold, em: -0.03).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 14).frame(height: 34).background(Color(hex: 0x232325), in: Capsule())
                    }
                    .buttonStyle(PressBounce())
                }
                .padding(.bottom, 26)
                Button { Haptic.tap(); router.sheet = .discord } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 22)).foregroundStyle(Color(hex: 0x5865F2))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rpc.signedIn ? (rpc.profile?.displayName ?? "Discord connected") : "Login and connect with Discord").type(16, .semibold, em: -0.03)
                            Text(rpc.signedIn ? "Rich Presence · \(rpc.connection.rawValue)" : "OAuth2 PKCE or Gateway token").type(12, .medium).foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 78).background(Color(hex: 0x232325), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(PressBounce(scale: 0.98)).foregroundStyle(.white)
                Button { Haptic.tap(); router.sheet = .discord } label: {
                    Text(rpc.signedIn ? "Rich Presence settings" : "Paste a token").type(13, .semibold, em: -0.03).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 34).background(Color(hex: 0x232325), in: Capsule())
                }
                .buttonStyle(PressBounce()).padding(.vertical, 12)

                Group {
                    Text("or listen together").type(13, .medium, em: -0.02).padding(.bottom, 12)
                    HStack(spacing: 12) { ForEach(["by 3rd party server", "local"], id: \.self) { name in
                        blocked { HStack(spacing: 12) { Ic("connect_people", 22); Text(name).type(14, .semibold, em: -0.03).multilineTextAlignment(.leading) }.frame(maxWidth: .infinity, minHeight: 70).background(Color(hex: 0x232325), in: RoundedRectangle(cornerRadius: 16)) }
                    } }
                }
                .foregroundStyle(.white).opacity(0.38)
            }
            .padding(.horizontal, 20).padding(.top, screen.top + 12)
        }
        .clearsBars().ignoresSafeArea(edges: .top).background(.black)
    }

    private func blocked<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        Button { Haptic.tap(); router.say(Self.whyRooms) } label: { label() }.buttonStyle(PressBounce(scale: 0.98)).accessibilityHint(Self.whyRooms)
    }
}

/// Source: Chy'Logs. Capitals and a fixed-width font, like a till receipt.
struct LogsView: View {
    private let prefs = Prefs.shared
    private let log = Log.shared

    var body: some View {
        let info = Bundle.main.infoDictionary
        SettingsPage(title: "Chy’Logs") { _ in
            part("App info", ["VERSION \(info?["CFBundleShortVersionString"] as? String ?? "?")", "BUILD #\(info?["CFBundleVersion"] as? String ?? "?")"])
            part("Device", ["MODEL \(UIDevice.current.model.uppercased())", "IOS \(UIDevice.current.systemVersion)"])
            heading("What to write down")
            card {
                line("PLAYBACK", prefs.on(.logPlayback)) { prefs.set(.logPlayback, !Pref.logPlayback.on) }
                line("WHOLE APP", prefs.on(.logApp)) { prefs.set(.logApp, !Pref.logApp.on) }
                Text("KEPT ON THIS IPHONE ONLY").font(mono(11)).foregroundStyle(.white.opacity(0.45)).padding(.top, 4)
            }
            heading("Logs")
            card {
                if log.lines.isEmpty { Text("NOTHING YET").font(mono(13)).foregroundStyle(.white.opacity(0.5)) }
                ForEach(log.lines.suffix(100).reversed()) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.kind.rawValue)  \(item.date.formatted(date: .numeric, time: .standard))").font(mono(10)).foregroundStyle(.white.opacity(0.45))
                        Text(item.text).font(mono(12)).foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
            if !log.lines.isEmpty {
                ShareLink(item: log.text) { Text("SHARE").font(mono(14)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: 0x1C1C1E), in: Capsule()) }.padding(.top, 16)
                Button { Haptic.tap(); log.clear() } label: { Text("CLEAR ALL").font(mono(14)).foregroundStyle(Color(hex: 0xFF5D73)).frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: 0x1C1C1E), in: Capsule()) }.buttonStyle(PressBounce(scale: 0.98)).padding(.top, 9)
            }
        }
    }

    private func mono(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
    private func heading(_ text: String) -> some View { Text(text).type(15, .bold, em: -0.03).foregroundStyle(.white).padding(.top, 22).padding(.bottom, 10) }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 20))
    }
    private func part(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) { heading(title); card { ForEach(lines, id: \.self) { Text($0).font(mono(13)).foregroundStyle(.white.opacity(0.85)) } } }
    }
    private func line(_ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); action() } label: { HStack { Text(name); Spacer(); Text(on ? "ON" : "OFF").opacity(on ? 1 : 0.45) }.font(mono(13)).foregroundStyle(.white).frame(minHeight: 30).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityAddTraits(.isToggle)
    }
}

/// How Mochy's own project is doing, from GitHub. Source: DevPlaygroundScreen.kt.
struct PlaygroundView: View {
    @State private var numbers: [String: Int] = [:]
    @State private var problem: String?

    var body: some View {
        SettingsPage(title: "Developer playground") { _ in
            card("Since this build", "What happened to Mochy since this app was built", ["New reported issues", "New resolved issues"])
            card("In total", nil, ["Reported issues", "Resolved issues"]).padding(.top, 12)
            if let problem { Text(problem).type(13, .medium, em: -0.02).foregroundStyle(.white.opacity(0.6)).padding(.top, 14) }
            if let link = URL(string: "https://github.com/realidkroo/Mochy-Music") {
                Link(destination: link) { Text("Mochy Music github →").type(15, .semibold, em: -0.03).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Color(hex: 0x1C1C1E), in: Capsule()) }.padding(.top, 18)
            }
        }
        .task { await load() }
    }

    private func card(_ title: String, _ detail: String?, _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).type(17, .bold, em: -0.03)
            if let detail { Text(detail).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)) }
            HStack(alignment: .top) {
                ForEach(names, id: \.self) { name in
                    VStack(alignment: .leading, spacing: 2) { Text(numbers[name].map(String.init) ?? "–").type(32, .bold); Text(name).type(12, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)) }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 8)
        }
        .foregroundStyle(.white).padding(18).background(Color(hex: 0x131315), in: RoundedRectangle(cornerRadius: 24))
    }

    private func load() async {
        guard !Pref.offline.on else { return problem = "Offline mode is on." }
        let built = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        let day = built.formatted(.iso8601.year().month().day())
        do {
            for (name, filter) in [("Reported issues", ""), ("Resolved issues", "+state:closed"), ("New reported issues", "+created:>=\(day)"), ("New resolved issues", "+closed:>=\(day)")] {
                numbers[name] = try await count(filter)
            }
        } catch { if !Task.isCancelled { problem = "GitHub didn't answer. \(error.localizedDescription)" } }
    }

    private func count(_ filter: String) async throws -> Int {
        struct Reply: Decodable { var total_count: Int }
        let url = URL(string: "https://api.github.com/search/issues?per_page=1&q=repo:realidkroo/Mochy-Music+type:issue\(filter)".replacingOccurrences(of: ">", with: "%3E"))!
        return try JSONDecoder().decode(Reply.self, from: await URLSession.shared.data(from: url).0).total_count
    }
}
