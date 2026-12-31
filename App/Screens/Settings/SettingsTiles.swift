import SwiftUI

/// The pages behind Settings.
enum Place: String, Hashable, CaseIterable, Identifiable {
    case audioLab, playback, audioQuality, customise, nowPlaying, appManager, appBehaviour, security, integrations, modules, devices, store, storage
    case equalizer, audioFX, stageRoom, soundMixer, transition, audioPass, sources, stats, socials, logs, contributors, support, playground, imports
    var id: String { rawValue }

    var title: String {
        switch self {
        case .audioLab: "Audio Lab"
        case .playback: "Playback"
        case .audioQuality: "Audio Quality"
        case .customise: "Customisation"
        case .nowPlaying: "Now playing"
        case .appManager: "App Manager"
        case .appBehaviour: "App behaviour"
        case .security: "Security & privacy"
        case .integrations: "Integrations"
        case .modules: "Module Manager"
        case .devices: "Device integration"
        case .store: "Module Store"
        case .storage: "Storage manager"
        case .equalizer: "Equalizer"
        case .audioFX: "Audio FX"
        case .stageRoom: "3D Sims"
        case .soundMixer: "Sound Mixer"
        case .transition: "Transition"
        case .audioPass: "Audio Pass"
        case .sources: "Sources"
        case .stats: "Listening stats"
        case .socials: "Socials"
        case .logs: "Chy’Logs"
        case .contributors: "App info & cool contributors"
        case .support: "Support the project"
        case .playground: "Developer playground"
        case .imports: "Import music"
        }
    }

    var icon: String {
        switch self {
        case .audioLab, .equalizer: "equalizer"
        case .playback: "play"
        case .audioQuality: "graphic_eq"
        case .customise: "palette"
        case .nowPlaying: "lyrics"
        case .appManager: "network_node"
        case .appBehaviour: "settings"
        case .security: "security"
        case .integrations: "integration"
        case .modules: "library_add"
        case .devices: "cast_connected"
        case .store, .sources: "puzzle"
        case .storage: "storage"
        case .audioFX: "sparks"
        case .stageRoom: "spatial_tracking_apple"
        case .soundMixer: "sliders"
        case .transition: "linear_scale"
        case .audioPass: "headset_applemusic"
        case .stats: "stats"
        case .socials: "connect_people"
        case .logs: "shortcut_chylog"
        case .contributors: "info"
        case .support: "favorite"
        case .playground: "biotech"
        case .imports: "sync"
        }
    }
}

/// A square of Settings with Mochy's drawing behind its name. Source: SettingsGridView.kt.
struct SettingsTile: View {
    let place: Place
    @Environment(Router.self) private var router

    var body: some View {
        Button { Haptic.tap(); router.open(.setting(place)) } label: {
            VStack(alignment: .leading, spacing: 7) {
                Ic(place.icon, 19).foregroundStyle(.white)
                Text(place.title).type(14.5, .medium, em: -0.03).foregroundStyle(.white.opacity(0.94)).lineLimit(1)
            }
            .padding(.horizontal, 16).padding(.bottom, 15)
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108, alignment: .bottomLeading)
            .background {
                if place == .store {
                    Image("mochy/mochy_discord").resizable().scaledToFit().padding(.trailing, 18).padding(.top, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                } else {
                    Canvas { context, size in TileArt.draw(place, &context, size) }
                }
            }
            .background(Theme.settingsCard)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(PressBounce(scale: 0.97))
        .grows(into: place)
        .accessibilityLabel(place.title)
        .accessibilityIdentifier("tile-" + place.rawValue)
    }
}

/// Mochy opens a page out of its tile. iOS 18 can do the same; before that the page slides in.
private struct ZoomSpace: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {
    var zoomSpace: Namespace.ID? {
        get { self[ZoomSpace.self] }
        set { self[ZoomSpace.self] = newValue }
    }
}

extension View {
    func grows(into place: Place) -> some View { grows(place, corner: 20) }
    /// This card becomes the page it opens. The page names the same id in `grown`.
    func grows<ID: Hashable>(_ id: ID, corner: CGFloat) -> some View { modifier(Grows(id: id, corner: corner)) }
    /// A page that no card opened, such as one from a menu, slides in.
    @ViewBuilder func grown<ID: Hashable>(from id: ID?, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *), let id { navigationTransition(.zoom(sourceID: id, in: space)) } else { self }
    }
}

private struct Grows<ID: Hashable>: ViewModifier {
    let id: ID
    let corner: CGFloat
    @Environment(\.zoomSpace) private var space
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let space {
            content.matchedTransitionSource(id: id, in: space) { [corner] in $0.clipShape(RoundedRectangle(cornerRadius: corner)) }
        } else {
            content
        }
    }
}

enum TileArt {
    static let hole = GraphicsContext.Shading.color(Theme.settingsCard)

