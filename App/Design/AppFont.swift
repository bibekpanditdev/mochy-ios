import CoreText
import SwiftUI

/// The fonts of Customize. Each role has one, or follows Global. Source: AppFonts.kt.
@MainActor
enum AppFont {
    enum Role: String, CaseIterable, Identifiable {
        case heading = "Heading", sub = "Sub heading", global = "Global"
        var id: String { rawValue }

        /// Headings start at 26 points, bold text from 16 is a sub heading, everything else is Global.
        init(size: CGFloat, weight: Inter) {
            self = size >= 26 ? .heading : size >= 16 && (weight == .bold || weight == .extrabold) ? .sub : .global
        }
        var font: Pref { self == .heading ? .fontHeading : self == .sub ? .fontSub : .fontGlobal }
        var bold: Pref { self == .heading ? .fontHeadingBold : self == .sub ? .fontSubBold : .fontGlobalBold }
        var light: Pref { self == .heading ? .fontHeadingLight : self == .sub ? .fontSubLight : .fontGlobalLight }
        var italic: Pref { self == .heading ? .fontHeadingItalic : self == .sub ? .fontSubItalic : .fontGlobalItalic }
    }

    static let follow = "Global"
    static let builtIn = ["Inter", "San Francisco", "New York", "SF Rounded", "SF Mono"]

    /// The font a role ends up with.
    static func name(_ role: Role) -> String {
        let own = Prefs.shared.text(role.font)
        return own == follow ? Prefs.shared.text(.fontGlobal) : own
    }

    static func font(_ role: Role, _ size: CGFloat, _ weight: Inter) -> Font {
        let prefs = Prefs.shared
        // A role that follows Global takes its styles as well.
        let follows = role != .global && prefs.text(role.font) == follow
        func has(_ own: Pref, _ global: Pref) -> Bool { prefs.on(own) || (follows && prefs.on(global)) }
        var weight = weight
        if has(role.bold, .fontGlobalBold) { weight = weight == .bold || weight == .extrabold ? .extrabold : .bold }
        if has(role.light, .fontGlobalLight) { weight = .light }
        let font = named(name(role), size, weight)
        return has(role.italic, .fontGlobalItalic) ? font.italic() : font
    }

    static func named(_ name: String, _ size: CGFloat, _ weight: Inter) -> Font {
        let design: Font.Design
        switch name {
        case "Inter": return .custom(weight.rawValue, size: size)
        case "San Francisco": design = .default
        case "New York": design = .serif
        case "SF Rounded": design = .rounded
        case "SF Mono": design = .monospaced
        default: return imported.contains(name) ? .custom(name, size: size).weight(weight.system) : .custom(weight.rawValue, size: size)
        }
        return .system(size: size, weight: weight.system, design: design)
    }

    // MARK: Imported fonts

    enum Failure: LocalizedError {
        case invalid, tooLarge
        var errorDescription: String? {
            self == .invalid ? "This file isn’t a supported font. Choose a .ttf or .otf file." : "The font exceeds the 32 MB limit."
        }
    }

    private static let folder = URL.applicationSupportDirectory.appending(path: "Fonts", directoryHint: .isDirectory)
    /// PostScript names, which are also the files' names.
    private(set) static var imported: [String] = {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }()

    static func add(_ url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 32_000_000 else { throw Failure.tooLarge }
        let data = try Data(contentsOf: url)
        guard let provider = CGDataProvider(data: data as CFData), let font = CGFont(provider), let name = font.postScriptName as String?, !name.contains("/") else { throw Failure.invalid }
        guard !imported.contains(name) else { return name }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: name + "." + url.pathExtension.lowercased())
        try data.write(to: copy, options: .atomic)
        guard CTFontManagerRegisterFontsForURL(copy as CFURL, .process, nil) else {
            try? FileManager.default.removeItem(at: copy)
            throw Failure.invalid
        }
        imported.append(name)
        return name
    }

    static func remove(_ name: String) {
        for role in Role.allCases where role.font.text == name { Prefs.shared.reset(role.font) }
        imported.removeAll { $0 == name }
        for ending in ["ttf", "otf"] {
            let file = folder.appending(path: name + "." + ending)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            CTFontManagerUnregisterFontsForURL(file as CFURL, .process, nil)
            try? FileManager.default.removeItem(at: file)
        }
    }
}

extension Inter {
    var system: Font.Weight {
        switch self {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .extrabold: .heavy
        }
    }
}
