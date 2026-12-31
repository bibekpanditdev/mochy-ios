import SwiftUI
import WebKit

/// Settings & server manager shown inside ModulePage for Monochrome.
struct MonochromeOptionsView: View {
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var serverInput = ""
    @State private var adding = false
    @State private var serverError: String?
    @State private var showingCheck = false
    private let store = MonochromeStore.shared
    private let prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Quality & matching").type(20, .bold).foregroundStyle(.white).padding(.top, 26)
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Stream quality").type(15, .semibold).foregroundStyle(.white)
                        Text("Lossless FLAC (16/24-bit) or smaller AAC when saving data.").type(12, .medium).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 10)
                    Segments(names: ["Lossless", "AAC"], selected: prefs.text(.monochromeQuality) == "AAC" ? "AAC" : "Lossless") {
                        prefs.set(.monochromeQuality, $0)
                    }
                    .frame(width: 150, height: 34)
                }
                .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))

                Button { Haptic.tick(); prefs.set(.monochromeAutoSwap, !prefs.on(.monochromeAutoSwap)) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Upgrade YouTube songs to FLAC").type(15, .semibold).foregroundStyle(.white)
                            Text("When Monochrome is #1 in Streaming or Download Order, look up the matching lossless FLAC automatically.").type(12, .medium).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        MochySwitch(on: prefs.on(.monochromeAutoSwap))
                    }
                    .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Text("Quick check (default server)").type(20, .bold).foregroundStyle(.white).padding(.top, 12)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Circle().fill(Color(hex: store.hasSession ? 0x34C759 : 0xF2C94C)).frame(width: 8, height: 8)
                    Text(sessionStatus).type(13, .semibold).foregroundStyle(.white.opacity(0.85))
                    Spacer()
                }
                Text("Monochrome's built-in server requires completing its browser check directly. Custom servers you add below do not need this check.")
                    .type(12, .medium).foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 10) {
                    WideButton(title: store.hasSession ? "Renew check" : "Open Monochrome check") { showingCheck = true }
                    if store.hasSession {
                        Button {
                            Haptic.tap()
                            store.clearSession()
                            router.say("Session cleared")
                        } label: {
                            Text("Clear").type(14, .semibold).foregroundStyle(Color(hex: 0xFF6961))
                                .padding(.horizontal, 16).frame(height: 50)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(PressBounce())
                    }
                }
            }
            .padding(16).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))

            Text("Servers").type(20, .bold).foregroundStyle(.white).padding(.top, 12)
            VStack(spacing: 10) {
                ForEach(store.allServers) { server in
                    let builtIn = server.url == Monochrome.defaultServer.url
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(server.name).type(15, .semibold).foregroundStyle(.white).lineLimit(1)
                            Text("\(server.kind.rawValue) · \(builtIn ? "Built in" : server.url)").type(11.5, .medium).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if !builtIn {
                            Button {
                                Haptic.tap()
                                store.removeServer(url: server.url)
                                router.say("Server removed")
                            } label: {
                                Ic("delete", 18).foregroundStyle(Color(hex: 0xFF6961)).frame(width: 36, height: 36)
                            }
                            .buttonStyle(PressBounce())
                            .accessibilityLabel("Remove \(server.name)")
                        }
                    }
                    .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
                }

                HStack(spacing: 10) {
                    TextField("Paste a Monochrome server or site URL", text: $serverInput, prompt: Text("https://…").foregroundStyle(.white.opacity(0.45)))
                        .type(14, .medium).foregroundStyle(.white)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(height: 46)
                        .background(Color(hex: 0x1C1C1E), in: Capsule())
                    Button {
                        addServer()
                    } label: {
                        if adding {
                            ProgressView().tint(.black).frame(width: 68, height: 46).background(.white, in: Capsule())
                        } else {
                            Text("Add").type(14, .bold).foregroundStyle(.black).frame(width: 68, height: 46).background(.white, in: Capsule())
                        }
                    }
                    .buttonStyle(PressBounce())
                    .disabled(adding || serverInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let serverError {
                    Text(serverError).type(12, .medium).foregroundStyle(Color(hex: 0xFF6961)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                }
            }

            HStack(spacing: 10) {
                WideButton(title: "monochrome.st", dark: true) { openURL(Monochrome.siteURL) }
                WideButton(title: "Support Monochrome", dark: true) { openURL(Monochrome.donateURL) }
            }
            .padding(.top, 6)
        }
        .sheet(isPresented: $showingCheck) {
            MonochromeCheckSheet {
                store.refreshSessionState()
                router.say("Monochrome session saved")
            }
        }
    }

    private var sessionStatus: String {
        if let exp = store.sessionExpiry, store.hasSession {
            return "Session active until \(exp.formatted(date: .omitted, time: .shortened))"
        }
        return "No active session on default server"
    }

    private func addServer() {
        let link = serverInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }
        adding = true
        serverError = nil
        Task {
            let err = await store.addServer(link: link)
            adding = false
            if let err {
                serverError = err
            } else {
                serverInput = ""
                router.say("Monochrome server added")
            }
        }
    }
}

