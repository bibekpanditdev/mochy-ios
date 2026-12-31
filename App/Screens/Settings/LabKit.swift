import SwiftUI

/// Colours of the Audio Lab. Source: ui/screens/audiolab/AudioLabKit.kt.
enum Lab {
    static let card = Color(hex: 0x1C1C1E), stage = Color(hex: 0x0E0E10), line = Color(hex: 0x2E2E32), row = Color(hex: 0x26262A), chip = Color(hex: 0x232327)
    static let soft = Color(hex: 0x9A9AA0), faint = Color(hex: 0x5C5C63), dim = Color(hex: 0x8A8A8E), pale = Color(hex: 0xD1D1D6), warn = Color(hex: 0xFF8A80)
    static let nodes = [0xF28BA8, 0xF2A46B, 0xF2D46B, 0x8FD98B, 0x6BD9C4, 0x6BBAF2, 0x8C9EF2, 0xB98CF2, 0xE08CF2, 0xF26B6B].map { Color(hex: UInt32($0)) }
    static let blue = nodes[5], pink = nodes[0], green = nodes[3], red = nodes[9]

    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    static func signed(_ value: Double, _ digits: Int = 1) -> String { (value > 0 ? "+" : "") + String(format: "%.\(digits)f", value) }
}

// MARK: The page

/// The two-line title of a lab page.
struct LabHeading {
    /// Inter's own. Mochy's code asks for less, but Android ignores that for single lines.
    static let lineHeight: CGFloat = 1.21
    let first: String
    let second: String
    var sizes: (CGFloat, CGFloat) = (46, 46)
    var dim = (false, false)
    var badge: String?
    var note: String?
}

/// The frame of the Audio Lab's pages: a dotted header with a big title, and a black sheet that slides over it.
/// Source: ui/screens/audiolab/AudioLabPage.kt.
struct LabPage<Art: View, Content: View>: View {
    let heading: LabHeading
    let art: Art
    let content: Content
    @State private var fold = Fold()
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router

    init(_ heading: LabHeading, @ViewBuilder art: () -> Art = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.heading = heading
        self.art = art()
        self.content = content()
    }

    private var scale: CGFloat { min(max(screen.size.width / 400, 1), 1.6) }
    /// Where the sheet begins.
    private var top: CGFloat {
        let lines = (heading.sizes.0 + heading.sizes.1) * LabHeading.lineHeight * scale
        return screen.top + 64 + lines + (heading.note == nil ? 0 : 20) + 66
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, minHeight: max(screen.size.height - top, 0), alignment: .topLeading)
                    .padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 32)
                    // Black goes on past the end, so nothing shows when the page is pulled too far.
                    .background { UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40).fill(.black).padding(.bottom, -900) }
                    .padding(.top, top)
                    .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { fold.amount = $0 }
            }
            .clearsBars()
            .scrollDismissesKeyboard(.immediately)
            .background(alignment: .top) { LabBackdrop(heading: heading, scale: scale, top: top, fold: fold) { art } }
            .overlay(alignment: .top) { LabBar(top: top, fold: fold) }
            .ignoresSafeArea(edges: .top)
            .background(.black)
            .task {
                guard let wanted = router.highlight else { return }
                router.highlight = nil
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(Motion.fade) { proxy.scrollTo(wanted, anchor: .center) }
            }
        }
    }
}

/// What the sheet slides over. It sinks back, dims and blurs as it is covered.
private struct LabBackdrop<Art: View>: View {
    let heading: LabHeading
    let scale: CGFloat
    let top: CGFloat
    let fold: Fold
    @ViewBuilder let art: Art
    @Environment(\.screen) private var screen

