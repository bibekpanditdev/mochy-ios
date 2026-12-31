import SwiftUI
import UIKit

/// What swiping a song does. Source: utils/SongSwipeAction.kt.
enum SwipeAction: String, CaseIterable, Identifiable {
    case library = "Add or remove from library", queue = "Add to queue", download = "Download", next = "Play next", playlist = "Add to playlist", details = "View details"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .library: "library_add"
        case .queue: "swipe_play_last"
        case .download: "download"
        case .next: "swipe_play_next"
        case .playlist: "playlist_add"
        case .details: "info"
        }
    }
    var color: Color {
        switch self {
        case .library: Color(hex: 0x34C759)
        case .queue: Color(hex: 0xF09A4A)
        case .download: Color(hex: 0x3B8EF7)
        case .next: Color(hex: 0x6E7BFA)
        case .playlist: Color(hex: 0xFF375F)
        case .details: Color(hex: 0x5AC8FA)
        }
    }
    init(_ pref: Pref) { self = SwipeAction(rawValue: pref.text) ?? .queue }

    @MainActor func run(_ track: Track, _ library: Library, _ player: PlayerModel, _ router: Router) {
        Haptic.tap()
        switch self {
        case .library:
            let had = library.isLiked(track.id)
            library.toggleLike(track)
            router.say(had ? "Removed from liked" : "Added to liked")
        case .queue: player.enqueue(track); router.say("Added to the queue")
        case .download: startDownload([track], library, router)
        case .next: player.playNext(track); router.say("Playing next")
        case .playlist: router.menu = MenuTarget(track: track, choosingPlaylist: true)
        case .details: router.menu = MenuTarget(track: track)
        }
    }
}

/// Saves the songs that may be saved and says how it went.
@MainActor func startDownload(_ tracks: [Track], _ library: Library, _ router: Router) {
    if tracks.contains(where: { Downloads.never($0) == nil && Downloads.shared.files[$0.id] == nil }) { router.say("Downloading") }
    Task { router.say(await Downloads.shared.save(tracks, in: library)) }
}

/// Lets a song be swiped: right shows two buttons, left one, and going all the way does the first.
struct SongSwipe: ViewModifier {
    let track: Track
    @State private var x: CGFloat = 0
    @State private var start: CGFloat = 0
    @State private var full = false
    @State private var width: CGFloat = 340
    @Environment(Library.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    private static let button: CGFloat = 55
    private static let open: CGFloat = 126

    func body(content: Content) -> some View {
        content
            .offset(x: x)
            .background { if x != 0 { buttons } }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background { SidePan(began: { start = x }, moved: move, ended: end) }
            .accessibilityAction(named: SwipeAction(.swipeRight).rawValue) { run(SwipeAction(.swipeRight)) }
            .accessibilityAction(named: SwipeAction(.swipeRightFar).rawValue) { run(SwipeAction(.swipeRightFar)) }
            .accessibilityAction(named: SwipeAction(.swipeLeft).rawValue) { run(SwipeAction(.swipeLeft)) }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if x > 0 {
                capsule(SwipeAction(.swipeRight), full ? max(x - 10, Self.button) : min(Self.button, max((x - 18) / 2, 0)))
                if !full { capsule(SwipeAction(.swipeRightFar), min(Self.button, max((x - 18) / 2, 0))) }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                capsule(SwipeAction(.swipeLeft), full ? max(-x - 10, Self.button) : min(Self.button, max(-x - 10, 0)))
            }
        }
        .animation(Motion.spring(0.8, 420), value: full)
    }

    private func capsule(_ action: SwipeAction, _ width: CGFloat) -> some View {
        Button { run(action) } label: {
            Ic(action.icon, 22).foregroundStyle(.white).frame(width: width, height: 44).background(action.color, in: Capsule()).clipped()
        }
        .buttonStyle(PressBounce())
        .accessibilityLabel(action.rawValue)
        .accessibilityIdentifier("swipe-" + action.rawValue)
    }

    private func run(_ action: SwipeAction) {
        withAnimation(Motion.spring(0.86, 380)) { x = 0; full = false }
        action.run(track, library, player, router)
    }

    private func move(_ distance: CGFloat) {
        x = start + distance
        let now = abs(x) > width * 0.52
        if now != full { full = now; Haptic.tick() }
    }

    private func end(_ speed: CGFloat) {
        if full { return run(SwipeAction(x > 0 ? .swipeRight : .swipeLeft)) }
        let aim = x + speed * 0.12
        withAnimation(Motion.spring(0.82, 380)) { x = aim > 60 ? Self.open : aim < -40 ? -(Self.button + 14) : 0 }
    }
}

/// A sideways drag that leaves up and down to the scrolling page, which SwiftUI's own drag gesture doesn't inside a scroll view.
struct SidePan: UIViewRepresentable {
    var began: () -> Void = {}
    /// How far the finger has moved.
    var moved: (CGFloat) -> Void = { _ in }
    /// Where the finger is in this view.
    var at: (CGFloat) -> Void = { _ in }
    let ended: (CGFloat) -> Void

    func makeUIView(context: Context) -> PanView { PanView() }
    func updateUIView(_ view: PanView, context: Context) { view.actions = self; view.on = context.environment.isEnabled }
    static func dismantleUIView(_ view: PanView, coordinator: ()) { view.detach() }

    final class PanView: UIView, UIGestureRecognizerDelegate {
        var actions: SidePan?
        var on = true
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            return pan
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            // The row's own touches don't reach a view behind it, so the page's view listens for them.
            if window != nil { host?.addGestureRecognizer(pan) }
        }

        private var host: UIView? {
            var view = superview
            while let now = view, !(now is UIScrollView), let next = now.superview, !(next is UIWindow) { view = next }
            return view
        }

        func detach() { pan.view?.removeGestureRecognizer(pan) }

        @objc private func drag() {
            switch pan.state {
            case .began: actions?.began(); actions?.at(pan.location(in: self).x)
            case .changed: actions?.moved(pan.translation(in: self).x); actions?.at(pan.location(in: self).x)
            case .ended, .cancelled, .failed: actions?.ended(pan.state == .ended ? pan.velocity(in: self).x : 0)
            default: break
            }
        }

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            let place = gesture.location(in: self), speed = pan.velocity(in: self)
            // The left edge belongs to the swipe back.
            return on && bounds.contains(place) && convert(place, to: nil).x > 24 && abs(speed.x) > abs(speed.y) * 1.4
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

extension View {
    /// Follows a finger that slides over a bar or a chart from side to side. A swipe up or down still scrolls the page.
    func onSlide(_ at: @escaping (CGFloat) -> Void, ended: @escaping () -> Void = {}) -> some View {
        background { SidePan(at: at, ended: { _ in ended() }) }
    }
}
