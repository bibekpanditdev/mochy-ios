import Foundation
import JavaScriptCore
import Observation

/// Manages user-installed custom modules:
/// 1. Mochy HTTP Web Modules (`manifest.json` -> `/search`, `/stream/{id}`, `/lyrics`)
/// 2. Sandboxed JavaScript Script Modules (`.js`/`.mjs` running in native Apple `JavaScriptCore` `JSContext`)
@MainActor @Observable
final class CustomModules {
    static let shared = CustomModules()

    enum Kind: String, Codable {
        case web = "Web"
        case script = "JS Script"
    }

    struct SettingDef: Codable, Hashable, Identifiable {
        var id: String { key }
        let key: String
        let label: String
        let defaultValue: String
        let options: [String]
    }

    struct InstalledModule: Codable, Hashable, Identifiable {
        let id: String
        let kind: Kind
        var name: String
        var version: String
        var description: String
        var author: String
        var baseURL: String // HTTP base URL for .web, or script filename for .script
        var resources: [String] // "search", "stream", "lyrics"
        var domains: [String]
        var settings: [SettingDef]
        var values: [String: String]
        var enabled: Bool
        var allowDownloads: Bool

        var playsSongs: Bool { resources.isEmpty || resources.contains("search") || resources.contains("stream") }
        var hasLyrics: Bool { resources.contains("lyrics") }
    }

    struct ResolvedStream {
        let url: URL
        let headers: [String: String]
        let format: String
        var fileExtension: String {
            let f = format.lowercased()
            if f.contains("flac") { return "flac" }
            if f.contains("mp3") { return "mp3" }
            if f.contains("wav") { return "wav" }
            if f.contains("aac") || f.contains("m4a") { return "m4a" }
            let ext = url.pathExtension.lowercased()
            return ext.isEmpty ? "m4a" : ext
        }
    }

    enum Failure: LocalizedError {
        case scriptsDisabled
        case blocked(String)
        case invalidManifest(String)
        case notFound(String)
        case scriptError(String)
        case network(String)

        var errorDescription: String? {
            switch self {
            case .scriptsDisabled: "Enable “Allow untrusted script modules” in Settings › Security & privacy first."
            case .blocked(let msg): "Blocked by security scanner: \(msg)"
            case .invalidManifest(let msg): msg
            case .notFound(let msg): msg
            case .scriptError(let msg): "Script error: \(msg)"
            case .network(let msg): msg
            }
        }
    }

    private(set) var modules: [InstalledModule] = []

    nonisolated static let scriptsFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appending(path: "CustomModules", directoryHint: .isDirectory)

    private init() {
        load()
    }

    // MARK: Persistence

    private func load() {
        let raw = Pref.customModules.text
        guard !raw.isEmpty, let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([InstalledModule].self, from: data) else {
            modules = []
            return
        }
        modules = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(modules),
              let text = String(data: data, encoding: .utf8) else { return }
        Prefs.shared.set(.customModules, text)
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        guard let idx = modules.firstIndex(where: { $0.id == id }) else { return }
        modules[idx].enabled = enabled
        save()
    }

    func setSetting(_ id: String, key: String, value: String) {
        guard let idx = modules.firstIndex(where: { $0.id == id }) else { return }
        modules[idx].values[key] = value
        save()
    }

    func remove(_ id: String) {
        if let mod = modules.first(where: { $0.id == id }), mod.kind == .script {
            try? FileManager.default.removeItem(at: Self.scriptsFolder.appending(path: mod.baseURL))
        }
        modules.removeAll { $0.id == id }
        save()
    }

    func moduleName(for track: Track) -> String? {
        guard let (modID, _) = Self.splitLocation(track.location) else { return nil }
        return modules.first(where: { $0.id == modID })?.name
    }

    // MARK: Install Web Module (HTTP manifest.json)