    static func draw(_ place: Place, _ c: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: h * y) }
        func disc(_ center: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)) }
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ corner: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: corner)
        }
        func turn(_ degrees: Double, _ pivot: CGPoint) {
            c.translateBy(x: pivot.x, y: pivot.y); c.rotate(by: .degrees(degrees)); c.translateBy(x: -pivot.x, y: -pivot.y)
        }
        func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }

        switch place {
        case .audioLab:
            turn(20, at(0.78, 0.28))
            let x = w * 0.72
            for (dx, y, tall) in [(-22.0, -22.0, 72.0), (0, -24, 102), (22, -18, 74)] {
                c.fill(bar(x + dx, y, 16, tall, 8), with: .color(Color(hex: 0x42623B)))
            }
        case .audioQuality:
            let heights: [CGFloat] = [0.26, 0.48, 0.72, 0.42, 0.86, 0.62, 0.34, 0.56, 0.30]
            let start = w - CGFloat(heights.count) * 12 - 18
            for (i, share) in heights.enumerated() {
                c.fill(bar(start + CGFloat(i) * 12, h * 0.5 - h * share / 2, 7, h * share, 3.5), with: .color(Color(hex: i.isMultiple(of: 2) ? 0x334957 : 0x263540)))
            }
        case .playback:
            c.fill(rounded([at(0.62, 0.30), at(1.10, 0.34), at(0.80, 1.12)], radius: 14), with: .color(Color(hex: 0x342E42)))
        case .customise:
            c.fill(disc(at(0.84, 0.34), h * 0.86), with: .color(Color(hex: 0x23252C)))
            c.fill(disc(at(0.90, 0.06), h * 0.42), with: .color(Color(hex: 0x243B27)))
            c.fill(disc(at(0.72, 0.35), 11.5), with: .color(Color(hex: 0x7B4145)))
            c.fill(disc(at(0.80, 0.62), 11.5), with: .color(Color(hex: 0x396C3B)))
            c.fill(disc(at(0.91, 0.65), 11.5), with: .color(Color(hex: 0x34357A)))
        case .nowPlaying:
            turn(12, CGPoint(x: w * 0.62 + 42, y: 22))
            c.fill(bar(w * 0.62, -20, 84, 84, 18), with: .color(Color(hex: 0x1A5056)))
        case .appManager:
            var path = Path()
            path.move(to: CGPoint(x: w * 0.78, y: -10)); path.addLine(to: at(0.70, 0.32)); path.addLine(to: at(1.06, 0.44))
            path.move(to: at(0.72, 0.30)); path.addLine(to: CGPoint(x: w * 1.08, y: -6))
            c.stroke(path, with: .color(Color(hex: 0x1F5424)), style: round(11))
        case .appBehaviour:
            let center = at(0.88, 0.16)
            var gear = Path()
            for i in 0..<8 {
                let start = Double(i) * .pi / 4
                for (turn, r) in [(0.0, 35.0), (0.18, 46), (0.48, 46), (0.66, 35)] {
                    let a = start + turn * .pi / 4
                    let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
                    if gear.isEmpty { gear.move(to: p) } else { gear.addLine(to: p) }
                }
            }
            gear.closeSubpath()
            c.fill(gear, with: .color(Color(hex: 0x33394E)))
            c.fill(disc(center, 16), with: hole)
        case .security:
            let brown = GraphicsContext.Shading.color(Color(hex: 0x5A3F21))
            let x = w * 0.84, y = h * 0.72, sw: CGFloat = 44, sh: CGFloat = 50
            turn(-12, CGPoint(x: x, y: y))
            var shield = Path()
            shield.move(to: CGPoint(x: x, y: y - sh))
            shield.addCurve(to: CGPoint(x: x + sw, y: y - sh * 0.52), control1: CGPoint(x: x + sw * 0.55, y: y - sh * 0.85), control2: CGPoint(x: x + sw, y: y - sh * 0.68))
            shield.addLine(to: CGPoint(x: x + sw, y: y + sh * 0.10))
            shield.addCurve(to: CGPoint(x: x, y: y + sh * 1.06), control1: CGPoint(x: x + sw, y: y + sh * 0.62), control2: CGPoint(x: x + sw * 0.45, y: y + sh * 0.90))
            shield.addCurve(to: CGPoint(x: x - sw, y: y + sh * 0.10), control1: CGPoint(x: x - sw * 0.45, y: y + sh * 0.90), control2: CGPoint(x: x - sw, y: y + sh * 0.62))
            shield.addLine(to: CGPoint(x: x - sw, y: y - sh * 0.52))
            shield.addCurve(to: CGPoint(x: x, y: y - sh), control1: CGPoint(x: x - sw, y: y - sh * 0.68), control2: CGPoint(x: x - sw * 0.55, y: y - sh * 0.85))
            c.fill(shield, with: brown)
            var shackle = Path()
            let top = y - 3
            shackle.move(to: CGPoint(x: x - 9, y: top + 3)); shackle.addLine(to: CGPoint(x: x - 9, y: top - 1.35))
            shackle.addArc(center: CGPoint(x: x, y: top - 1.35), radius: 9, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            shackle.addLine(to: CGPoint(x: x + 9, y: top + 3))
            c.stroke(shackle, with: hole, style: round(4.5))
            c.fill(bar(x - 14, top, 28, 22, 5), with: hole)
            c.fill(disc(CGPoint(x: x, y: top + 10.5), 2.8), with: brown)
        case .integrations:
            let green = GraphicsContext.Shading.color(Color(hex: 0x414E34))
            let x = w * 0.78, y = h * 0.25
            var stem = Path()
            stem.move(to: CGPoint(x: x, y: y - 20)); stem.addLine(to: CGPoint(x: x + 3, y: -14))
            stem.move(to: CGPoint(x: x - 14, y: -6)); stem.addLine(to: CGPoint(x: x - 14, y: 12))
            stem.move(to: CGPoint(x: x + 20, y: y - 3)); stem.addLine(to: CGPoint(x: w + 12, y: y - 10))
            c.stroke(disc(CGPoint(x: x, y: y), 20), with: green, style: round(6.5))
            c.fill(disc(CGPoint(x: x, y: y), 7), with: green)
            c.stroke(stem, with: green, style: round(6.5))
        case .modules:
            let grey = Color(hex: 0x474952)
            let x = w * 0.74, y = h * 0.26, r: CGFloat = 21, dx = r * 0.88, dy = r * 0.5
            let arc = Path { $0.addArc(center: CGPoint(x: x, y: y + 1), radius: 43.5, startAngle: .degrees(-70), endAngle: .degrees(55), clockwise: false) }
            c.stroke(arc, with: .color(grey.opacity(0.75)), style: round(6))
            c.stroke(Path { $0.move(to: CGPoint(x: x - 22, y: -10)); $0.addLine(to: CGPoint(x: x - 8, y: y - 16)) }, with: .color(grey.opacity(0.75)), style: round(5))
            var cube = Path()
            cube.addLines([CGPoint(x: x, y: y - r), CGPoint(x: x + dx, y: y - dy), CGPoint(x: x + dx, y: y + dy), CGPoint(x: x, y: y + r), CGPoint(x: x - dx, y: y + dy), CGPoint(x: x - dx, y: y - dy)])
            cube.closeSubpath()
            c.fill(cube, with: .color(grey))
            var seams = Path()
            for end in [CGPoint(x: x - dx, y: y - dy), CGPoint(x: x + dx, y: y - dy), CGPoint(x: x, y: y + r)] { seams.move(to: end); seams.addLine(to: CGPoint(x: x, y: y)) }
            c.stroke(seams, with: hole, lineWidth: 2.6)
        case .devices:
            let back = bar(w * 0.54, -14, w * 0.28, h * 0.66, 14)
            c.fill(back, with: .color(Color(hex: 0x1E1E21)))
            c.stroke(back, with: .color(Color(hex: 0x39393E)), lineWidth: 1.6)
            c.fill(bar(w * 0.85, h * 0.34, w * 0.22, h * 0.82, 14), with: .color(Color(hex: 0x3D3D42)))
        case .storage:
            let x = w - 76
            turn(12, at(0.86, 0.5))
            c.fill(bar(x + 4, -10, 104, 24, 5), with: .color(Color(hex: 0x56657A)))
            for i in 0..<3 {
                let y = 20 + CGFloat(i) * 24
                c.fill(bar(x, y, 104, 18, 5), with: .color(Color(hex: 0x617188)))
                c.fill(disc(CGPoint(x: x + 64, y: y + 9), 2.4), with: hole)
            }
        default: break
        }
    }

    /// A closed shape with its corners cut round, `radius` along each side.
    static func rounded(_ points: [CGPoint], radius: CGFloat? = nil, share: CGFloat = 0.26) -> Path {
        var path = Path()
        for (i, corner) in points.enumerated() {
            func toward(_ other: CGPoint) -> CGPoint {
                let length = hypot(other.x - corner.x, other.y - corner.y)
                let t = radius.map { $0 / max(length, 0.001) } ?? share
                return CGPoint(x: corner.x + (other.x - corner.x) * t, y: corner.y + (other.y - corner.y) * t)
            }
            let start = toward(points[(i + points.count - 1) % points.count])
            if i == 0 { path.move(to: start) } else { path.addLine(to: start) }
            path.addQuadCurve(to: toward(points[(i + 1) % points.count]), control: corner)
        }
        path.closeSubpath()
        return path
    }

    static func star(_ center: CGPoint, _ outer: CGFloat, _ inner: CGFloat, turned degrees: Double) -> Path {
        rounded((0..<10).map { i in center.around(i.isMultiple(of: 2) ? outer : inner, degrees - 90 + Double(i) * 36) })
    }

    static func polygon(_ center: CGPoint, _ radius: CGFloat, sides: Int, turned degrees: Double) -> Path {
        rounded((0..<sides).map { i in center.around(radius, degrees - 90 + Double(i) * 360 / Double(sides)) }, share: 0.28)
    }
}

extension CGPoint {
    /// The point `radius` away in a direction: 0 is right, 90 is down.
    func around(_ radius: CGFloat, _ degrees: Double) -> CGPoint {
        let a = CGFloat(degrees * .pi / 180)
        return CGPoint(x: x + radius * cos(a), y: y + radius * sin(a))
    }
}
