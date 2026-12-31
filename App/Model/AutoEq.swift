import Foundation

/// Headphones measured by reviewers, and the filters that correct them, from Jaakko Pasanen's AutoEq (MIT).
/// Source: eq/autoeq/AutoEqRepository.kt.
enum AutoEq {
    struct Entry: Hashable { let source: String; let path: String }
    struct Model: Identifiable, Hashable {
        var id: String { name }
        let name: String
        var entries: [Entry]
        /// The name as the search compares it.
        let key: String
    }
    struct Failure: LocalizedError { var errorDescription: String? { "Couldn't reach the AutoEq database" } }

    /// The correction for one pair of headphones, with the user's changes on top.
    struct Fit: Codable, Equatable {
        let model: String
        let source: String
        let path: String
        /// AutoEq's own filters.
        let published: [Band]
        /// Frequency, what was measured there, and what it should be.
        let curve: [[Double]]
        var count = 10
        var most = 16000.0
        /// Decibels below 105 Hz.
        var bass = 0.0
        /// Decibels per octave around 1 kHz. More than zero is brighter.
        var tilt = 0.0
        var filters: [Band]

        var isPublished: Bool { count == 10 && most == 16000 && bass == 0 && tilt == 0 }
        /// What the user wants to hear at each frequency of the curve.
        var target: [Double] {
            let shelf = Biquad(Band(kind: .low, frequency: 105, gain: bass, q: 0.7), rate: 48000)
            return curve.map { $0[2] + tilt * log2($0[0] / 1000) + (bass == 0 ? 0 : shelf.gain(at: $0[0], rate: 48000)) }
        }

        /// New filters for the user's changes. Source: AutoEqFitter in eq/autoeq/AutoEqFitter.kt.
        func fitted() -> [Band] {
            guard !curve.isEmpty, !isPublished || published.isEmpty else { return published }
            let target = target
            let wish = curve.indices.map { target[$0] - curve[$0][1] }
            let middle = curve.indices.filter { (300...3000).contains(curve[$0][0]) }.map { wish[$0] }
            let level = middle.isEmpty ? 0 : middle.reduce(0, +) / Double(middle.count)
            let used = curve.indices.filter { curve[$0][0] <= most }
            let f = used.map { curve[$0][0] }
            // More than 8 dB up or 12 dB down asks too much of headphones.
            var rest = used.map { min(max(wish[$0] - level, -12), 8) }
            func shape(_ band: Band) -> [Double] { let k = Biquad(band, rate: 48000); return f.map { k.gain(at: $0, rate: 48000) } }
            func miss(_ shape: [Double]) -> Double { zip(rest, shape).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } }
            func add(_ shape: [Double], _ sign: Double) { for i in rest.indices { rest[i] += sign * shape[i] } }

            var bands: [Band] = []
            for _ in 0..<count {
                guard let worst = rest.indices.max(by: { abs(rest[$0]) < abs(rest[$1]) }), abs(rest[worst]) > 0.1 else { break }
                let tries = [0.4, 0.7, 1.2, 2, 3.5].map { Band(frequency: f[worst], gain: rest[worst], q: $0) }
                guard let best = tries.min(by: { miss(shape($0)) < miss(shape($1)) }) else { break }
                bands.append(best)
                add(shape(best), -1)
            }
            // Each filter moves a little while the others hold still.
            for pass in 0..<6 {
                let reach = pass < 3 ? 1.0 : 0.4
                for i in bands.indices {
                    add(shape(bands[i]), 1)
                    var best = (bands[i], miss(shape(bands[i])))
                    for move in [(-0.1, 0.0, 0.0), (0.1, 0, 0), (0, -0.25, 0), (0, 0.25, 0), (0, 0, -0.8), (0, 0, 0.8), (0, 0, -0.25), (0, 0, 0.25)] {
                        var band = bands[i]
                        band.frequency = min(max(band.frequency * (1 + move.0 * reach), 20), most)
                        band.q = min(max(band.q * (1 + move.1 * reach), 0.2), 6)
                        band.gain = min(max(band.gain + move.2 * reach, -12), 8)
                        let now = miss(shape(band))
                        if now < best.1 { best = (band, now) }
                    }
                    bands[i] = best.0
                    add(shape(bands[i]), -1)
                }
            }
            return bands
        }