    func installWebModule(link: String) async throws -> InstalledModule {
        guard let base = Self.baseOf(link) else {
            throw Failure.invalidManifest("That link is not a valid http/https address.")
        }
        let scan = ModuleSecurity.scanLink(base)
        if scan.verdict == .blocked {
            throw Failure.blocked(scan.findings.first?.detail ?? "Disallowed address")
        }
        guard let manifestURL = URL(string: "\(base)/manifest.json") else {
            throw Failure.invalidManifest("Could not build manifest.json URL.")
        }
        var req = URLRequest(url: manifestURL, timeoutInterval: max(Pref.wait, 12))
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mochy", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw Failure.network("Server answered HTTP \(status) for manifest.json.")
        }
        let mod = try Self.parseWebManifest(data, base: base)
        modules.removeAll { $0.id == mod.id }
        modules.append(mod)
        save()
        return mod
    }

    /// Parses Mochy's `manifest.json` format (rejecting plain PWA website manifests).
    nonisolated static func parseWebManifest(_ data: Data, base: String) throws -> InstalledModule {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.invalidManifest("manifest.json is not valid JSON.")
        }
        let siteKeys = ["start_url", "display", "short_name", "icons"]
        let modKeys = ["resources", "look", "player", "audio", "settings", "domains"]
        if modKeys.allSatisfy({ obj[$0] == nil }) && siteKeys.contains(where: { obj[$0] != nil }) {
            throw Failure.invalidManifest("That is a website PWA manifest, not a Mochy module manifest.")
        }
        let rawName = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawID = (obj["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawName.isEmpty || !rawID.isEmpty else {
            throw Failure.invalidManifest("manifest.json must declare a name or id.")
        }
        let host = URL(string: base)?.host() ?? "module"
        let cleanID = "web." + (rawID.isEmpty ? host : rawID).lowercased().replacing(/[^a-z0-9._-]/, with: "-")
        var resources: [String] = []
        if let resArr = obj["resources"] as? [Any] {
            for item in resArr {
                if let s = item as? String { resources.append(s.lowercased()) }
                else if let d = item as? [String: Any], let s = d["name"] as? String { resources.append(s.lowercased()) }
            }
        }
        let domains = (obj["domains"] as? [String]) ?? []
        var settings: [SettingDef] = []
        var defaults: [String: String] = [:]
        if let rawSettings = obj["settings"] as? [[String: Any]] {
            for s in rawSettings {
                guard let key = s["key"] as? String, !key.isEmpty else { continue }
                let label = (s["label"] as? String) ?? key.capitalized
                let defVal = s["default"].map { "\($0)" } ?? ""
                var opts: [String] = []
                if let rawOpts = s["options"] as? [Any] {
                    for o in rawOpts {
                        if let str = o as? String { opts.append(str) }
                        else if let dict = o as? [String: Any], let v = dict["value"] { opts.append("\(v)") }
                    }
                }
                settings.append(SettingDef(key: key, label: label, defaultValue: defVal, options: opts))
                if !defVal.isEmpty { defaults[key] = defVal }
            }
        }
        return InstalledModule(
            id: cleanID,
            kind: .web,
            name: rawName.isEmpty ? host : rawName,
            version: (obj["version"] as? String) ?? "1.0",
            description: (obj["description"] as? String) ?? "Web module from \(host)",
            author: (obj["author"] as? String) ?? host,
            baseURL: base,
            resources: resources,
            domains: domains,
            settings: settings,
            values: defaults,
            enabled: true,
            allowDownloads: (obj["allowDownloads"] as? Bool) ?? true
        )
    }

    // MARK: Install Sandboxed JavaScript Module (JavaScriptCore)

    func installScriptModule(fileName: String, source: String, name: String? = nil, approveWarnings: Bool = false) throws -> InstalledModule {
        guard Pref.allowScripts.on else { throw Failure.scriptsDisabled }
        let scan = ModuleSecurity.scanSource(fileName: fileName, source: source)
        if scan.verdict == .blocked {
            throw Failure.blocked(scan.findings.first?.detail ?? "Unsafe script")
        }
        if scan.verdict == .warn && !approveWarnings {
            throw Failure.blocked(scan.findings.map(\.detail).joined(separator: " "))
        }
        let meta = try ScriptSandbox.inspectMetadata(source: source, fallbackName: name ?? (fileName as NSString).deletingPathExtension)
        let id = "js." + meta.id.lowercased().replacing(/[^a-z0-9._-]/, with: "-")
        let storedName = "\(id).js"
        try FileManager.default.createDirectory(at: Self.scriptsFolder, withIntermediateDirectories: true)
        try source.write(to: Self.scriptsFolder.appending(path: storedName), atomically: true, encoding: .utf8)

        let mod = InstalledModule(
            id: id,
            kind: .script,
            name: meta.name,
            version: meta.version,
            description: meta.description,
            author: meta.author,
            baseURL: storedName,
            resources: meta.resources,
            domains: meta.domains,
            settings: [],
            values: [:],
            enabled: true,
            allowDownloads: true
        )
        modules.removeAll { $0.id == mod.id }
        modules.append(mod)
        save()
        return mod
    }

    // MARK: Search / Stream / Lyrics Execution

    func search(_ query: String) async -> [Track] {
        guard !Pref.offline.on else { return [] }
        let active = modules.filter { $0.enabled && $0.playsSongs }
        guard !active.isEmpty else { return [] }
        var all: [Track] = []
        for mod in active {
            if let found = try? await search(module: mod, query: query) {
                all += found
            }
        }
        return all
    }

    func search(module mod: InstalledModule, query: String) async throws -> [Track] {
        switch mod.kind {
        case .web:
            return try await webSearch(mod, query: query)
        case .script:
            guard Pref.allowScripts.on else { throw Failure.scriptsDisabled }
            return try await Task.detached(priority: .userInitiated) {
                try ScriptSandbox.search(module: mod, query: query)
            }.value
        }
    }

    func stream(for track: Track) async throws -> ResolvedStream {
        guard let (modID, remoteID) = Self.splitLocation(track.location),
              let mod = modules.first(where: { $0.id == modID }) else {
            throw Failure.notFound("The module for this song is no longer installed.")
        }
        switch mod.kind {
        case .web:
            return try await webStream(mod, trackID: remoteID)
        case .script:
            guard Pref.allowScripts.on else { throw Failure.scriptsDisabled }
            return try await Task.detached(priority: .userInitiated) {
                try ScriptSandbox.stream(module: mod, trackID: remoteID)
            }.value
        }
    }

    func lyrics(for track: Track) async -> String? {
        guard !Pref.offline.on else { return nil }
        let active = modules.filter { $0.enabled && $0.hasLyrics }
        for mod in active {
            let text: String?
            switch mod.kind {
            case .web:
                text = try? await webLyrics(mod, track: track)
            case .script:
                guard Pref.allowScripts.on else { continue }
                text = try? await Task.detached(priority: .utility) {
                    try ScriptSandbox.lyrics(module: mod, track: track)
                }.value
            }
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let credit = LyricsCredit(source: mod.name, link: mod.kind == .web ? mod.baseURL : "")
                return credit.line + "\n" + text
            }
        }
        return nil
    }

    // MARK: Web Module HTTP Protocol

    private func webSearch(_ mod: InstalledModule, query: String) async throws -> [Track] {
        var params = mod.values
        params["q"] = query
        let data = try await webGet(mod, path: "search", params: params)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["tracks"] as? [[String: Any]] else { return [] }
        return rows.prefix(40).compactMap { row -> Track? in
            guard let id = Self.stringVal(row["id"]), !id.isEmpty,
                  let title = row["title"] as? String, !title.isEmpty else { return nil }
            let artist = (row["artist"] as? String) ?? "Unknown artist"
            let album = (row["album"] as? String) ?? ""
            let rawDur = (row["duration"] as? NSNumber)?.doubleValue ?? 0
            let dur = rawDur > 10_000 ? rawDur / 1000.0 : rawDur
            let art = ["artworkURL", "albumArtworkURL", "artwork", "coverUrl", "cover"]
                .compactMap { row[$0] as? String }
                .first { $0.hasPrefix("https://") } ?? ""
            let fmt = (row["codec"] as? String) ?? (row["format"] as? String) ?? ""
            return Track(
                id: "mod-\(mod.id)-\(id)",
                title: title, artist: artist, album: album, duration: dur,
                source: .webModule, location: "\(mod.id)|\(id)", artwork: art, format: fmt.uppercased()
            )
        }
    }

    private func webStream(_ mod: InstalledModule, trackID: String) async throws -> ResolvedStream {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encodedID = trackID.addingPercentEncoding(withAllowedCharacters: allowed) ?? trackID
        let data = try await webGet(mod, path: "stream/\(encodedID)", params: mod.values)
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.network("\(mod.name) returned invalid JSON.")
        }
        if let enc = root["encrypted"] as? Bool, enc { throw Failure.network("Encrypted streams are not supported.") }
        guard let rawURL = (root["url"] as? String) ?? (root["streamURL"] as? String),
              ModuleSecurity.isSafeURL(rawURL),
              let url = URL(string: rawURL) else {
            throw Failure.network("\(mod.name) did not return a permitted stream URL.")
        }
        let headers = (root["headers"] as? [String: String]) ?? [:]
        let format = (root["codec"] as? String) ?? (root["format"] as? String) ?? "STREAM"
        return ResolvedStream(url: url, headers: headers, format: format)
    }

    private func webLyrics(_ mod: InstalledModule, track: Track) async throws -> String? {
        var params = mod.values
        params["title"] = track.title
        params["artist"] = track.artist
        if !track.album.isEmpty { params["album"] = track.album }
        if track.duration > 0 { params["duration"] = String(Int(track.duration.rounded())) }
        let data = try await webGet(mod, path: "lyrics", params: params)
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for key in ["syncedLyrics", "lrc", "lyrics", "plainLyrics"] {
                if let val = obj[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return val }
            }
            return nil
        }
        let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (plain?.isEmpty == false && plain?.hasPrefix("{") == false) ? plain : nil
    }

    private func webGet(_ mod: InstalledModule, path: String, params: [String: String]) async throws -> Data {
        guard var comps = URLComponents(string: "\(mod.baseURL)/\(path)") else { throw URLError(.badURL) }
        if !params.isEmpty {
            comps.queryItems = params.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url, ModuleSecurity.isSafeURL(url.absoluteString) else {
            throw Failure.blocked("Request URL blocked by security policy.")
        }
        var req = URLRequest(url: url, timeoutInterval: Pref.wait)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mochy", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw Failure.network("\(mod.name) answered HTTP \(status).") }
        return data
    }

    // MARK: Utilities

    nonisolated static func splitLocation(_ location: String) -> (moduleID: String, trackID: String)? {
        let parts = location.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    nonisolated static func baseOf(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            let host = text.split(separator: "/").first.map(String.init)?.split(separator: ":").first.map(String.init) ?? ""
            text = (ModuleSecurity.isLocalHost(host) ? "http://" : "https://") + text
        }
        guard var comps = URLComponents(string: text),
              let scheme = comps.scheme?.lowercased(), (scheme == "https" || scheme == "http"),
              let host = comps.host, !host.isEmpty else { return nil }
        comps.query = nil
        comps.fragment = nil
        var path = comps.path.replacing(/\/[^\/]*\.json$/, with: "")
        while path.hasSuffix("/") { path.removeLast() }
        comps.path = path
        return comps.url?.absoluteString
    }

    nonisolated static func stringVal(_ v: Any?) -> String? {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }
}

