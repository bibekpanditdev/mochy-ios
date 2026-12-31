import Foundation

/// Static security scanner and URL guard for user-installed HTTP and JavaScript modules.
/// Ported from `modules/security/ScriptSecurityScanner.kt` in `realidkroo/Mochy-Music`.
enum ModuleSecurity {
    enum Verdict: String, Equatable {
        case clean = "Clean"
        case warn = "Warning"
        case blocked = "Blocked"
    }

    enum FindingKind: String, Equatable {
        case secretAccess = "Secret access"
        case localNetwork = "Local network"
        case codeEscape = "Runtime escape"
        case sizeLimit = "File too large"
        case dynamicEval = "Dynamic eval"
        case obfuscated = "Obfuscated code"
        case plainHttp = "Plain HTTP"
    }

    struct Finding: Identifiable, Equatable {
        var id: String { "\(kind.rawValue)|\(file)|\(detail)" }
        let kind: FindingKind
        let blocked: Bool
        let file: String
        let detail: String
    }

    struct ScanResult: Equatable {
        let verdict: Verdict
        let findings: [Finding]
    }

    static let maxScriptBytes = 5 * 1024 * 1024

    static func scanSource(fileName: String, source: String) -> ScanResult {
        if source.utf8.count > maxScriptBytes {
            return ScanResult(verdict: .blocked, findings: [
                Finding(kind: .sizeLimit, blocked: true, file: fileName, detail: "Script exceeds 5 MB safety limit.")
            ])
        }
        var findings: [Finding] = []
        for (regex, detail) in blockedSecretRules {
            if source.firstMatch(of: regex) != nil {
                findings.append(Finding(kind: .secretAccess, blocked: true, file: fileName, detail: detail))
            }
        }
        for (regex, detail) in blockedLocalRules {
            if source.firstMatch(of: regex) != nil {
                findings.append(Finding(kind: .localNetwork, blocked: true, file: fileName, detail: detail))
            }
        }
        for (regex, detail) in blockedEscapeRules {
            if source.firstMatch(of: regex) != nil {
                findings.append(Finding(kind: .codeEscape, blocked: true, file: fileName, detail: detail))
            }
        }
        for (regex, detail) in warnEvalRules {
            if source.firstMatch(of: regex) != nil {
                findings.append(Finding(kind: .dynamicEval, blocked: false, file: fileName, detail: detail))
            }
        }
        if source.matches(of: /\\x[0-9a-fA-F]{2}/).count >= 25 ||
           source.firstMatch(of: /String\.fromCharCode\s*\([^)]{40,}\)/) != nil {
            findings.append(Finding(kind: .obfuscated, blocked: false, file: fileName, detail: "Contains heavily obfuscated string literals."))
        }
        if source.firstMatch(of: /(?i)http:\/\/(?!(localhost|127\.0\.0\.1))/) != nil {
            findings.append(Finding(kind: .plainHttp, blocked: false, file: fileName, detail: "References unencrypted http:// URLs."))
        }
        return finish(findings)
    }

    static func scanLink(_ raw: String, allowHTTP: Bool = Pref.allowHttp.on, allowLocal: Bool = Pref.allowLocalNetwork.on) -> ScanResult {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeURL(link, allowHTTP: allowHTTP, allowLocal: allowLocal) else {
            return ScanResult(verdict: .blocked, findings: [
                Finding(kind: .localNetwork, blocked: true, file: link, detail: "Points to localhost, private network, metadata IP, or disallowed scheme.")
            ])
        }
        var findings: [Finding] = []
        if link.lowercased().hasPrefix("http://") {
            findings.append(Finding(kind: .plainHttp, blocked: false, file: link, detail: "Uses unencrypted http:// transport."))
        }
        return finish(findings)
    }

    /// Validates that a URL uses an allowed scheme and does not target blocked internal metadata endpoints.
    static func isSafeURL(_ raw: String, allowHTTP: Bool = Pref.allowHttp.on, allowLocal: Bool = Pref.allowLocalNetwork.on) -> Bool {
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        guard scheme == "https" || (scheme == "http" && allowHTTP) else { return false }
        // Always block AWS/GCP/Azure link-local metadata endpoints.
        if host == "169.254.169.254" || host == "metadata.google.internal" { return false }
        if isLocalHost(host) { return allowLocal }
        return true
    }

    static func isLocalHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h == "127.0.0.1" || h == "0.0.0.0" || h == "::1" || h == "[::1]" || h.hasSuffix(".local") {
            return true
        }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        let (a, b) = (parts[0], parts[1])
        return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 100 && (64...127).contains(b)) || (a == 169 && b == 254)
    }

    private static func finish(_ findings: [Finding]) -> ScanResult {
        var seen: Set<String> = []
        let unique = findings.filter { seen.insert("\($0.kind.rawValue)|\($0.file)").inserted }
        let verdict: Verdict = unique.contains(where: \.blocked) ? .blocked : unique.isEmpty ? .clean : .warn
        return ScanResult(verdict: verdict, findings: unique)
    }

    private static let blockedSecretRules: [(Regex<Substring>, String)] = [
        (/(?i)innerTubeCookie|SAPISID|PAPISID|__Secure-3PSID/, "References YouTube login cookies."),
        (/(?i)cloud_backup_account|\.vault_k|mochy_secrets|SecretVault|SecretPreferences|SecItemCopyMatching/, "Targets Mochy secret storage or Keychain."),
        (/(?i)webdav[_-]?(?:pass|pwd|password|user|auth)|proxyPassword|discordAccessToken|discordRefreshToken/, "Targets saved account passwords or tokens."),
        (/(?i)settings\.preferences_pb|\/data\/data\/|\/data\/user\/|shared_prefs|no_backup/, "Probes private app files."),
        (/(?i)(?:mochy-module-feed\.mochyy\.workers\.dev|feed\.mochy\.fun)/, "Targets Mochy's own module store API."),
    ]

    private static let blockedLocalRules: [(Regex<Substring>, String)] = [
        (/(?i)\bfile:\/\/|\bcontent:\/\//, "Uses local file:// or content:// URIs."),
        (/(?i)https?:\/\/(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1\]|169\.254\.169\.254)\b/, "Probes localhost or cloud metadata endpoint."),
    ]

    private static let blockedEscapeRules: [(Regex<Substring>, String)] = [
        (/Runtime\.getRuntime|ProcessBuilder|DexClassLoader|PathClassLoader|CookieManager|java\.lang\.Runtime|ObjC\.classes|dlopen/, "Attempts host runtime escape."),
    ]

    private static let warnEvalRules: [(Regex<Substring>, String)] = [
        (/\beval\s*\(/, "Runs dynamic eval()."),
        (/\bnew\s+Function\s*\(/, "Constructs dynamic Function()."),
    ]
}
