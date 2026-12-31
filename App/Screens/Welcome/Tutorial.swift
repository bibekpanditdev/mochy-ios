import SwiftUI

/// Three small lessons on a phone in the page: hold the cover, swipe it, open the menu. Sources: onboarding/TutorialPages.kt and TutorialPlayer.kt.
struct TutorialPage: View {
    let next: () -> Void
    @Environment(\.screen) private var screen
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lesson = 0
    /// How far the lesson is: each right move brings the next task, the last number means done.
    @State private var stage = 0
    /// The task alone on the phone, before the player shows.
    @State private var telling = true
    @State private var swipe: CGFloat = 0
    @State private var song = 0
    @State private var sheet: CGFloat = 0

    private struct Lesson { let icon: String, text: String }
    private static let names = ["player editor", "player gestures", "player menu"]
    private static let lessons: [[Lesson]] = [
        [Lesson(icon: "touch_hold", text: "Hold the player cover")],
        [Lesson(icon: "swipe", text: "Swipe the cover left or right"), Lesson(icon: "swipe", text: "Now swipe the bottom card")],
        [Lesson(icon: "expand_more", text: "Tap the chevron button to open quick actions"), Lesson(icon: "more_horiz", text: "Tap Other menu to open the settings sheet")],
    ]
    private static let ends = ["That opens the editor. Pick a style, move things around, make it yours.", "The cover skips songs, the card flips between lyrics and what's up next.",
                               "More song options and player settings live in this sheet. Swipe down to close any sheet."]
    private static let songs = [("Blue Afternoon", "Mochy", "and the whole city hums along"), ("Coffee Run", "Mochy", "one more cup and then we go")]
    private var done: Bool { stage >= Self.lessons[lesson].count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tutorial").type(30, .bold, em: -0.04).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(lesson + 1)/3 · \(Self.names[lesson])").type(12, .medium, em: -0.02).foregroundStyle(Paper.muted)
            }
            Text("The basics of using Mochy").type(15, .semibold, em: -0.03).foregroundStyle(Paper.muted).padding(.top, 4)
            phone.padding(.top, 20).padding(.horizontal, 2)
        }
        .padding(.horizontal, 28).padding(.top, 64)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            HStack(spacing: 12) {
                PaperButton(done ? (lesson == 2 ? "Finish" : "Next") : "Skip", dark: !done) { advance() }
                Button { Haptic.tap(); advance() } label: {
                    Ic("navigate_next", 22).foregroundStyle(.white.opacity(done ? 1 : 0.4)).frame(width: 50, height: 50).background(Color(hex: done ? 0x5E5E5E : 0x2C2C2C), in: Circle())
                }
                .buttonStyle(PressBounce(scale: 0.92)).disabled(!done).accessibilityLabel("Next lesson")
            }
            .padding(.horizontal, 34).padding(.bottom, max(screen.bottom, 18)).padding(.top, 60)
            .background(LinearGradient(colors: [Paper.page.opacity(0), Paper.page, Paper.page], startPoint: .top, endPoint: .bottom))
        }
        .task(id: "\(lesson) \(stage)") {
            telling = true
            try? await Task.sleep(for: .seconds(done ? 0.3 : 1.7))
            if !Task.isCancelled { withAnimation(Motion.spring(0.9, 200)) { telling = false } }
        }
    }

    private func advance() {
        guard lesson < 2 else { return next() }
        withAnimation(still ? .easeInOut(duration: 0.2) : Motion.spring(0.9, 200)) { lesson += 1; stage = 0; swipe = 0; sheet = 0 }
    }

    private func passed() {
        Haptic.tap()
        withAnimation(Motion.spring(0.82, 240)) { stage += 1 }
    }

    // MARK: The phone

    private var phone: some View {
        let w: CGFloat = screen.size.width - 60
        return ZStack {
            Color(hex: 0x2C2C2C)
            player(w).opacity(telling && !done ? 0 : 1).blur(radius: telling && !done ? 14 : 0)
            if telling, !done {
                VStack(spacing: 14) {
                    Ic(Self.lessons[lesson][stage].icon, 34)
                    Text(Self.lessons[lesson][stage].text).type(17, .bold, em: -0.035).multilineTextAlignment(.center)
                }
                .foregroundStyle(Paper.subtitle).padding(30).offset(y: -60)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .frame(width: w - 16, height: screen.size.height * 0.74)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous))
        .padding([.top, .horizontal], 8)
        .background(Color(hex: 0x3A3A3A), in: UnevenRoundedRectangle(topLeadingRadius: 42, topTrailingRadius: 42, style: .continuous))
        .animation(Motion.spring(0.9, 200), value: telling)
    }

    private func player(_ w: CGFloat) -> some View {
        let edited = lesson == 0 && done, words = Self.songs[song]
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: song == 0 ? 0x2B4C6B : 0x6B4A2B), Color(hex: 0x17181A)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 0) {
                CoverImage(.generated(words.0), large: true).frame(width: w - 16, height: w * 0.98)
                    .mask { LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .overlay { if !done, !telling { Pointer(kind: lesson == 0 ? .hold : lesson == 1 && stage == 0 ? .sideways : .none) } }
                    .offset(x: swipe)
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.45) { if lesson == 0, !done { passed() } }
                    .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { if lesson == 1 { swipe = $0.translation.width } }.onEnded { value in
                        guard lesson == 1 else { return }
                        let far = abs(value.translation.width) > 50
                        if far { song = 1 - song }
                        withAnimation(Motion.spring(0.8, 320)) { swipe = 0 }
                        if far, stage == 0 { passed() }
                    })
                    .accessibilityElement().accessibilityLabel("Cover").accessibilityIdentifier("tutorial-cover")
                    .accessibilityAction { if (lesson == 0 && !done) || (lesson == 1 && stage == 0) { passed() } }
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(words.0).type(19, .bold).lineLimit(1)
                        Text(words.1).type(13, .semibold).opacity(0.7)
                    }
                    Spacer()
                    round("heart")
                    Button { Haptic.tap(); if lesson == 2, stage == 0 { passed() } } label: {
                        round("expand_more").rotationEffect(.degrees(lesson == 2 && stage > 0 ? 0 : 180)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(-5)
                        .overlay { if lesson == 2, stage == 0, !telling { Pointer(kind: .tap) } }
                        .accessibilityLabel("Menu").accessibilityIdentifier("tutorial-menu")
                }
                .padding(.horizontal, 22).offset(y: -18)
                Capsule().fill(.white.opacity(0.3)).frame(height: 4).overlay(alignment: .leading) { Capsule().frame(width: w * 0.27) }.padding(.horizontal, 22)
                HStack { Text("1:12"); Spacer(); Text("-2:04") }.type(11, .semibold, em: 0).padding(.horizontal, 22).padding(.top, 8)
                HStack(spacing: 44) {
                    SkipGlyph(unit: 0.24, trigger: 0).scaleEffect(x: -1)
                    PlayPauseGlyph(playing: true, height: 32)
                    SkipGlyph(unit: 0.24, trigger: 0)
                }
                .frame(height: 74)
                card(words.2)
            }
            .clipShape(RoundedRectangle(cornerRadius: edited ? 34 : 0))
            .scaleEffect(edited ? 0.72 : 1, anchor: UnitPoint(x: 0.5, y: 0.2))
            if lesson == 2, stage == 1, !telling { menu.transition(.opacity) }
            if lesson == 2, done { smallSheet(w).transition(.move(edge: .bottom)) }
            if done {
                Text(Self.ends[lesson]).type(15, .bold, em: -0.03).multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 14).background { Glass(shape: RoundedRectangle(cornerRadius: 22)) }
                    .padding(.horizontal, 18).padding(.top, lesson == 0 ? w * 1.18 : 26)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
    }

    private func round(_ icon: String) -> some View { Ic(icon, 16).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.22), in: Circle()) }

    private func card(_ lyric: String) -> some View {
        let flipped = lesson == 1 && stage > 1
        return HStack(spacing: 10) {
            Ic(flipped ? "queue_music" : "lyrics", 16)
            Text(flipped ? "Up next: \(Self.songs[1 - song].0)" : lyric).type(14, .semibold, em: -0.03).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(height: 48).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
        .overlay { if lesson == 1, stage == 1, !telling { Pointer(kind: .up) } }
        .padding(.horizontal, 18)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 10).onEnded { _ in if lesson == 1, stage == 1 { passed() } })
        .accessibilityElement(children: .combine).accessibilityIdentifier("tutorial-card")
        .accessibilityAction { if lesson == 1, stage == 1 { passed() } }
    }

    private var menu: some View {
        VStack(alignment: .trailing, spacing: 12) {
            Spacer()
            ForEach([("Lyrics", "lyrics"), ("Queue", "queue_music"), ("Shuffle", "shuffle"), ("Repeat", "repeat")], id: \.0) { name, icon in line(name, icon) }
            Button { passed() } label: { line("Other menu", "more_horiz") }.overlay(alignment: .trailing) { Pointer(kind: .tap).frame(width: 36) }.accessibilityIdentifier("tutorial-other")
            Spacer().frame(height: 330)
        }
        .padding(.trailing, 22).frame(maxWidth: .infinity, alignment: .trailing).background(.black.opacity(0.72))
    }

    private func line(_ name: String, _ icon: String) -> some View {
        HStack(spacing: 12) { Text(name).type(13, .semibold, em: -0.03); round(icon) }.foregroundStyle(.white)
    }

    private func smallSheet(_ w: CGFloat) -> some View {
        VStack(spacing: 7) {
            Capsule().fill(.white.opacity(0.9)).frame(width: 80, height: 4).padding(.vertical, 12)
            HStack(spacing: 8) { ForEach(["radio", "playlist_add"], id: \.self) { block($0, 70) } }
            ForEach(["cast", "sleep_timer", "speed", "equalizer", "edit"], id: \.self) { block($0, 42) }
        }
        .padding(.horizontal, 14).frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.menu, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
        .padding(.top, w * 0.62)
        .offset(y: sheet)
        .gesture(DragGesture().onChanged { sheet = max($0.translation.height, 0) }.onEnded { value in withAnimation(Motion.spring(0.9, 220)) { sheet = value.translation.height > 60 ? screen.size.height : 0 } })
        .accessibilityHidden(true)
    }

    private func block(_ icon: String, _ height: CGFloat) -> some View {
        HStack(spacing: 10) { Ic(icon, 15); Capsule().fill(.white.opacity(0.24)).frame(width: 84, height: 7); Spacer(minLength: 0) }
            .padding(.horizontal, 12).frame(height: height).background(Theme.menuCard, in: RoundedRectangle(cornerRadius: 13))
    }
}

/// A light spot that shows the move again and again.
private struct Pointer: View {
    enum Kind { case hold, sideways, up, tap, none }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var moved = false

    var body: some View {
        if kind != .none {
            Circle().fill(.white.opacity(0.85)).frame(width: 24, height: 24)
                .overlay { Circle().stroke(.white.opacity(moved && kind != .sideways && kind != .up ? 0 : 0.8), lineWidth: 1.6).frame(width: 34, height: 34).scaleEffect(moved && (kind == .hold || kind == .tap) ? 1.7 : 1) }
                .offset(x: kind == .sideways ? (moved ? -70 : 70) : 0, y: kind == .up ? (moved ? -34 : 10) : 0)
                .onAppear { if !still { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: kind == .sideways || kind == .up)) { moved = true } } }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