// MARK: Sandboxed JavaScriptCore Runtime

/// Executes user-supplied JS music modules inside an isolated `JSContext` with safe `mochy.http`, `mochy.storage`, and `mochy.log` bridges.
private enum ScriptSandbox {
    struct Meta {
        let id: String
        let name: String
        let version: String
        let description: String
        let author: String
        let resources: [String]
        let domains: [String]
    }

    private static func resolveExports(_ ctx: JSContext) -> JSValue? {
        if let ex = ctx.objectForKeyedSubscript("module")?.forProperty("exports"),
           !ex.isUndefined, !ex.isNull,
           let dict = ex.toDictionary(), !dict.isEmpty {
            return ex
        }
        if let global = ctx.evaluateScript("typeof mochyModule !== 'undefined' ? mochyModule : null"),
           !global.isUndefined, !global.isNull {
            return global
        }
        return nil
    }

    static func inspectMetadata(source: String, fallbackName: String) throws -> Meta {
        let ctx = try makeContext(moduleID: "preview", allowedDomains: [], allowNetwork: false)
        ctx.evaluateScript(source)
        try checkException(ctx)
        let manifest = resolveExports(ctx)
        let sub = manifest?.forProperty("manifest")
        let info = (sub != nil && !sub!.isUndefined && !sub!.isNull) ? sub : manifest
        let id = info?.forProperty("id")?.toString().nilIfJSNull ?? fallbackName
        let name = info?.forProperty("name")?.toString().nilIfJSNull ?? fallbackName
        let version = info?.forProperty("version")?.toString().nilIfJSNull ?? "1.0"
        let desc = info?.forProperty("description")?.toString().nilIfJSNull ?? "JavaScript module"
        let author = info?.forProperty("author")?.toString().nilIfJSNull ?? "Custom script"
        var resources: [String] = []
        if let f = manifest?.forProperty("search"), f.isObject && !f.isUndefined && !f.isNull { resources.append("search") }
        if let f = manifest?.forProperty("stream"), f.isObject && !f.isUndefined && !f.isNull { resources.append("stream") }
        if let f = manifest?.forProperty("lyrics"), f.isObject && !f.isUndefined && !f.isNull { resources.append("lyrics") }
        let domains = (info?.forProperty("domains")?.toArray() as? [String]) ?? []
        return Meta(id: id, name: name, version: version, description: desc, author: author, resources: resources, domains: domains)
    }