        static func stored() -> Fit? { UserDefaults.standard.data(forKey: Pref.autoEq.rawValue).flatMap { try? JSONDecoder().decode(Fit.self, from: $0) } }
    }

    private static let home = "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/"

    static func models(fresh: Bool = false) async throws -> [Model] {
        let file = URL.cachesDirectory.appending(path: "autoeq.md")
        let saved = try? String(contentsOf: file, encoding: .utf8)
        let age = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if !fresh, let saved, let age, age.timeIntervalSinceNow > -7 * 86400 { return parse(index: saved) }
        do {
            let fresh = try await text("INDEX.md")
            try? fresh.write(to: file, atomically: true, encoding: .utf8)
            return parse(index: fresh)
        } catch {
            guard let saved else { throw error }
            return parse(index: saved)
        }
    }

    static func fit(_ model: Model, _ entry: Entry) async throws -> Fit {
        let name = entry.path.split(separator: "/").last.map(String.init) ?? ""
        async let filters = text("\(entry.path)/\(name)%20ParametricEQ.txt")
        async let measured = text("\(entry.path)/\(name).csv")
        let bands = parse(filters: try await filters), curve = parse(curve: try await measured)
        guard !bands.isEmpty else { throw Failure() }
        return Fit(model: model.name, source: entry.source, path: entry.path, published: bands, curve: curve, filters: bands)
    }

    private static func text(_ path: String) async throws -> String {
        guard !Pref.offline.on, let url = URL(string: home + path) else { throw Failure() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        guard let (data, reply) = try? await URLSession.shared.data(for: request), (reply as? HTTPURLResponse)?.statusCode == 200 else { throw Failure() }
        return String(decoding: data, as: UTF8.self)
    }

    /// Lines like: - [Sennheiser HD 600](./oratory1990/over-ear/Sennheiser%20HD%20600) by oratory1990 on GRAS
    static func parse(index: String) -> [Model] {
        var models: [String: Model] = [:]
        for line in index.split(separator: "\n") where line.hasPrefix("- [") {
            guard let middle = line.range(of: "](./"), let end = line.range(of: ") by ", range: middle.upperBound..<line.endIndex) else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 3)..<middle.lowerBound])
            let entry = Entry(source: line[end.upperBound...].replacingOccurrences(of: " on ", with: " · "), path: String(line[middle.upperBound..<end.lowerBound]))
            models[name, default: Model(name: name, entries: [], key: plain(name))].entries.append(entry)
        }
        return models.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Lines like: Filter 1: ON PK Fc 105 Hz Gain -2.7 dB Q 0.55
    static func parse(filters: String) -> [Band] {
        filters.matches(of: #/Filter \d+: ON (\w+) Fc ([\d.]+) Hz Gain (-?[\d.]+) dB(?: Q ([\d.]+))?/#).prefix(32).compactMap { found in
            guard let frequency = Double(found.2), let gain = Double(found.3) else { return nil }
            let kind: Band.Kind = found.1.hasPrefix("LS") ? .low : found.1.hasPrefix("HS") ? .high : .peak
            let q = found.4.flatMap { Double($0) } ?? 0.7
            return Band(kind: kind, frequency: min(max(frequency, 10), 22000), gain: min(max(gain, -24), 24), q: min(max(q, 0.1), 20))
        }
    }

    private static func parse(curve: String) -> [[Double]] {
        let rows = curve.split(separator: "\n").map { $0.split(separator: ",", omittingEmptySubsequences: false) }
        guard let names = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces) }), let f = names.firstIndex(of: "frequency"), let raw = names.firstIndex(of: "raw") else { return [] }
        let target = names.firstIndex(of: "target")
        return stride(from: 1, to: rows.count, by: max(rows.count / 110, 1)).compactMap { i in
            let row = rows[i]
            guard row.count == names.count, let x = Double(row[f]), let y = Double(row[raw]) else { return nil }
            return [x, y, target.flatMap { Double(row[$0]) } ?? 0]
        }
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// Finds every word anywhere in the name, and "hd600" for HD 600. Names that begin with it come first.
    static func search(_ models: [Model], _ text: String) -> [Model] {
        let wanted = plain(text), words = wanted.split(separator: " "), tight = wanted.replacingOccurrences(of: " ", with: "")
        guard !words.isEmpty else { return models }
        let found = models.filter { model in words.allSatisfy { model.key.contains($0) } || model.key.replacingOccurrences(of: " ", with: "").contains(tight) }
        return found.filter { $0.key.hasPrefix(wanted) } + found.filter { !$0.key.hasPrefix(wanted) }
    }
}
