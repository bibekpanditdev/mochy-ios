import SwiftUI
import WebKit

// MARK: Shared Cookie Sign-In Sheet

struct ServiceWebSignInSheet: View {
    let title: String
    let startURL: URL
    let subtitle: String
    let onCookies: ([HTTPCookie]) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var errorText: String?
    @State private var reloadTick = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: 0x111114).ignoresSafeArea()
                CookieCaptureWebView(
                    url: startURL,
                    reloadTick: reloadTick,
                    loading: $loading,
                    errorText: $errorText,
                    onCookies: { cookies in
                        if onCookies(cookies) {
                            dismiss()
                            return true
                        }
                        return false
                    }
                )
                if loading {
                    ProgressView().tint(.white).padding(16).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
                }
                if let errorText {
                    VStack(spacing: 12) {
                        Text(errorText).type(13.5, .medium).foregroundStyle(.white).multilineTextAlignment(.center)
                        LightPill(title: "Reload") { self.errorText = nil; reloadTick += 1 }
                    }
                    .padding(20).background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: 20)).padding(24)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Reload") { errorText = nil; reloadTick += 1 } }
            }
            .safeAreaInset(edge: .bottom) {
                Text(subtitle)
                    .type(12, .medium).foregroundStyle(.white.opacity(0.75))
                    .frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color(hex: 0x161618))
            }
        }
    }
}

private struct CookieCaptureWebView: UIViewRepresentable {
    let url: URL
    let reloadTick: Int
    @Binding var loading: Bool
    @Binding var errorText: String?
    let onCookies: ([HTTPCookie]) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(loading: $loading, errorText: $errorText, onCookies: onCookies)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        context.coordinator.lastTick = reloadTick
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        if context.coordinator.lastTick != reloadTick {
            context.coordinator.lastTick = reloadTick
            web.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private var loadingBinding: Binding<Bool>
        private var errorBinding: Binding<String?>
        private let onCookies: ([HTTPCookie]) -> Bool
        var lastTick = 0
        private var completed = false

        init(loading: Binding<Bool>, errorText: Binding<String?>, onCookies: @escaping ([HTTPCookie]) -> Bool) {
            self.loadingBinding = loading
            self.errorBinding = errorText
            self.onCookies = onCookies
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async { self.loadingBinding.wrappedValue = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.loadingBinding.wrappedValue = false }
            inspectCookies(in: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let ns = error as NSError
            if ns.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                self.loadingBinding.wrappedValue = false
                self.errorBinding.wrappedValue = error.localizedDescription
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let ns = error as NSError
            if ns.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                self.loadingBinding.wrappedValue = false
                self.errorBinding.wrappedValue = error.localizedDescription
            }
        }

        private func inspectCookies(in webView: WKWebView) {
            guard !completed else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                DispatchQueue.main.async {
                    guard let self, !self.completed else { return }
                    if self.onCookies(cookies) {
                        self.completed = true
                    }
                }
            }
        }
    }
}

// MARK: YouTube Music Account Sheet

