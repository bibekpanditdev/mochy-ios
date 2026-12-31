import AVFoundation
import Foundation
import Observation

/// 3D Sims room model & parameter serializer matching `stage/engine.h` and `StageSettings.kt`.
enum StageSource: String, Codable, CaseIterable, Identifiable {
    case vocal = "Vocal"
    case center = "Center"
    case left = "Left"
    case right = "Right"
    case ambience = "Ambience"
    case sub = "Sub"

    var id: String { rawValue }
    var slotIndex: Int {
        switch self {
        case .vocal: 0
        case .center: 1
        case .left: 2
        case .right: 3
        case .ambience: 4
        case .sub: 5
        }
    }
    var colorHex: UInt32 {
        switch self {
        case .vocal: 0xFF6B8A
        case .center: 0xF2C94C
        case .left: 0x56CCF2
        case .right: 0x6FCF97
        case .ambience: 0xBB6BD9
        case .sub: 0xF2994A
        }
    }
}

struct StageObject: Codable, Hashable, Identifiable {
    let id: Int
    var source: StageSource
    var x: Float // -1..1
    var y: Float // 0..1
    var z: Float // -1..1 (positive ahead)
    var levelDb: Float = 0
    var muted: Bool = false
    var solo: Bool = false
    var width: Float = 0.6
}

struct StageListener: Codable, Hashable {
    var x: Float = 0
    var y: Float = 0.4
    var z: Float = 0
    var yaw: Float = 0
}

enum StageWalls: String, Codable, CaseIterable, Identifiable {
    case soft = "Soft"
    case wood = "Wood"
    case concrete = "Concrete"

    var id: String { rawValue }
    var absorption: Float {
        switch self {
        case .soft: 0.45
        case .wood: 0.22
        case .concrete: 0.08
        }
    }
    var damping: Float {
        switch self {
        case .soft: 0.70
        case .wood: 0.45
        case .concrete: 0.15
        }
    }
}

enum StageSpeakers: String, Codable, CaseIterable, Identifiable {
    case off = "Off"
    case stereo = "Stereo"
    case keep3D = "Keep 3D"
    var id: String { rawValue }
}

struct StageBox: Equatable {
    let width: Float
    let depth: Float
    let height: Float
}

struct StagePreset: Identifiable {
    let id: String
    let name: String
    let objects: [StageObject]
    let listener: StageListener
    let roomSize: Float
    let walls: StageWalls
    let roomAmount: Float
}

enum StagePresets {
    static let defaultID = "studio"

    private static func layout(
        vocal: (Float, Float, Float), center: (Float, Float, Float),
        left: (Float, Float, Float), right: (Float, Float, Float),
        ambience: (Float, Float, Float), width: Float, subs: [(Float, Float, Float)]
    ) -> [StageObject] {
        let pairs: [(StageSource, (Float, Float, Float))] = [
            (.vocal, vocal), (.center, center), (.left, left), (.right, right), (.ambience, ambience)
        ]
        var list = pairs.enumerated().map { idx, item in
            StageObject(id: idx, source: item.0, x: item.1.0, y: item.1.1, z: item.1.2, width: width)
        }
        for (i, sub) in subs.enumerated() {
            list.append(StageObject(id: list.count + i, source: .sub, x: sub.0, y: sub.1, z: sub.2))
        }
        return list
    }

    static let studio = StagePreset(
        id: defaultID, name: "Studio",
        objects: layout(
            vocal: (0, 0.42, 0.45), center: (0, 0.4, 0.52),
            left: (-0.62, 0.4, 0.42), right: (0.62, 0.4, 0.42),
            ambience: (0, 0.75, -0.7), width: 0.6, subs: [(0, 0.06, 0.55)]
        ),
        listener: StageListener(x: 0, y: 0.39, z: -0.2), roomSize: 0.18, walls: .wood, roomAmount: 0.35
    )

