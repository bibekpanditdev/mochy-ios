import SwiftUI
import WebKit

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
    @State private var showingWebLogin = false
    @State private var showAdvanced = false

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
        .sheet(isPresented: $showingWebLogin) {
            DiscordWebLoginSheet { capturedToken in
                busy = true
                Task {
                    await rpc.signInWithToken(capturedToken)
                    busy = false
                    if rpc.signedIn { router.say("Connected to Discord") }
                }
            }
        }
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
            Text("Sign in to your Discord account directly — no API key or Developer Portal app required. Your session stays in this iPhone's Keychain only.")
                .type(13, .medium).foregroundStyle(.white.opacity(0.68))

            if !DiscordRPC.bundledClientID.isEmpty {
                WideButton(title: busy ? "Opening Discord…" : "Sign in with Discord") {
                    busy = true
                    Task { await rpc.signInWithOAuth(); busy = false }
                }
                .disabled(busy)
            } else {
                WideButton(title: busy ? "Connecting…" : "Sign in with Discord") {
                    showingWebLogin = true
                }
                .disabled(busy)
            }

            Button {
                Haptic.tick()
                withAnimation(Motion.fade) { showAdvanced.toggle() }
            } label: {
                HStack {
                    Text("Advanced (paste token or custom OAuth2 app)").type(12.5, .semibold).foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            if showAdvanced {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Paste Discord token").type(12, .semibold).foregroundStyle(.white.opacity(0.6))
                    SecureField("Token or Bearer …", text: $tokenInput)
                        .type(14, .medium).foregroundStyle(.white).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(height: 46).background(.white.opacity(0.08), in: Capsule())

                    WideButton(title: busy ? "Connecting…" : "Connect with token", dark: true) {
                        rpc.saveClientID(clientID)
                        busy = true
                        Task { await rpc.signInWithToken(tokenInput); busy = false }
                    }
                    .disabled(busy || tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)

                    Text("Optional Discord Application Client ID (for OAuth2 PKCE)").type(12, .semibold).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
                    TextField("Application ID (optional)", text: $clientID)
                        .type(14, .medium).foregroundStyle(.white).keyboardType(.numberPad)
                        .padding(.horizontal, 16).frame(height: 46).background(.white.opacity(0.08), in: Capsule())

                    WideButton(title: busy ? "Opening Discord…" : "Sign in with OAuth2 PKCE", dark: true) {
                        rpc.saveClientID(clientID)
                        busy = true
                        Task { await rpc.signInWithOAuth(); busy = false }
                    }
                    .disabled(busy || clientID.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// Visible WKWebView login to discord.com/login so users can connect Rich Presence without creating a Discord Developer App.
private struct DiscordWebLoginSheet: View {
    let onToken: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DiscordLoginWebView { token in
                onToken(token)
                dismiss()
            }
            .navigationTitle("Sign in to Discord")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct DiscordLoginWebView: UIViewRepresentable {
    let onToken: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToken: onToken) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        // Passive observer capturing the user's own session Authorization header sent to discord.com/api after sign-in.
        let script = """
        (function() {
            const report = (hdr) => {
                if (typeof hdr === 'string') {
                    const clean = hdr.trim();
                    if (clean.length > 20 && !clean.startsWith('Bot ')) {
                        window.webkit.messageHandlers.discordAuth.postMessage(clean);
                    }
                }
            };
            const origFetch = window.fetch;
            window.fetch = function(input, init) {
                try {
                    const url = typeof input === 'string' ? input : (input && input.url) || '';
                    if (url.includes('discord.com/api') && init && init.headers) {
                        if (init.headers instanceof Headers) report(init.headers.get('Authorization'));
                        else report(init.headers['Authorization'] || init.headers['authorization']);
                    }
                } catch (_) {}
                return origFetch.apply(this, arguments);
            };
            const origSet = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
                try {
                    if (String(name).toLowerCase() === 'authorization') report(String(value));
                } catch (_) {}
                return origSet.apply(this, arguments);
            };
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(context.coordinator, name: "discordAuth")
        let view = WKWebView(frame: .zero, configuration: config)
        view.load(URLRequest(url: URL(string: "https://discord.com/login")!))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        private let onToken: (String) -> Void
        private var delivered = false
        init(onToken: @escaping (String) -> Void) { self.onToken = onToken }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !delivered, let token = message.body as? String, token.count > 20 else { return }
            delivered = true
            onToken(token)
        }
    }
}
