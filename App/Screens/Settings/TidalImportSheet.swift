import SwiftUI
import WebKit

/// Sign in to TIDAL (or paste a web-player Bearer token) and import playlists/favorites directly,
/// matching full lossless songs via Monochrome FLAC first.
struct TidalImportSheet: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var tokenInput = APIKey.tidalToken.read() ?? ""
    @State private var session: TidalAccount.Session?
    @State private var playlists: [TidalAccount.RemotePlaylist] = []
    @State private var selected: Set<String> = [TidalAccount.likedID]
    @State private var busy = false
    @State private var error: String?
    @State private var showingWebLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let session {
                        connectedView(session)
                    } else {
                        signInView
                    }
                    if let error {
                        Text(error).type(13, .medium).foregroundStyle(Color(hex: 0xFF6961))
                    }
                }
                .padding(20)
            }
            .background(.black)
            .navigationTitle("TIDAL Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingWebLogin) {
            TidalWebLoginSheet { capturedToken in
                tokenInput = capturedToken
                connect(token: capturedToken)
            }
        }
        .task {
            if let saved = APIKey.tidalToken.read(), !saved.isEmpty {
                connect(token: saved)
            }
        }
    }

    private var signInView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect your TIDAL account to pull your Favorites and playlists. Mochy matches each song to full lossless FLAC through Monochrome first, then YouTube Music and Audius.")
                .type(14, .medium).foregroundStyle(.white.opacity(0.75))

            WideButton(title: "Sign in to TIDAL in browser") { showingWebLogin = true }

            Text("Or paste a TIDAL web Bearer token").type(13, .semibold).foregroundStyle(.white.opacity(0.6)).padding(.top, 6)
            SecureField("Bearer token", text: $tokenInput)
                .type(14, .medium).foregroundStyle(.white)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(height: 48)
                .background(Color(hex: 0x1C1C1E), in: Capsule())

            WideButton(title: busy ? "Connecting…" : "Connect token", dark: true) {
                connect(token: tokenInput)
            }
            .disabled(busy || tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func connectedView(_ session: TidalAccount.Session) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.accountName ?? "TIDAL Account").type(18, .bold).foregroundStyle(.white)
                    Text("Region \(session.country) · \(playlists.count) lists").type(12.5, .medium).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Button("Sign out") {
                    APIKey.tidalToken.save("")
                    self.session = nil
                    self.playlists = []
                    self.tokenInput = ""
                }
                .type(13, .semibold).foregroundStyle(Color(hex: 0xFF6961))
            }
            .padding(14).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 18))

            if busy && playlists.isEmpty {
                ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.vertical, 24)
            } else {
                ForEach(playlists) { list in
                    let on = selected.contains(list.id)
                    Button {
                        Haptic.tick()
                        if on { selected.remove(list.id) } else { selected.insert(list.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(on ? .white : .white.opacity(0.35))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(list.name).type(15, .semibold).foregroundStyle(.white).lineLimit(1)
                                let count = list.trackCount.map { "\($0) tracks" } ?? ""
                                Text([list.subtitle, count].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .type(12, .medium).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                        }
                        .padding(14).background(Color(hex: 0x161618), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }

                WideButton(title: busy ? "Reading playlists…" : "Import \(selected.count) selected") {
                    importSelected(session)
                }
                .disabled(busy || selected.isEmpty)
                .padding(.top, 8)
            }
        }
    }

    private func connect(token: String) {
        busy = true
        error = nil
        Task {
            do {
                let s = try await TidalAccount.connect(token: token)
                let lists = try await TidalAccount.playlists(for: s)
                session = s
                playlists = lists
                selected = Set(lists.prefix(1).map(\.id))
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }

    private func importSelected(_ session: TidalAccount.Session) {
        let picked = playlists.filter { selected.contains($0.id) }
        guard !picked.isEmpty else { return }
        busy = true
        error = nil
        Task {
            do {
                var allWanted: [SongList.Wanted] = []
                for list in picked {
                    let tracks = try await TidalAccount.tracks(in: list, session: session)
                    allWanted += tracks
                }
                guard !allWanted.isEmpty else {
                    error = "Those playlists have no tracks."
                    busy = false
                    return
                }
                PlaylistImport.shared.start(allWanted, from: "TIDAL", library: library)
                router.say("Importing \(allWanted.count) TIDAL songs")
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Visible WKWebView login to listen.tidal.com that observes the Bearer token from the user's own session.
private struct TidalWebLoginSheet: View {
    let onToken: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TidalLoginWebView { token in
                onToken(token)
                dismiss()
            }
            .navigationTitle("Sign in to TIDAL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct TidalLoginWebView: UIViewRepresentable {
    let onToken: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onToken: onToken) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Passive fetch/XHR observer that captures Authorization: Bearer sent to api.tidal.com after user signs in.
        let script = """
        (function() {
            const report = (hdr) => {
                if (typeof hdr === 'string' && hdr.toLowerCase().startsWith('bearer ')) {
                    window.webkit.messageHandlers.tidalAuth.postMessage(hdr.slice(7).trim());
                }
            };
            const origFetch = window.fetch;
            window.fetch = function(input, init) {
                try {
                    const url = typeof input === 'string' ? input : (input && input.url) || '';
                    if (url.includes('api.tidal.com') && init && init.headers) {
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
        config.userContentController.add(context.coordinator, name: "tidalAuth")
        let view = WKWebView(frame: .zero, configuration: config)
        view.load(URLRequest(url: URL(string: "https://listen.tidal.com/login")!))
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