struct YouTubeAccountSheet: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @State private var showWebLogin = false
    @State private var busy = false
    @State private var note: String?
    private let account = YouTubeAccount.shared

    var body: some View {
        SheetFrame(title: "YouTube Music Account") {
            Text(account.signedIn
                 ? "Signed in to YouTube Music. InnerTube requests use your session (SAPISIDHASH) to prevent bot-check errors and unlock your personalized feed & library."
                 : "Sign in with your own YouTube / Google account to fix “Sign in to confirm you're not a bot” on InnerTube, unlock higher quality audio, and import your Liked Music & playlists. Credentials stay only in this iPhone's Keychain.")
                .type(13.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.72)).padding(.bottom, 14)

            if let note {
                Text(note).type(13, .semibold).foregroundStyle(.white).padding(.bottom, 10)
            }

            if account.signedIn {
                VStack(spacing: 10) {
                    WideButton(title: busy ? "Importing…" : "Import Liked Music & Playlists") {
                        busy = true
                        note = nil
                        Task {
                            do {
                                let res = try await account.importLibrary(into: library)
                                note = "Imported \(res.songs) songs across \(res.playlists) playlists."
                                router.say("YouTube library imported")
                            } catch {
                                note = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(busy)
                    WideButton(title: "Sign out", dark: true, red: true) {
                        account.signOut()
                        note = "Signed out."
                    }
                }
            } else {
                WideButton(title: "Sign in to YouTube Music") { showWebLogin = true }
            }
        }
        .sheet(isPresented: $showWebLogin) {
            ServiceWebSignInSheet(
                title: "Sign in to YouTube Music",
                startURL: URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")!,
                subtitle: "Sign in to Google / YouTube Music. This sheet closes automatically once your session is detected."
            ) { cookies in
                if account.saveCookies(cookies) {
                    note = "Signed in to YouTube Music."
                    return true
                }
                return false
            }
        }
    }
}

// MARK: JioSaavn Options (in ModulePage)

struct JioSaavnOptionsView: View {
    private let prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Options").type(20, .bold).foregroundStyle(.white).padding(.top, 30).padding(.bottom, 2)
            VStack(alignment: .leading, spacing: 8) {
                Text("Stream & download quality").type(14, .semibold).foregroundStyle(.white)
                Segments(names: ["AAC 320", "AAC 160", "AAC 96"], selected: prefs.text(.jioSaavnQuality).isEmpty ? "AAC 320" : prefs.text(.jioSaavnQuality)) {
                    prefs.set(.jioSaavnQuality, $0)
                }
                .frame(height: 36)
                Text("Plain AAC up to 320 kbps with zero account or API key. Also acts as an automatic fallback when YouTube Music is unavailable.")
                    .type(12, .medium).foregroundStyle(.white.opacity(0.62))
            }
            .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))
        }
    }
}

// MARK: Navidrome Options & Sheet

struct NavidromeOptionsView: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @State private var url = Pref.navidromeUrl.text
    @State private var username = Pref.navidromeUser.text
    @State private var password = APIKey.navidromePassword.read() ?? ""
    @State private var authMode = Pref.navidromeAuthMode.text.isEmpty ? "Token" : Pref.navidromeAuthMode.text
    @State private var quality = Pref.navidromeQuality.text.isEmpty ? "Raw" : Pref.navidromeQuality.text
    @State private var busy = false
    @State private var note: String?
    private let store = NavidromeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Server settings").type(20, .bold).foregroundStyle(.white).padding(.top, 30).padding(.bottom, 2)
            VStack(spacing: 10) {
                field("Server URL (https://music.example.com)", text: $url, secure: false)
                field("Username", text: $username, secure: false)
                field("Password", text: $password, secure: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Auth mode").type(13, .semibold).foregroundStyle(.white.opacity(0.8))
                    Segments(names: ["Token", "Legacy"], selected: authMode) { authMode = $0 }.frame(height: 34)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stream quality").type(13, .semibold).foregroundStyle(.white.opacity(0.8))
                    Segments(names: ["Raw", "MP3 320", "MP3 192", "Opus 128"], selected: quality) { quality = $0 }.frame(height: 34)
                }
                if let note {
                    Text(note).type(12.5, .semibold).foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity, alignment: .leading)
                }
                WideButton(title: busy ? "Testing…" : "Save & Test Connection") {
                    store.save(url: url, username: username, password: password, authMode: authMode, quality: quality)
                    busy = true
                    note = nil
                    Task {
                        do {
                            let ver = try await Navidrome.ping()
                            note = "Connected: \(ver)"
                        } catch {
                            note = error.localizedDescription
                        }
                        busy = false
                    }
                }
                .disabled(busy || url.isEmpty || username.isEmpty || password.isEmpty)

                if store.configured {
                    WideButton(title: "Import Navidrome Playlists & Starred", dark: true) {
                        busy = true
                        Task {
                            do {
                                let res = try await Navidrome.importLibrary(into: library)
                                note = "Imported \(res.songs) songs across \(res.playlists) playlists."
                                router.say("Navidrome library imported")
                            } catch {
                                note = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(busy)
                    WideButton(title: "Disconnect server", dark: true, red: true) {
                        store.disconnect()
                        url = ""; username = ""; password = ""; note = "Disconnected."
                    }
                }
            }
            .padding(14).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func field(_ prompt: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure { SecureField(prompt, text: text) } else { TextField(prompt, text: text) }
        }
        .type(14.5, .medium, em: -0.02).foregroundStyle(.white)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .padding(.horizontal, 16).frame(height: 46)
        .background(.white.opacity(0.08), in: Capsule())
    }
}