    var body: some View {
        let covered = (fold.amount / top).clamped
        ZStack(alignment: .top) {
            ZStack { Color(hex: 0x141416); DotGrid(step: 12, dot: 1.8, light: 0.06) }.opacity(Double(1 - covered * 0.4))
            ZStack(alignment: .topLeading) {
                art.frame(width: screen.size.width / 2, height: top + 64 - screen.top - 24, alignment: .bottomLeading).clipped()
                    .padding(.top, screen.top + 24).frame(maxWidth: .infinity, alignment: .trailing)
                title.padding(.leading, 24).padding(.top, screen.top + 64).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scaleEffect(1 - covered * 0.07, anchor: .top).softBlur(covered * 18).opacity(Double(1 - covered * 0.4))
        }
        .opacity(fold.amount > top + 40 ? 0 : 1)
        .background(.black)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            line(heading.first, heading.sizes.0, em: -0.035, dim: heading.dim.0)
            HStack(spacing: 12) {
                line(heading.second, heading.sizes.1, em: -0.04, dim: heading.dim.1).offset(y: -2)
                if let badge = heading.badge {
                    Text(badge).type(13, .medium, em: 0.08).foregroundStyle(Color(hex: 0xFFD866)).padding(.horizontal, 12).padding(.vertical, 3)
                        .background(Color(hex: 0x2C2C2E), in: Capsule()).overlay(Capsule().strokeBorder(Color(hex: 0xFFF59D), lineWidth: 1.5))
                }
            }
            if let note = heading.note {
                Text(note.uppercased()).font(.system(size: 10, design: .monospaced)).tracking(0.6).foregroundStyle(Lab.dim).lineLimit(2).frame(maxWidth: 220, alignment: .leading).padding(.top, 8)
            }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func line(_ text: String, _ size: CGFloat, em: CGFloat, dim: Bool) -> some View {
        Text(text).type(size * scale, .bold, em: em).foregroundStyle(dim ? Lab.dim : .white).lineLimit(1).fixedSize().frame(height: size * scale * LabHeading.lineHeight)
    }
}

/// The back button, and the shade under the status bar once the sheet is up there.
private struct LabBar: View {
    let top: CGFloat
    let fold: Fold
    @Environment(\.screen) private var screen
    @Environment(Router.self) private var router
    private static let shade: [Gradient.Stop] = [(0, 1), (0.38, 0.94), (0.52, 0.8), (0.64, 0.56), (0.76, 0.3), (0.88, 0.1), (1, 0)].map { .init(color: .black.opacity($0.1), location: $0.0) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: Self.shade, startPoint: .top, endPoint: .bottom).frame(height: screen.top + 88)
                .opacity(Double(((fold.amount - top + screen.top + 64) / 48).clamped)).allowsHitTesting(false)
            Button { Haptic.tap(); router.close() } label: {
                Ic("arrow_back_ios", 15).foregroundStyle(.white).frame(width: 32, height: 32).background(Color(hex: 0x5E5E62), in: Circle()).padding(6).contentShape(Circle())
            }
            .buttonStyle(PressBounce())
            .accessibilityLabel("Back").accessibilityIdentifier("back")
            .padding(.leading, 18).padding(.top, screen.top + 8)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The grey heading between two cards.
struct LabTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).type(22, .bold, em: -0.02).foregroundStyle(Color(hex: 0x8E8E93)).padding(.leading, 4).padding(.top, 6).padding(.bottom, 12).accessibilityAddTraits(.isHeader)
    }
}

// MARK: Cards

struct LabCard<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding).background(Lab.card, in: RoundedRectangle(cornerRadius: 26))
    }
}

/// The part of a card with its sliders.
struct LabPanel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 12).background(Lab.row, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct LabNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).type(12, .regular, em: -0.01).lineSpacing(2).foregroundStyle(Lab.soft).fixedSize(horizontal: false, vertical: true)
    }
}

/// The small spaced capitals inside a panel.
struct LabCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text.uppercased()).type(11, .semibold, em: 0.118).foregroundStyle(Lab.soft).padding(.vertical, 2) }
}

/// The capitals above a card, with small actions at the end.
struct LabSection<Actions: View>: View {
    let text: String
    let actions: Actions
    init(_ text: String, @ViewBuilder actions: () -> Actions = { EmptyView() }) { self.text = text; self.actions = actions() }
    var body: some View {
        HStack(spacing: 16) {
            Text(text.uppercased()).type(12, .semibold, em: 0.117).foregroundStyle(Lab.soft).accessibilityAddTraits(.isHeader)
            Spacer()
            actions
        }
        .padding(.horizontal, 4).padding(.bottom, 10).frame(minHeight: 30)
    }
}

struct LabAction: View {
    let title: String
    let icon: String
    var on = true
    let action: () -> Void
    init(_ title: String, _ icon: String, on: Bool = true, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.on = on; self.action = action }
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 6) { Ic(icon, 16); Text(title).type(14, .semibold, em: -0.02) }.foregroundStyle(on ? .white : Lab.faint).padding(.vertical, 6).padding(.horizontal, 6).contentShape(Rectangle())
        }
        .buttonStyle(PressBounce(scale: 0.95)).disabled(!on)
    }
}