/// Visible browser sheet where the user completes Monochrome's own verification page themselves.
/// Mochy never auto-solves, clicks through, or bypasses the check; the user completes it visibly and taps Save.
struct MonochromeCheckSheet: View {
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var webView: WKWebView?
    @State private var loading = true
    @State private var pageError: String?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color(hex: 0x1E1E22)
                    MonochromeWebPage(url: Monochrome.checkURL, webView: $webView, loading: $loading, pageError: $pageError)
                    if loading {
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Loading Monochrome check…").type(13, .medium).foregroundStyle(.white.opacity(0.7))
                        }
                        .padding(18).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
                    }
                    if let pageError {
                        VStack(spacing: 10) {
                            Text("Page failed to load: \(pageError)").type(13, .medium).foregroundStyle(Color(hex: 0xFF6961)).multilineTextAlignment(.center)
                            WideButton(title: "Reload", dark: true) {
                                self.pageError = nil
                                loading = true
                                webView?.load(URLRequest(url: Monochrome.checkURL))
                            }
                        }
                        .padding(20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 8) {
                    if let error {
                        Text(error).type(12.5, .medium).foregroundStyle(Color(hex: 0xFF6961)).multilineTextAlignment(.center)
                    } else {
                        Text("If a check prompt appears above, finish it, then tap Save session. Note: songs still play automatically via YouTube/Audius even without this check.")
                            .type(12.5, .medium).foregroundStyle(.white.opacity(0.68)).multilineTextAlignment(.center)
                    }
                    WideButton(title: busy ? "Saving…" : "I finished — save session") {
                        readAndExchangeToken()
                    }
                    .disabled(busy)
                }
                .padding(16)
                .background(Color(hex: 0x161618))
            }
            .navigationTitle("Monochrome Check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Reload") {
                        error = nil
                        pageError = nil
                        loading = true
                        webView?.load(URLRequest(url: Monochrome.checkURL))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func readAndExchangeToken() {
        guard let webView else { return }
        busy = true
        error = nil
        webView.evaluateJavaScript("document.querySelector('input[name=\"cf-turnstile-response\"]')?.value || ''") { result, jsErr in
            Task { @MainActor in
                if let jsErr {
                    busy = false
                    error = jsErr.localizedDescription
                    return
                }
                let token = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !token.isEmpty else {
                    busy = false
                    error = "The check isn't complete yet. Wait for the page above to finish or tap Reload."
                    return
                }
                do {
                    _ = try await Monochrome.exchangeCheckToken(token)
                    busy = false
                    onSaved()
                    dismiss()
                } catch {
                    busy = false
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

private struct MonochromeWebPage: UIViewRepresentable {
    let url: URL
    @Binding var webView: WKWebView?
    @Binding var loading: Bool
    @Binding var pageError: String?

    func makeCoordinator() -> Coordinator { Coordinator(loading: $loading, pageError: $pageError) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Version/18.0 Mobile/15E148 Safari/604.1"
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = UIColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1)
        view.scrollView.backgroundColor = UIColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1)
        view.load(URLRequest(url: url))
        DispatchQueue.main.async { webView = view }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private var loadingBinding: Binding<Bool>
        private var pageErrorBinding: Binding<String?>

        init(loading: Binding<Bool>, pageError: Binding<String?>) {
            self.loadingBinding = loading
            self.pageErrorBinding = pageError
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.loadingBinding.wrappedValue = true
                self.pageErrorBinding.wrappedValue = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.loadingBinding.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.loadingBinding.wrappedValue = false
                self.pageErrorBinding.wrappedValue = error.localizedDescription
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.loadingBinding.wrappedValue = false
                self.pageErrorBinding.wrappedValue = error.localizedDescription
            }
        }
    }
}