    static let all: [StagePreset] = [
        studio,
        StagePreset(
            id: "living", name: "Living Room",
            objects: layout(
                vocal: (0, 0.38, 0.6), center: (0, 0.3, 0.7),
                left: (-0.8, 0.36, 0.6), right: (0.8, 0.36, 0.6),
                ambience: (0, 0.6, -0.85), width: 0.9, subs: [(-0.85, 0.05, 0.85)]
            ),
            listener: StageListener(x: 0, y: 0.35, z: -0.15), roomSize: 0.30, walls: .soft, roomAmount: 0.45
        ),
        StagePreset(
            id: "front_row", name: "Front Row",
            objects: layout(
                vocal: (0, 0.3, 0.55), center: (0, 0.25, 0.75),
                left: (-0.45, 0.28, 0.6), right: (0.45, 0.28, 0.6),
                ambience: (0, 0.6, -0.8), width: 1.0, subs: [(-0.6, 0.04, 0.7), (0.6, 0.04, 0.7)]
            ),
            listener: StageListener(x: 0, y: 0.21, z: -0.3), roomSize: 0.60, walls: .wood, roomAmount: 0.55
        ),
        StagePreset(
            id: "on_stage", name: "On Stage",
            objects: layout(
                vocal: (0, 0.3, 0.25), center: (0, 0.25, -0.45),
                left: (-0.7, 0.28, 0.05), right: (0.7, 0.28, 0.05),
                ambience: (0, 0.5, 0.9), width: 1.0, subs: [(0, 0.04, -0.5)]
            ),
            listener: StageListener(x: 0, y: 0.27, z: 0), roomSize: 0.45, walls: .wood, roomAmount: 0.40
        ),
        StagePreset(
            id: "around", name: "All Around",
            objects: layout(
                vocal: (0, 0.38, 0.5), center: (0, 0.9, 0.1),
                left: (-0.75, 0.38, -0.35), right: (0.75, 0.38, -0.35),
                ambience: (0, 0.85, -0.6), width: 0.8, subs: [(0, 0.05, 0.6)]
            ),
            listener: StageListener(x: 0, y: 0.35, z: 0), roomSize: 0.30, walls: .soft, roomAmount: 0.40
        ),
        StagePreset(
            id: "hall", name: "Concert Hall",
            objects: layout(
                vocal: (0, 0.2, 0.55), center: (0, 0.18, 0.7),
                left: (-0.4, 0.2, 0.6), right: (0.4, 0.2, 0.6),
                ambience: (0, 0.6, -0.2), width: 1.0, subs: [(0, 0.02, 0.6)]
            ),
            listener: StageListener(x: 0, y: 0.15, z: -0.35), roomSize: 0.90, walls: .concrete, roomAmount: 0.70
        ),
    ]
}

struct StageSettings: Codable, Equatable {
    var enabled: Bool = false
    var presetID: String? = StagePresets.defaultID
    var objects: [StageObject] = StagePresets.studio.objects
    var listener: StageListener = StagePresets.studio.listener
    var roomSize: Float = StagePresets.studio.roomSize
    var walls: StageWalls = StagePresets.studio.walls
    var roomAmount: Float = StagePresets.studio.roomAmount
    var levelDb: Float = 0
    var onSpeakers: StageSpeakers = .stereo

    var box: StageBox {
        let w = 3.5 * pow(22.0 / 3.5, roomSize)
        return StageBox(width: w, depth: w * 1.3, height: 2.6 + 6.4 * pow(roomSize, 1.5))
    }

    func playsOn(speaker: Bool) -> Bool {
        enabled && !(speaker && onSpeakers == .off)
    }

    /// Serializes into the exact 133-float layout expected by `stage::Engine::setParams`.
    func toParams(speaker: Bool) -> [Float] {
        let count = Int(MOCHY_STAGE_PARAM_COUNT)
        var values = [Float](repeating: 0, count: count)
        let b = box
        let wet = playsOn(speaker: speaker)
        values[0] = wet ? 1 : 0
        values[1] = (speaker && onSpeakers == .stereo) ? 1 : 0
        values[2] = b.width
        values[3] = b.depth
        values[4] = b.height
        values[5] = walls.absorption
        values[6] = walls.damping
        values[7] = roomAmount
        values[8] = listener.x * b.width * 0.5
        values[9] = listener.y * b.height
        values[10] = listener.z * b.depth * 0.5
        values[11] = listener.yaw
        values[12] = pow(10, levelDb / 20)

        let soloing = objects.contains { $0.solo && !$0.muted }
        let copiesMax = Int(MOCHY_STAGE_COPIES)
        let stride = Int(MOCHY_STAGE_OBJ_STRIDE)
        let base = Int(MOCHY_STAGE_PARAM_OBJECTS)

        for source in StageSource.allCases {
            let matching = Array(objects.filter { $0.source == source }.prefix(copiesMax))
            guard !matching.isEmpty else { continue }
            for (i, obj) in matching.enumerated() {
                let gain: Float = (obj.muted || (soloing && !obj.solo)) ? 0 : pow(10, obj.levelDb / 20) / Float(matching.count)
                let slot = source.slotIndex * copiesMax + i
                let at = base + slot * stride
                values[at] = obj.x * b.width * 0.5
                values[at + 1] = obj.y * b.height
                values[at + 2] = obj.z * b.depth * 0.5
                values[at + 3] = gain
                values[at + 4] = obj.width
            }
        }
        return values
    }
}

