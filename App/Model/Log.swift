import Foundation

/// What Chy'Logs shows: the last few hundred things the app did, kept only on this iPhone.
@MainActor @Observable
final class Log {
    enum Kind: String, Codable { case app = "APP", playback = "PLAYBACK", crash = "CRASH" }
    struct Line: Codable, Identifiable {
        var id = UUID()
        let date: Date
        let kind: Kind
        let text: String
    }

    static let shared = Log()
    private(set) var lines: [Line] = []
    @ObservationIgnored private let file = URL.cachesDirectory.appending(path: "chylog.json")

    private init() {
        lines = (try? JSONDecoder().decode([Line].self, from: Data(contentsOf: file))) ?? []
    }

    static func write(_ text: String, _ kind: Kind = .playback) {
        guard kind == .crash || (kind == .playback ? Pref.logPlayback : .logApp).on else { return }
        shared.lines.append(Line(date: Date(), kind: kind, text: text))
        if shared.lines.count > 300 { shared.lines.removeFirst(100) }
        shared.save()
    }

    static func start() { write("Mochy started", .app) }

    func clear() {
        lines = []
        save()
    }

    var text: String { lines.map { "\($0.date.formatted(.iso8601)) \($0.kind.rawValue) \($0.text)" }.joined(separator: "\n") }

    private func save() { try? JSONEncoder().encode(lines).write(to: file, options: .atomic) }
}