struct NavidromeSheet: View {
    var body: some View {
        SheetFrame(title: "Navidrome / OpenSubsonic") {
            NavidromeOptionsView()
        }
    }
}

// MARK: Spotify Integration Sheet

struct SpotifyIntegrationSheet: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @State private var showWebLogin = false
    @State private var busy = false
    @State private var note: String?
    private let spotify = SpotifyIntegration.shared

    var body: some View {
        SheetFrame(title: "Spotify") {
            Text(spotify.signedIn
                 ? "Signed in as \(spotify.accountName). Import your Spotify playlists and liked songs directly into Mochy."
                 : "Sign in to Spotify to import your playlists and liked songs without exporting a CSV file. Your session stays only in this iPhone's Keychain.")
                .type(13.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.72)).padding(.bottom, 14)
            if let note {
                Text(note).type(13, .semibold).foregroundStyle(.white).padding(.bottom, 10)
            }
            if spotify.signedIn {
                VStack(spacing: 10) {
                    WideButton(title: busy ? "Reading Spotify…" : "Import Playlists & Liked Songs") {
                        busy = true
                        note = nil
                        Task {
                            do {
                                let count = try await spotify.importLibrary(into: library)
                                note = "Queued \(count) Spotify tracks for matching in Import music."
                                router.say("Matching \(count) Spotify tracks…")
                            } catch {
                                note = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(busy)
                    WideButton(title: "Sign out", dark: true, red: true) { spotify.signOut(); note = "Signed out." }
                }
            } else {
                WideButton(title: "Sign in to Spotify") { showWebLogin = true }
            }
        }
        .sheet(isPresented: $showWebLogin) {
            ServiceWebSignInSheet(
                title: "Sign in to Spotify",
                startURL: URL(string: "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F")!,
                subtitle: "Sign in to Spotify. This sheet closes automatically once open.spotify.com loads."
            ) { cookies in
                if spotify.saveCookies(cookies) {
                    note = "Signed in to Spotify."
                    return true
                }
                return false
            }
        }
    }
}

// MARK: Apple Music Integration Sheet

struct AppleMusicIntegrationSheet: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @State private var showWebLogin = false
    @State private var busy = false
    @State private var note: String?
    private let apple = AppleMusicIntegration.shared

    var body: some View {
        SheetFrame(title: "Apple Music") {
            Text(apple.signedIn
                 ? "Signed in to Apple Music. Import your Apple Music playlists and library songs directly into Mochy."
                 : "Sign in to Apple Music to import your playlists and library songs directly into Mochy. Your session stays only in this iPhone's Keychain.")
                .type(13.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.72)).padding(.bottom, 14)
            if let note {
                Text(note).type(13, .semibold).foregroundStyle(.white).padding(.bottom, 10)
            }
            if apple.signedIn {
                VStack(spacing: 10) {
                    WideButton(title: busy ? "Reading Apple Music…" : "Import Playlists & Library Songs") {
                        busy = true
                        note = nil
                        Task {
                            do {
                                let count = try await apple.importLibrary(into: library)
                                note = "Queued \(count) Apple Music tracks for matching in Import music."
                                router.say("Matching \(count) Apple Music tracks…")
                            } catch {
                                note = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(busy)
                    WideButton(title: "Sign out", dark: true, red: true) { apple.signOut(); note = "Signed out." }
                }
            } else {
                WideButton(title: "Sign in to Apple Music") { showWebLogin = true }
            }
        }
        .sheet(isPresented: $showWebLogin) {
            ServiceWebSignInSheet(
                title: "Sign in to Apple Music",
                startURL: URL(string: "https://music.apple.com/library/all-playlists")!,
                subtitle: "Sign in to Apple Music. This sheet closes automatically once your library session is ready."
            ) { cookies in
                if apple.saveCookies(cookies) {
                    note = "Signed in to Apple Music."
                    return true
                }
                return false
            }
        }
    }
}
