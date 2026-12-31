import SwiftUI
import UniformTypeIdentifiers

/// Sheet to add a Mochy HTTP Web Module (`manifest.json`) or a sandboxed JavaScriptCore (.js) script module.
struct AddCustomModuleSheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var mode = "Web URL"
    @State private var linkInput = ""
    @State private var scriptName = "custom-module.js"
    @State private var scriptSource = Self.sampleJS
    @State private var scanResult: ModuleSecurity.ScanResult?
    @State private var pickingFile = false
    @State private var busy = false
    @State private var error: String?
    private let prefs = Prefs.shared

    var body: some View {
        SheetFrame(title: "Add module") {
            Segments(names: ["Web URL", "JS Script"], selected: mode) { mode = $0; error = nil; scanResult = nil }
                .frame(height: 36).padding(.bottom, 16)

            if mode == "Web URL" {
                webSection
            } else {
                scriptSection
            }

            if let error {
                Text(error).type(12.5, .medium).foregroundStyle(Color(hex: 0xFF6961)).padding(.top, 10)
            }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.javaScript, .plainText]) { result in
            do {
                let url = try result.get(), scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                scriptName = url.lastPathComponent
                scriptSource = try String(contentsOf: url, encoding: .utf8)
                scanResult = ModuleSecurity.scanSource(fileName: scriptName, source: scriptSource)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private var webSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste any Mochy Web Module base URL or `manifest.json` link. Supports `/search`, `/stream/{id}`, and `/lyrics` with custom settings.")
                .type(13, .medium).foregroundStyle(.white.opacity(0.7))
            TextField("https://module.example.com", text: $linkInput)
                .type(15, .medium).foregroundStyle(.white)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(height: 48)
                .background(.white.opacity(0.08), in: Capsule())
            WideButton(title: busy ? "Checking manifest…" : "Install Web Module") {
                installWeb()
            }
            .disabled(busy || linkInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var scriptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Runs in an isolated Apple JavaScriptCore (`JSContext`) sandbox with `mochy.http`, `mochy.storage`, and `mochy.log`. Scanned before installation.")
                .type(13, .medium).foregroundStyle(.white.opacity(0.7))

            if !prefs.on(.allowScripts) {
                Button {
                    Haptic.tick()
                    prefs.set(.allowScripts, true)
                } label: {
                    HStack {
                        Text("Enable untrusted script modules").type(14, .semibold).foregroundStyle(.white)
                        Spacer()
                        MochySwitch(on: false)
                    }
                    .padding(14).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                TextField("module.js", text: $scriptName)
                    .type(14, .medium).foregroundStyle(.white)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(.white.opacity(0.08), in: Capsule())
                Button { Haptic.tap(); pickingFile = true } label: {
                    Text("Import .js").type(13.5, .semibold).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 44)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressBounce())
            }

            TextEditor(text: $scriptSource)
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(.white)
                .scrollContentBackground(.hidden).autocorrectionDisabled()
                .padding(10).frame(height: 200)
                .background(Color(hex: 0x161618), in: RoundedRectangle(cornerRadius: 16))

            if let scan = scanResult {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Security scan: \(scan.verdict.rawValue)")
                        .type(13, .bold)
                        .foregroundStyle(scan.verdict == .clean ? Color(hex: 0x34C759) : scan.verdict == .warn ? Color(hex: 0xF2C94C) : Color(hex: 0xFF6961))
                    ForEach(scan.findings) { finding in
                        Text("• [\(finding.kind.rawValue)] \(finding.detail)").type(12, .medium).foregroundStyle(.white.opacity(0.75))
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }

            HStack(spacing: 10) {
                WideButton(title: "Scan code", dark: true) {
                    scanResult = ModuleSecurity.scanSource(fileName: scriptName, source: scriptSource)
                }
                WideButton(title: scanResult?.verdict == .warn ? "Install anyway" : "Install script") {
                    installScript(approveWarnings: scanResult?.verdict == .warn)
                }
                .disabled(!prefs.on(.allowScripts) || scanResult?.verdict == .blocked)
            }
        }
    }

    private func installWeb() {
        busy = true
        error = nil
        Task {
            do {
                let mod = try await CustomModules.shared.installWebModule(link: linkInput)
                router.say("Added \(mod.name)")
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }

    private func installScript(approveWarnings: Bool) {
        error = nil
        let scan = ModuleSecurity.scanSource(fileName: scriptName, source: scriptSource)
        scanResult = scan
        if scan.verdict == .blocked {
            error = scan.findings.first?.detail ?? "Blocked by security scanner."
            return
        }
        if scan.verdict == .warn && !approveWarnings { return }
        do {
            let mod = try CustomModules.shared.installScriptModule(fileName: scriptName, source: scriptSource, approveWarnings: approveWarnings)
            router.say("Installed \(mod.name)")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static let sampleJS = """
    module.exports = {
      manifest: {
        id: "my-source",
        name: "My Source",
        version: "1.0",
        description: "Custom JavaScriptCore module",
        author: "You",
        domains: ["api.example.com"]
      },
      search(query) {
        // var res = mochy.http("https://api.example.com/search?q=" + encodeURIComponent(query));
        return [];
      },
      stream(id) {
        return { url: "https://api.example.com/stream/" + id, format: "FLAC" };
      }
    };
    """
}

/// Configuration, live search diagnostic, and removal sheet for an installed custom module.
struct CustomModuleDetailSheet: View {
    let moduleID: String
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var testing = false
    @State private var results: [Track] = []
    @State private var testError: String?
    private let store = CustomModules.shared

    private var mod: CustomModules.InstalledModule? { store.modules.first { $0.id == moduleID } }

    var body: some View {
        SheetFrame(title: mod?.name ?? "Module") {
            if let mod {
                VStack(alignment: .leading, spacing: 14) {
                    Text(mod.description).type(14, .medium).foregroundStyle(.white.opacity(0.75))
                    Button { Haptic.tick(); store.setEnabled(mod.id, !mod.enabled) } label: {
                        HStack {
                            Text("Enable").type(15, .semibold).foregroundStyle(.white)
                            Spacer()
                            MochySwitch(on: mod.enabled)
                        }
                        .padding(14).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 6) {
                        fact("Kind", mod.kind.rawValue)
                        fact("Version", mod.version)
                        fact("Author", mod.author)
                        fact("Source", mod.baseURL)
                        if !mod.resources.isEmpty { fact("Resources", mod.resources.joined(separator: ", ")) }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

                    if !mod.settings.isEmpty {
                        Text("Settings").type(16, .bold).foregroundStyle(.white).padding(.top, 4)
                        ForEach(mod.settings) { def in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(def.label).type(13, .semibold).foregroundStyle(.white.opacity(0.75))
                                if !def.options.isEmpty {
                                    ScrollView(.horizontal) {
                                        HStack(spacing: 8) {
                                            ForEach(def.options, id: \.self) { opt in
                                                let picked = (mod.values[def.key] ?? def.defaultValue) == opt
                                                Button { Haptic.tick(); store.setSetting(mod.id, key: def.key, value: opt) } label: {
                                                    Text(opt).type(12.5, .semibold)
                                                        .foregroundStyle(picked ? .black : .white)
                                                        .padding(.horizontal, 12).frame(height: 32)
                                                        .background(picked ? .white : .white.opacity(0.1), in: Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                    .scrollIndicators(.hidden)
                                } else {
                                    TextField(def.defaultValue, text: Binding(
                                        get: { mod.values[def.key] ?? def.defaultValue },
                                        set: { store.setSetting(mod.id, key: def.key, value: $0) }
                                    ))
                                    .type(14, .medium).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 42)
                                    .background(.white.opacity(0.08), in: Capsule())
                                }
                            }
                        }
                    }

                    Text("Test search").type(16, .bold).foregroundStyle(.white).padding(.top, 6)
                    HStack(spacing: 8) {
                        TextField("Song name", text: $query)
                            .type(14, .medium).foregroundStyle(.white).autocorrectionDisabled()
                            .padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.08), in: Capsule())
                        Button { runTest(mod) } label: {
                            Text(testing ? "…" : "Run").type(14, .bold).foregroundStyle(.black)
                                .frame(width: 64, height: 44).background(.white, in: Capsule())
                        }
                        .buttonStyle(PressBounce()).disabled(testing || query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let testError { Text(testError).type(12.5, .medium).foregroundStyle(Color(hex: 0xFF6961)) }
                    ForEach(results.prefix(5)) { track in
                        Text("✓ \(track.title) — \(track.artist)").type(13, .medium).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }

                    WideButton(title: "Remove module", dark: true, red: true) {
                        store.remove(mod.id)
                        router.say("Removed \(mod.name)")
                        dismiss()
                    }
                    .padding(.top, 10)
                }
            }
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        (Text("\(k) ").bold() + Text(v).foregroundStyle(.white.opacity(0.7))).type(13, .medium).foregroundStyle(.white)
    }

    private func runTest(_ mod: CustomModules.InstalledModule) {
        testing = true
        testError = nil
        results = []
        Task {
            do {
                results = try await store.search(module: mod, query: query)
                if results.isEmpty { testError = "Module returned 0 songs." }
            } catch {
                testError = error.localizedDescription
            }
            testing = false
        }
    }
}
