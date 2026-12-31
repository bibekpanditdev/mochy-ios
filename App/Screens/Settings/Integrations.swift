import SwiftUI

/// Source: IntegrationsScreen.kt. Plain icons stand in for the services' own logos.
struct IntegrationsView: View {
    @Environment(Router.self) private var router
    @State private var connected = APIKey.listenBrainz.read() != nil
    private let rpc = DiscordRPC.shared
    private let scrobbler = ScrobbleManager.shared
    private let ytAccount = YouTubeAccount.shared
    private let spotify = SpotifyIntegration.shared
    private let apple = AppleMusicIntegration.shared
    private let navidrome = NavidromeStore.shared

    var body: some View {
        SettingsPage(title: "Integrations") { _ in
            VStack(spacing: 9) {
                Button { Haptic.tap(); router.sheet = .youTubeAccount } label: {
                    face("YouTube Music", ytAccount.signedIn ? "Signed in · \(ytAccount.accountName)" : "Sign in to fix bot checks & import Liked Music", "play.fill", 0xE5241B)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("YouTube Music").accessibilityIdentifier("open-youtube-account")
                Button { Haptic.tap(); router.sheet = .spotify } label: {
                    face("Spotify", spotify.signedIn ? "Connected · \(spotify.accountName)" : "Sign in to import Spotify playlists & liked songs", "music.note.list", 0x1DB954)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Spotify").accessibilityIdentifier("open-spotify")
                Button { Haptic.tap(); router.sheet = .appleMusic } label: {
                    face("Apple Music", apple.signedIn ? apple.statusLabel : "Sign in to import Apple Music playlists & library", "applelogo", 0xFA243C)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Apple Music").accessibilityIdentifier("open-apple-music")
                Button { Haptic.tap(); router.sheet = .navidrome } label: {
                    face("Navidrome", navidrome.configured ? navidrome.statusLabel : "Connect your Navidrome / OpenSubsonic server", "server.rack", 0x2F6BE4)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Navidrome").accessibilityIdentifier("open-navidrome")
                Button { Haptic.tap(); router.sheet = .discord } label: {
                    face("Discord", discordDetail, "bubble.left.and.bubble.right.fill", 0x5865F2)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Discord").accessibilityIdentifier("open-discord")
                Button { Haptic.tap(); router.sheet = .scrobble(.lastFm) } label: {
                    face("Last.fm", scrobbleDetail(.lastFm), "antenna.radiowaves.left.and.right", 0xBA0000)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Last.fm").accessibilityIdentifier("open-lastfm")
                Button { Haptic.tap(); router.sheet = .scrobble(.libreFm) } label: {
                    face("Libre.fm", scrobbleDetail(.libreFm), "dot.radiowaves.left.and.right", 0x8E1B1B)
                }
                .buttonStyle(PressBounce(scale: 0.98)).id("Libre.fm").accessibilityIdentifier("open-librefm")
                Button { Haptic.tap(); router.sheet = .listenBrainz } label: { face("ListenBrainz", connected ? "Connected" : "ListenBrainz scrobbling", "waveform.path.ecg", 0xEB743B) }
                    .buttonStyle(PressBounce(scale: 0.98)).id("ListenBrainz").accessibilityIdentifier("open-listenbrainz")
                Button { Haptic.tap(); router.open(.setting(.storage)) } label: { face("Backup", "Keep your library and stats safe in your own cloud", "icloud.and.arrow.up.fill", 0x2F6BE4) }
                    .buttonStyle(PressBounce(scale: 0.98)).id("Backup").accessibilityHint("Opens Storage, where a backup goes to Files or iCloud Drive")
            }
        }
        .onChange(of: router.sheet == nil) {
            connected = APIKey.listenBrainz.read() != nil
            scrobbler.refreshState()
            ytAccount.refresh()
            spotify.refresh()
            apple.refresh()
            navidrome.refresh()
        }
    }

    private var discordDetail: String {
        if rpc.signedIn { return "\(rpc.profile?.displayName ?? "Connected") · \(rpc.connection.rawValue)" }
        return "Rich Presence over Gateway v9"
    }

    private func scrobbleDetail(_ service: ScrobbleService) -> String {
        if let user = scrobbler.username(for: service), scrobbler.isConnected(service) {
            return "Connected as \(user)"
        }
        return "\(service.rawValue) scrobbling & Now Playing"
    }

    private func face(_ name: String, _ detail: String, _ symbol: String, _ color: UInt32) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 33, height: 33).background(Color(hex: color), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).type(15, .semibold, em: 0).foregroundStyle(.white)
                Text(detail).type(11, .regular, em: 0).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(height: 62).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 18)).contentShape(Rectangle())
    }
}

struct ListenBrainzSheet: View {
    @State private var token = ""
    @State private var connected = APIKey.listenBrainz.read() != nil
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        SheetFrame(title: "ListenBrainz") {
            Text(connected ? "Songs you hear for half their length, or for four minutes, are sent to your ListenBrainz profile." : "An open, free diary of what you listen to. Paste the user token from your ListenBrainz settings. It stays in this iPhone's Keychain.")
                .type(14, .medium, em: -0.02).foregroundStyle(.white.opacity(0.7)).padding(.bottom, 14)
            if let note { Text(note).type(13, .semibold, em: -0.02).foregroundStyle(connected ? .white : Color(hex: 0xFF6961)).padding(.bottom, 10) }
            if connected {
                WideButton(title: "Disconnect", dark: true, red: true) { APIKey.listenBrainz.save(""); connected = false; note = nil }
            } else {
                SecureField("Paste the token", text: $token).type(15, .medium, em: -0.02).foregroundStyle(.white).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 18).frame(height: 50).background(.white.opacity(0.08), in: Capsule()).padding(.bottom, 10)
                WideButton(title: busy ? "Checking…" : "Connect", action: connect).disabled(busy || token.isEmpty).padding(.bottom, 10)
                if let link = URL(string: "https://listenbrainz.org/settings/") {
                    Link(destination: link) { Text("Get my token").type(15, .semibold, em: -0.03).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(.white.opacity(0.06), in: Capsule()) }
                }
            }
        }
    }