    static func search(module mod: CustomModules.InstalledModule, query: String) throws -> [Track] {
        let source = try String(contentsOf: CustomModules.scriptsFolder.appending(path: mod.baseURL), encoding: .utf8)
        let ctx = try makeContext(moduleID: mod.id, allowedDomains: mod.domains, allowNetwork: true)
        ctx.evaluateScript(source)
        try checkException(ctx)
        let exports = resolveExports(ctx)
        guard let fn = exports?.forProperty("search"), !fn.isUndefined, !fn.isNull else { return [] }
        let res = fn.call(withArguments: [query])
        try checkException(ctx)
        guard let items = res?.toArray() as? [[String: Any]] else { return [] }
        return items.prefix(40).compactMap { row -> Track? in
            guard let id = CustomModules.stringVal(row["id"]), !id.isEmpty,
                  let title = row["title"] as? String, !title.isEmpty else { return nil }
            let artist = (row["artist"] as? String) ?? "Unknown artist"
            let album = (row["album"] as? String) ?? ""
            let dur = (row["duration"] as? NSNumber)?.doubleValue ?? 0
            let seconds = dur > 10_000 ? dur / 1000.0 : dur
            let art = (row["artwork"] as? String) ?? ""
            let fmt = (row["format"] as? String) ?? ""
            return Track(
                id: "mod-\(mod.id)-\(id)", title: title, artist: artist, album: album,
                duration: seconds, source: .webModule, location: "\(mod.id)|\(id)",
                artwork: art.hasPrefix("https://") ? art : "", format: fmt.uppercased()
            )
        }
    }