/// A line with a switch. `why` is set when an iPhone can't do it: it is dimmed then and tells so.
struct LabToggle: View {
    let title: String
    var detail: String?
    var dot = false
    let on: Bool
    var id: String?
    var why: String?
    let flip: () -> Void
    @Environment(Router.self) private var router

    init(_ title: String, _ pref: Pref, detail: String? = nil, dot: Bool = false) {
        self.init(title, detail: detail, dot: dot, on: Prefs.shared.on(pref), id: "switch-" + pref.rawValue) { Prefs.shared.set(pref, !pref.on) }
    }
    init(_ title: String, detail: String? = nil, dot: Bool = false, on: Bool, id: String? = nil, why: String? = nil, flip: @escaping () -> Void = {}) {
        self.title = title; self.detail = detail; self.dot = dot; self.on = on; self.id = id; self.why = why; self.flip = flip
    }

    var body: some View {
        Button { if let why { Haptic.tap(); router.say(why) } else { Haptic.tick(); flip() } } label: {
            HStack(spacing: 12) {
                if dot { Circle().fill(.white).frame(width: 20, height: 20) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).type(15, .semibold, em: -0.02).foregroundStyle(.white)
                    if let detail { Text(detail).type(12, .regular, em: -0.01).foregroundStyle(Lab.soft).contentTransition(.opacity) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                MochySwitch(on: on)
            }
            .padding(.horizontal, 6).padding(.vertical, 8).opacity(why == nil ? 1 : 0.4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).id(title)
        .accessibilityAddTraits(.isToggle).accessibilityLabel(title).accessibilityValue(on ? "On" : "Off").accessibilityHint(why ?? detail ?? "")
        .accessibilityIdentifier(id ?? "switch-" + title)
    }
}

/// Small capsules in a row that scrolls sideways. The chosen one is white.
struct Chips: View {
    let names: [String]
    let selected: String
    /// The room at both ends, so the row can reach the edges of what it is in.
    var inset: CGFloat = 20
    var dot: (Int) -> Color? = { _ in nil }
    /// A round plus before or after the others.
    var add: (label: String, first: Bool, action: () -> Void)?
    /// Holding one that can be changed.
    var hold: ((String) -> Void)?
    let pick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if let add, add.first { plus(add.label, add.action) }
                ForEach(Array(names.enumerated()), id: \.offset) { i, name in chip(i, name) }
                if let add, !add.first { plus(add.label, add.action) }
            }
            .padding(.horizontal, inset)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private func chip(_ i: Int, _ name: String) -> some View {
        let on = name == selected
        let face = HStack(spacing: 8) {
            if let dot = dot(i) { Circle().fill(on && dot == .white ? .black : dot).frame(width: 8, height: 8) }
            Text(name).type(14, .semibold, em: -0.02)
        }
        .foregroundStyle(on ? .black : .white).padding(.horizontal, 16).frame(height: 38).background(on ? .white : Lab.chip, in: Capsule()).contentShape(Capsule())
        if let hold {
            face.onTapGesture { Haptic.tick(); pick(name) }.onLongPressGesture { Haptic.tap(); hold(name) }
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction(named: "Edit") { hold(name) }
        } else {
            Button { Haptic.tick(); pick(name) } label: { face }.buttonStyle(PressBounce(scale: 0.95)).accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private func plus(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); action() } label: { Ic("add", 18).foregroundStyle(.white).frame(width: 38, height: 38).background(Lab.chip, in: Circle()).contentShape(Circle()) }
            .buttonStyle(PressBounce(scale: 0.95)).accessibilityLabel(label)
    }
}

/// Two or three choices with a white pill that slides between them.
struct LabSegments: View {
    let names: [String]
    let selected: String
    var height: CGFloat = 48
    let pick: (String) -> Void
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(names, id: \.self) { name in
                let on = name == selected
                Button { Haptic.tick(); pick(name) } label: {
                    Text(name).type(15, .semibold, em: -0.02).foregroundStyle(on ? .black : Lab.soft).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if on { Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: space) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4).frame(height: height)
        .background(Lab.card, in: Capsule()).overlay(Capsule().strokeBorder(Lab.line, lineWidth: 1))
        .animation(Motion.spring(0.82, 520), value: selected)
    }
}

/// A name, its value, and the bar.
struct LabSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    var on = true
    let label: (Double) -> String

