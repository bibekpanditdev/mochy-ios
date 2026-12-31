import SwiftUI

/// Source: IntegrationsScreen.kt. Plain icons stand in for the services' own logos.
struct IntegrationsView: View {
    @Environment(Router.self) private var router
    @State private var connected = APIKey.listenBrainz.read() != nil

    var body: some View {
        SettingsPage(title: "Integrations") { _ in
            VStack(spacing: 9) {
                row("YouTube Music", "Sync likes, library, playlists and history", "play.fill", 0xE5241B, "This needs a Google sign-in that YouTube gives only to its own apps, so it's left out.")
                row("Discord", "Rich Presence", "bubble.left.and.bubble.right.fill", 0x5865F2, "Discord shows only what its own iPhone app reports, so another app can't set your status.")
                row("Last.fm", "Last.fm scrobbling", "antenna.radiowaves.left.and.right", 0xBA0000, "Last.fm needs a key made for this app and your password, so it's left out. ListenBrainz does the same with one token.")
                row("Libre.fm", "Libre.fm scrobbling", "dot.radiowaves.left.and.right", 0x8E1B1B, "Libre.fm needs your password, so it's left out. ListenBrainz does the same with one token.")
                Button { Haptic.tap(); router.sheet = .listenBrainz } label: { face("ListenBrainz", connected ? "Connected" : "ListenBrainz scrobbling", "waveform.path.ecg", 0xEB743B) }
                    .buttonStyle(PressBounce(scale: 0.98)).id("ListenBrainz").accessibilityIdentifier("open-listenbrainz")
                Button { Haptic.tap(); router.open(.setting(.storage)) } label: { face("Backup", "Keep your library and stats safe in your own cloud", "icloud.and.arrow.up.fill", 0x2F6BE4) }
                    .buttonStyle(PressBounce(scale: 0.98)).id("Backup").accessibilityHint("Opens Storage, where a backup goes to Files or iCloud Drive")
            }
        }
        .onChange(of: router.sheet == nil) { connected = APIKey.listenBrainz.read() != nil }
    }

    private func row(_ name: String, _ detail: String, _ symbol: String, _ color: UInt32, _ why: String) -> some View {
        Button { Haptic.tap(); router.say(why) } label: { face(name, detail, symbol, color) }.buttonStyle(PressBounce(scale: 0.98)).opacity(0.38).id(name).accessibilityHint(why)
    }

    private func face(_ name: String, _ detail: String, _ symbol: String, _ color: UInt32) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 33, height: 33).background(Color(hex: color), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).type(15, .bold, em: -0.03).foregroundStyle(.white)
                Text(detail).type(11.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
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