    static func stream(module mod: CustomModules.InstalledModule, trackID: String) throws -> CustomModules.ResolvedStream {
        let source = try String(contentsOf: CustomModules.scriptsFolder.appending(path: mod.baseURL), encoding: .utf8)
        let ctx = try makeContext(moduleID: mod.id, allowedDomains: mod.domains, allowNetwork: true)
        ctx.evaluateScript(source)
        try checkException(ctx)
        let exports = resolveExports(ctx)
        guard let fn = exports?.forProperty("stream"), !fn.isUndefined, !fn.isNull else {
            throw CustomModules.Failure.scriptError("Module does not export stream(id).")
        }
        let res = fn.call(withArguments: [trackID])
        try checkException(ctx)
        if let raw = res?.toString().nilIfJSNull, raw.hasPrefix("http"), ModuleSecurity.isSafeURL(raw), let url = URL(string: raw) {
            return CustomModules.ResolvedStream(url: url, headers: [:], format: "STREAM")
        }
        guard let dict = res?.toDictionary() as? [String: Any],
              let raw = dict["url"] as? String,
              ModuleSecurity.isSafeURL(raw),
              let url = URL(string: raw) else {
            throw CustomModules.Failure.scriptError("stream(id) did not return a valid permitted URL.")
        }
        let headers = (dict["headers"] as? [String: String]) ?? [:]
        let format = (dict["format"] as? String) ?? "STREAM"
        return CustomModules.ResolvedStream(url: url, headers: headers, format: format)
    }