    init(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 0, on: Bool = true, label: @escaping (Double) -> String) {
        self.title = title; _value = value; self.range = range; self.step = step; self.on = on; self.label = label
    }
    /// For a setting that is kept as it is shown.
    init(_ title: String, _ pref: Pref, _ range: ClosedRange<Double>, step: Double = 0, on: Bool = true, label: @escaping (Double) -> String) {
        self.init(title, Binding(get: { Prefs.shared.number(pref) }, set: { Prefs.shared.set(pref, $0) }), range, step: step, on: on, label: label)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(title); Spacer(); Text(label(value)).monospacedDigit() }.type(13, .semibold, em: -0.01).foregroundStyle(.white)
            MochySlider(value: $value, range: range, step: step, height: 6).accessibilityLabel(title).accessibilityValue(label(value))
        }
        .padding(.vertical, 2).opacity(on ? 1 : 0.4).disabled(!on).id(title)
    }
}

/// A closed list that rolls open in place.
struct LabSelect: View {
    let names: [String]
    let selected: String
    let label: String
    let pick: (String) -> Void
    @State private var open = false

    var body: some View {
        VStack(spacing: 0) {
            Button { Haptic.tick(); open.toggle() } label: {
                HStack {
                    Text(selected).type(15, .semibold, em: -0.02).foregroundStyle(.white)
                    Spacer()
                    Ic("expand_more", 22).foregroundStyle(open ? .white : Lab.soft).rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.leading, 16).padding(.trailing, 12).frame(height: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(label).accessibilityValue(selected).accessibilityIdentifier("select-" + label)
            if open {
                VStack(spacing: 0) {
                    Lab.line.frame(height: 1).padding(.horizontal, 12)
                    VStack(spacing: 0) {
                        ForEach(names, id: \.self) { name in
                            Button { Haptic.tick(); pick(name); open = false } label: {
                                HStack { Text(name).type(15, .medium, em: -0.02).foregroundStyle(.white); Spacer(); if name == selected { Ic("check", 18).foregroundStyle(.white) } }
                                    .padding(.horizontal, 10).frame(height: 44).background(name == selected ? Lab.row : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(name == selected ? .isSelected : [])
                        }
                    }
                    .padding(6)
                }
                .transition(.opacity)
            }
        }
        .background(Color(hex: 0x141416)).clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: open ? 0x3C3C42 : 0x2A2A2F), lineWidth: 1))
        .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.24), value: open)
    }
}

// MARK: Names of the user's own presets

/// What the preset sheet is for.
struct PresetJob: Identifiable {
    var id: String { place + name }
    let place: String
    let icon: String
    let example: String
    /// Empty for a new one.
    var name = ""
    let taken: [String]
    let save: (String) -> Void
    var delete: (() -> Void)?
}

/// Source: ui/screens/audiolab/PresetSheet.kt.
struct PresetSheet: View {
    let job: PresetJob
    @State private var text = ""
    @State private var asking = false
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let same = { (other: String) in other.localizedCaseInsensitiveCompare(typed) == .orderedSame }
        let taken = !typed.isEmpty && !same(job.name) && job.taken.contains(where: same)
        let ready = !typed.isEmpty && !taken
        SheetFrame {
            HStack(spacing: 12) {
                Ic(job.icon, 20).foregroundStyle(.white).frame(width: 42, height: 42).background(.white.opacity(0.08), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.name.isEmpty ? "New preset" : "Edit preset").type(18, .bold, em: -0.03).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Text(job.place).type(13, .medium, em: -0.02).foregroundStyle(Lab.soft)
                }
                Spacer()
                if job.delete != nil { RoundIcon(icon: "delete", label: "Delete preset") { asking = true } }
            }
            .padding(.bottom, 20)
            Text("Preset name").type(13, .semibold, em: -0.02).foregroundStyle(Lab.soft).padding(.leading, 4).padding(.bottom, 10)
            TextField("Preset name", text: $text, prompt: Text(job.example).foregroundStyle(.white.opacity(0.35)))
                .type(16, .medium, em: -0.02).foregroundStyle(.white).focused($typing).submitLabel(.done)
                .padding(.horizontal, 16).frame(height: 52).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18)).accessibilityIdentifier("preset-name")
                .onSubmit { if ready { save(typed) } }
                .onChange(of: text) { if text.count > 32 { text = String(text.prefix(32)) } }
            if taken { Text("You already have a preset with this name").type(13, .medium, em: -0.02).foregroundStyle(Lab.warn).padding(.leading, 4).padding(.top, 8) }
            WideButton(title: "OK") { save(typed) }.opacity(ready ? 1 : 0.4).disabled(!ready).padding(.top, 14)
        }
        .onAppear { text = job.name; typing = true }
        .alert("Delete “\(job.name)”?", isPresented: $asking) {
            Button("Delete", role: .destructive) { job.delete?(); dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It's gone for good, but the sound you have right now stays as it is.") }
    }

    private func save(_ name: String) { job.save(name); dismiss() }
}