    private func connect() {
        let text = token.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        Task {
            do {
                let name = try await ListenBrainz.user(text)
                guard APIKey.listenBrainz.save(text) else { throw ListenBrainz.Failure(errorDescription: "The Keychain did not accept the token.") }
                connected = true; note = "Connected as \(name)"
            } catch { note = error.localizedDescription }
            busy = false
        }
    }
}

struct ScrobbleSheet: View {
    let service: ScrobbleService
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = APIKey.lastFmKey.read() ?? ""
    @State private var apiSecret = APIKey.lastFmSecret.read() ?? ""
    @State private var busy = false
    @State private var note: String?
    private let manager = ScrobbleManager.shared
    private let prefs = Prefs.shared

    var body: some View {
        let connected = manager.isConnected(service)
        SheetFrame(title: service.rawValue) {
            Text(connected
                 ? "Signed in as \(manager.username(for: service) ?? "account"). Songs heard for half their length or 4 minutes are scrobbled, with offline retry queueing."
                 : "Scrobble plays, update Now Playing, and sync loved songs with \(service.rawValue). Your password is never stored — only the session key stays in this iPhone's Keychain.")
                .type(13.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.7)).padding(.bottom, 14)

            if let note {
                Text(note).type(13, .semibold).foregroundStyle(connected ? .white : Color(hex: 0xFF6961)).padding(.bottom, 10)
            }

            if connected {
                VStack(spacing: 10) {
                    toggle("Enable \(service.rawValue) scrobbling", service.enabledPref)
                    toggle("Sync liked songs (track.love)", .lastFmLoveSync)
                    if manager.pendingCount > 0 {
                        WideButton(title: "Flush \(manager.pendingCount) queued scrobbles", dark: true) {
                            Task { await manager.flushPending(for: service) }
                        }
                    }
                    WideButton(title: "Sign out", dark: true, red: true) {
                        manager.signOut(service)
                        note = nil
                    }
                }
            } else {
                VStack(spacing: 10) {
                    field("Username", text: $username, secure: false)
                    field("Password", text: $password, secure: true)
                    if service == .lastFm && !ScrobbleManager.hasBundledLastFmCredentials {
                        field("Last.fm API Key", text: $apiKey, secure: false)
                        field("Last.fm Shared Secret", text: $apiSecret, secure: true)
                        Text("Last.fm's API requires an app API key & secret (or set LASTFM_API_KEY / LASTFM_SECRET in GitHub Actions Secrets when building). Libre.fm works with just username & password — no API key.")
                            .type(12, .medium).foregroundStyle(.white.opacity(0.55)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                    }
                    WideButton(title: busy ? "Signing in…" : "Sign in", action: signIn)
                        .disabled(busy || username.isEmpty || password.isEmpty)
                    if service != .lastFm || !ScrobbleManager.hasBundledLastFmCredentials {
                        Link(destination: service.registerURL) {
                            Text(service == .lastFm ? "Get a free Last.fm API key" : "Create a Libre.fm account")
                                .type(15, .semibold, em: -0.03).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(.white.opacity(0.06), in: Capsule())
                        }
                    }
                }
            }
        }
    }

    private func field(_ prompt: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure {
                SecureField(prompt, text: text)
            } else {
                TextField(prompt, text: text)
            }
        }
        .type(15, .medium, em: -0.02).foregroundStyle(.white)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .padding(.horizontal, 18).frame(height: 50)
        .background(.white.opacity(0.08), in: Capsule())
    }

    private func toggle(_ title: String, _ pref: Pref) -> some View {
        Button { Haptic.tick(); prefs.set(pref, !prefs.on(pref)) } label: {
            HStack {
                Text(title).type(14, .semibold).foregroundStyle(.white)
                Spacer()
                MochySwitch(on: prefs.on(pref))
            }
            .padding(14).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private func signIn() {
        busy = true
        note = nil
        Task {
            do {
                let name = try await manager.signIn(service: service, username: username, password: password, apiKey: apiKey, secret: apiSecret)
                password = ""
                note = "Connected as \(name)"
            } catch {
                note = error.localizedDescription
            }
            busy = false
        }
    }
}