/// Lock-guarded, actor-independent snapshot read on CoreAudio's real-time audio thread.
final class StageAudioSnapshot: @unchecked Sendable {
    static let shared = StageAudioSnapshot()
    private let lock = NSLock()
    private var params: [Float] = [Float](repeating: 0, count: Int(MOCHY_STAGE_PARAM_COUNT))
    private var enabled = false
    private var version: UInt64 = 1

    func write(enabled: Bool, params: [Float]) {
        lock.lock()
        self.enabled = enabled
        self.params = params
        self.version &+= 1
        lock.unlock()
    }

    func read() -> (enabled: Bool, params: [Float], version: UInt64) {
        lock.lock(); defer { lock.unlock() }
        return (enabled, params, version)
    }
}

/// Shared store bridging SwiftUI, UserDefaults persistence, HRTF loading, and real-time audio parameters.
@MainActor @Observable
final class StageStore {
    static let shared = StageStore()

    var settings: StageSettings {
        didSet { persist() }
    }
    private(set) var hrtfLoaded = false
    private(set) var liveLevels: [Float] = [Float](repeating: 0, count: Int(MOCHY_STAGE_KIND_COUNT))

    private init() {
        var initial = StageSettings()
        let raw = Pref.stageSettings.text
        if !raw.isEmpty, let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(StageSettings.self, from: data) {
            initial = decoded
        }
        initial.enabled = Pref.stageEnabled.on
        self.settings = initial
        loadHRTFIfNeeded()
        updateSnapshot()
    }

    func loadHRTFIfNeeded() {
        guard !hrtfLoaded else { return }
        if let url = Bundle.main.url(forResource: "stage_hrtf", withExtension: "bin"),
           let data = try? Data(contentsOf: url) {
            hrtfLoaded = data.withUnsafeBytes { buf -> Bool in
                guard let ptr = buf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
                return mochy_stage_load_hrtf(ptr, buf.count)
            }
        }
    }

    func setEnabled(_ on: Bool) {
        if on { loadHRTFIfNeeded() }
        settings.enabled = on
        Prefs.shared.set(.stageEnabled, on)
    }

    func applyPreset(_ preset: StagePreset) {
        settings.presetID = preset.id
        settings.objects = preset.objects
        settings.listener = preset.listener
        settings.roomSize = preset.roomSize
        settings.walls = preset.walls
        settings.roomAmount = preset.roomAmount
    }

    func updateLiveLevels(_ levels: [Float]) {
        guard levels.count == Int(MOCHY_STAGE_KIND_COUNT) else { return }
        liveLevels = levels
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings),
           let text = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(text, forKey: Pref.stageSettings.rawValue)
        }
        UserDefaults.standard.set(settings.enabled, forKey: Pref.stageEnabled.rawValue)
        updateSnapshot()
        Prefs.shared.set(.stageEnabled, settings.enabled)
    }

    func refreshRoute() {
        updateSnapshot()
    }

    private func updateSnapshot() {
        let port = AVAudioSession.sharedInstance().currentRoute.outputs.first?.portType
        let isSpeaker = (port == .builtInSpeaker || port == .airPlay || port == .HDMI)
        let params = settings.toParams(speaker: isSpeaker)
        let wet = settings.playsOn(speaker: isSpeaker)
        StageAudioSnapshot.shared.write(enabled: wet, params: params)
    }
}