// MARK: Moving pictures

/// What a picture knows from one frame to the next: how loud the song is, and numbers on their way to a new value.
final class Beat {
    private(set) var level = 0.0
    /// Jumps up on a hit and sinks again.
    private(set) var punch = 0.0
    /// The loudness of the last two seconds or so, oldest first.
    private(set) var trail = [Double](repeating: 0.005, count: 56)
    /// Seconds since the last frame. 0 when the pictures stand still.
    private(set) var passed = 0.0
    private var last = 0.0
    private var saved = 0.0
    private var numbers: [String: Double] = [:]

    /// `still` is for pictures that rest: every number is where it should be at once.
    func step(to time: Double, heard: Double, still: Bool = false) {
        passed = last == 0 || still ? 0 : min(max(time - last, 0), 0.05)
        last = time
        punch = max(punch * exp(-passed * 7), min(max((heard - level) * 4, 0), 1))
        level += (heard - level) * (1 - exp(-passed / (heard > level ? 0.03 : 0.18)))
        saved += passed
        if saved > 1.0 / 24 { saved = 0; trail.removeFirst(); trail.append(min(max(heard * 1.2, 0.005), 1.4)) }
    }

    /// Follows a value softly. Without motion it is there at once.
    func ease(_ name: String, _ target: Double, speed: Double = 9) -> CGFloat {
        let now = numbers[name] ?? target
        let next = passed == 0 ? target : now + (target - now) * (1 - exp(-passed * speed))
        numbers[name] = next
        return CGFloat(next)
    }
    /// Adds up over time, for things that turn.
    func run(_ name: String, _ perSecond: Double) -> CGFloat {
        numbers[name, default: 0] += passed * perSecond
        return CGFloat(numbers[name] ?? 0)
    }

    @MainActor static func heard(_ player: PlayerModel, at time: Double) -> Double {
        guard let sound = player.isPlaying ? player.stream.tap.latest() : nil else { return 0.22 + 0.1 * sin(time * 2.1) + 0.08 * sin(time * 5.3 + 1) + 0.05 * sin(time * 11) }
        let part = sound.mono.suffix(1024)
        return min(Double((part.reduce(0) { $0 + $1 * $1 } / Float(part.count)).squareRoot()) * 2.4, 1)
    }
}

/// A dark stage with a drawing that moves with the song. It rests while it is off the screen.
struct LabPicture: View {
    var height: CGFloat = 132
    var moves = true
    let draw: (inout GraphicsContext, CGSize, Double, Beat) -> Void
    @State private var beat = Beat()
    @State private var seen = false
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 40, paused: !seen || !moves || still)) { now in
            // Small enough that sines keep their precision.
            let time = now.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36000)
            let _ = beat.step(to: time, heard: Beat.heard(player, at: time), still: !moves || still)
            Canvas { context, size in draw(&context, size, time, beat) }
        }
        .frame(height: height).background(Lab.stage).clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Lab.line, lineWidth: 1))
        .onGeometryChange(for: Bool.self) { geo in
            let frame = geo.frame(in: .scrollView), page = geo.bounds(of: .scrollView)?.height ?? 0
            return frame.maxY > 0 && frame.minY < page
        } action: { seen = $0 }
        .accessibilityHidden(true)
    }
}

extension GraphicsContext {
    func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat = 1, dash: [CGFloat] = [], phase: CGFloat = 0) {
        stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: dash, dashPhase: phase))
    }
    func dot(_ at: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
    }
    func ring(_ at: CGPoint, _ radius: CGFloat, _ color: Color, _ width: CGFloat = 1) {
        stroke(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)), with: .color(color), lineWidth: width)
    }
    /// A line that follows `y` from left to right.
    func curve(_ from: CGFloat, _ to: CGFloat, _ color: Color, _ width: CGFloat = 1.6, by step: CGFloat = 1.5, y: (CGFloat) -> CGFloat) {
        stroke(Path { path in
            path.move(to: CGPoint(x: from, y: y(from)))
            for x in stride(from: from + step, through: to, by: step) { path.addLine(to: CGPoint(x: x, y: y(x))) }
        }, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}