    static func lyrics(module mod: CustomModules.InstalledModule, track: Track) throws -> String? {
        let source = try String(contentsOf: CustomModules.scriptsFolder.appending(path: mod.baseURL), encoding: .utf8)
        let ctx = try makeContext(moduleID: mod.id, allowedDomains: mod.domains, allowNetwork: true)
        ctx.evaluateScript(source)
        try checkException(ctx)
        let exports = resolveExports(ctx)
        guard let fn = exports?.forProperty("lyrics"), !fn.isUndefined, !fn.isNull else { return nil }
        let arg: [String: Any] = ["title": track.title, "artist": track.artist, "album": track.album, "duration": Int(track.duration.rounded())]
        let res = fn.call(withArguments: [arg])
        try checkException(ctx)
        return res?.toString().nilIfJSNull
    }

    private static func makeContext(moduleID: String, allowedDomains: [String], allowNetwork: Bool) throws -> JSContext {
        guard let ctx = JSContext() else { throw CustomModules.Failure.scriptError("Could not create JavaScriptCore context.") }
        ctx.evaluateScript("var module = { exports: {} }; var exports = module.exports; var mochy = {};")

        let httpFn: @convention(block) (String, [String: Any]?) -> [String: Any] = { urlStr, opts in
            guard allowNetwork else { return ["ok": false, "status": 0, "body": "Network disabled during inspection"] }
            guard ModuleSecurity.isSafeURL(urlStr), let url = URL(string: urlStr) else {
                return ["ok": false, "status": 0, "body": "Blocked URL"]
            }
            if !allowedDomains.isEmpty, let host = url.host()?.lowercased() {
                let ok = allowedDomains.contains { dom in
                    let d = dom.lowercased()
                    return host == d || host.hasSuffix("." + d)
                }
                if !ok { return ["ok": false, "status": 0, "body": "Host \(host) not in module domains"] }
            }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.httpMethod = (opts?["method"] as? String)?.uppercased() ?? "GET"
            if let hdrs = opts?["headers"] as? [String: String] {
                for (k, v) in hdrs { req.setValue(v, forHTTPHeaderField: k) }
            }
            if let bodyStr = opts?["body"] as? String { req.httpBody = Data(bodyStr.utf8) }
            let sem = DispatchSemaphore(value: 0)
            var out: [String: Any] = ["ok": false, "status": 0, "body": ""]
            URLSession.shared.dataTask(with: req) { data, resp, err in
                defer { sem.signal() }
                if let err { out = ["ok": false, "status": 0, "body": err.localizedDescription]; return }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let text = data.flatMap { String(data: $0.prefix(2 * 1024 * 1024), encoding: .utf8) } ?? ""
                out = ["ok": (200...299).contains(code), "status": code, "body": text]
            }.resume()
            _ = sem.wait(timeout: .now() + 12)
            return out
        }

        let storageGet: @convention(block) (String) -> String? = { key in
            UserDefaults.standard.string(forKey: "modstore.\(moduleID).\(key)")
        }
        let storageSet: @convention(block) (String, String?) -> Void = { key, value in
            UserDefaults.standard.set(value, forKey: "modstore.\(moduleID).\(key)")
        }
        let logFn: @convention(block) (String) -> Void = { msg in
            Task { @MainActor in Log.write("[\(moduleID)] \(msg.prefix(200))") }
        }

        if let mochyObj = ctx.objectForKeyedSubscript("mochy") {
            mochyObj.setObject(httpFn, forKeyedSubscript: "http" as NSString)
            mochyObj.setObject(logFn, forKeyedSubscript: "log" as NSString)
            ctx.evaluateScript("mochy.storage = {};")
            if let storageObj = mochyObj.forProperty("storage") {
                storageObj.setObject(storageGet, forKeyedSubscript: "get" as NSString)
                storageObj.setObject(storageSet, forKeyedSubscript: "set" as NSString)
            }
        }
        return ctx
    }

    private static func checkException(_ ctx: JSContext) throws {
        if let exc = ctx.exception {
            ctx.exception = nil
            throw CustomModules.Failure.scriptError(exc.toString() ?? "Unknown JS exception")
        }
    }
}

private extension String {
    var nilIfJSNull: String? {
        (self == "undefined" || self == "null" || trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ? nil : self
    }
}
