import SwiftUI

/// Discord Rich Presence setup, live preview card, and template controls.
struct DiscordSettingsSheet: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var clientID = DiscordRPC.shared.clientID()
    @State private var tokenInput = ""
    @State private var detailsText = Pref.discordDetails.text
    @State private var stateText = Pref.discordState.text
    @State private var busy = false

    private let rpc = DiscordRPC.shared
    private let prefs = Prefs.shared

    var body: some View {
        SheetFrame(title: "Discord Rich Presence") {
            statusCard.padding(.bottom, 16)
            if rpc.signedIn {
                previewCard.padding(.bottom, 16)
                controlsSection.padding(.bottom, 16)
                WideButton(title: "Disconnect Discord", dark: true, red: true) {
                    rpc.signOut()
                    router.say("Disconnected from Discord")
                }
            } else {
                authSection
            }
            if let err = rpc.lastError {
                Text(err).type(12.5, .medium).foregroundStyle(Color(hex: 0xFF6961)).padding(.top, 10)
            }
        }
        .onChange(of: detailsText) { _, val in prefs.set(.discordDetails, val); rpc.settingsChanged() }
        .onChange(of: stateText) { _, val in prefs.set(.discordState, val); rpc.settingsChanged() }
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Circle().fill(Color(hex: statusHex)).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(rpc.signedIn ? (rpc.profile?.displayName ?? "Connected") : "Not connected").type(15, .bold).foregroundStyle(.white)
                Text("Gateway: \(rpc.connection.rawValue)").type(12, .medium).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            if rpc.signedIn {
                Button {
                    Haptic.tick()
                    prefs.set(.discordEnabled, !prefs.on(.discordEnabled))
                    rpc.settingsChanged()
                } label: {
                    MochySwitch(on: prefs.on(.discordEnabled))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
    }

    private var statusHex: UInt32 {
        switch rpc.connection {
        case .live: 0x34C759
        case .connecting, .retrying: 0xF2C94C
        case .idle: 0x5865F2
        case .off: 0x6E6E72
        }
    }

    private var previewCard: some View {
        let preview = rpc.currentPreview ?? DiscordRPC.Activity.build(
            track: player.current ?? Track(id: "p", title: "Paper Lanterns", artist: "Mira Sol", album: "Harbor Nights", duration: 214, source: .demo),
            isPlaying: true, position: 64, rate: 1
        )
        return VStack(alignment: .leading, spacing: 10) {
            Text(preview.kind.uppercased() + " TO MOCHY").type(10.5, .bold).foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 12) {
                CoverImage(player.current?.cover ?? .generated("Paper Lanterns"))
                    .frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    if let d = preview.details { Text(d).type(14.5, .bold).foregroundStyle(.white).lineLimit(1) }
                    if let s = preview.state { Text(s).type(12.5, .medium).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
                    if let a = preview.largeText { Text(a).type(11.5, .medium).foregroundStyle(.white.opacity(0.5)).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            if !preview.buttons.isEmpty {
                HStack(spacing: 8) {
                    ForEach(preview.buttons, id: \.label) { btn in
                        Text(btn.label).type(12, .semibold).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(14).background(Color(hex: 0x202225), in: RoundedRectangle(cornerRadius: 18))
    }

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Activity type").type(14, .semibold).foregroundStyle(.white)
                Spacer()
                Segments(names: ["Listening", "Playing"], selected: prefs.text(.discordKind) == "Playing" ? "Playing" : "Listening") {
                    prefs.set(.discordKind, $0)
                    rpc.settingsChanged()
                }
                .frame(width: 170, height: 34)
            }
            .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

            toggleRow("Clear status when paused", .discordClearOnPause)
            toggleRow("Show progress timestamps", .discordTimestamps)
            toggleRow("Show action buttons", .discordButtons)

            VStack(alignment: .leading, spacing: 6) {
                Text("Details template ({title}, {artist}, {album}, {format})").type(11.5, .medium).foregroundStyle(.white.opacity(0.55))
                TextField("{title}", text: $detailsText).type(14, .medium).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.08), in: Capsule())
                Text("State template").type(11.5, .medium).foregroundStyle(.white.opacity(0.55)).padding(.top, 4)
                TextField("by {artist}", text: $stateText).type(14, .medium).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.08), in: Capsule())
            }
        }
    }

    private func toggleRow(_ title: String, _ pref: Pref) -> some View {
        Button {
            Haptic.tick()
            prefs.set(pref, !prefs.on(pref))
            rpc.settingsChanged()
        } label: {
            HStack {
                Text(title).type(14, .semibold).foregroundStyle(.white)
                Spacer()
                MochySwitch(on: prefs.on(pref))
            }
            .padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var authSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect over Discord Gateway v9 using OAuth2 PKCE (with your own Discord App Client ID and redirect `mochy-socials://signed-in`), or paste a Discord OAuth Bearer token directly. Tokens stay in this iPhone's Keychain.")
                .type(13, .medium).foregroundStyle(.white.opacity(0.68))

            Text("Discord Application Client ID").type(12, .semibold).foregroundStyle(.white.opacity(0.6))
            TextField("Application ID (e.g. 123456789012345678)", text: $clientID)
                .type(14, .medium).foregroundStyle(.white).keyboardType(.numberPad)
                .padding(.horizontal, 16).frame(height: 46).background(.white.opacity(0.08), in: Capsule())

            WideButton(title: busy ? "Opening Discord…" : "Sign in with Discord OAuth2") {
                rpc.saveClientID(clientID)
                busy = true
                Task { await rpc.signInWithOAuth(); busy = false }
            }
            .disabled(busy || clientID.trimmingCharacters(in: .whitespaces).isEmpty)

            Text("Or paste token").type(12, .semibold).foregroundStyle(.white.opacity(0.6)).padding(.top, 8)
            SecureField("Bearer … or token", text: $tokenInput)
                .type(14, .medium).foregroundStyle(.white).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(height: 46).background(.white.opacity(0.08), in: Capsule())

            WideButton(title: busy ? "Connecting…" : "Connect with token", dark: true) {
                rpc.saveClientID(clientID)
                busy = true
                Task { await rpc.signInWithToken(tokenInput); busy = false }
            }
            .disabled(busy || tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}
