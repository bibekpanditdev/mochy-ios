import SwiftUI
import UIKit

/// Mochy's own full-screen Lock Screen player mode (Flagship & Turntable styles with big clock, live lyrics,
/// Always-On display option, and swipe-up unlock). Ported from `LockScreenActivity.kt` in `realidkroo/Mochy-Music`.
/// Note: iOS does not let apps replace SpringBoard's system keyguard; this pairs with the styled Lock Screen Live Activity.
struct LockScreenPlayer: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @State private var colors = CoverColors.fallback
    @State private var dragY: CGFloat = 0
    private let prefs = Prefs.shared

    private var turntable: Bool { prefs.text(.lockScreenStyle) == "Turntable" }

    var body: some View {
        ZStack {
            AmbientBackground(colors: colors, running: player.active)
                .ignoresSafeArea()
            Color.black.opacity(0.35).ignoresSafeArea()

            if let track = player.current {
                VStack(spacing: 0) {
                    clockHeader
                        .padding(.top, screen.top + 18)

                    Spacer(minLength: 14)

                    if turntable {
                        turntableArt(track)
                    } else {
                        flagshipArt(track)
                    }

                    Spacer(minLength: 14)

                    lyricStrip(track)
                        .padding(.horizontal, 26)

                    trackInfo(track)
                        .padding(.top, 16)
                        .padding(.horizontal, 28)

                    progressBar
                        .padding(.top, 14)
                        .padding(.horizontal, 28)

                    controls
                        .padding(.top, 18)

                    unlockFooter
                        .padding(.top, 20)
                        .padding(.bottom, max(screen.bottom, 20))
                }
            } else {
                VStack(spacing: 16) {
                    clockHeader
                    Text("Nothing playing").type(16, .medium).foregroundStyle(.white.opacity(0.6))
                    WideButton(title: "Close lock screen", dark: true) { router.lockScreen = false }
                        .padding(.horizontal, 40)
                }
            }
        }
        .offset(y: min(dragY, 0))
        .opacity(Double(max(1 + dragY / 500, 0.4)))
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    if value.translation.height < 0 { dragY = value.translation.height }
                }
                .onEnded { value in
                    if value.translation.height < -110 || value.velocity.height < -600 {
                        Haptic.tap()
                        withAnimation(Motion.player) { router.lockScreen = false }
                    } else {
                        withAnimation(Motion.spring(0.85, 360)) { dragY = 0 }
                    }
                }
        )
        .task(id: player.current?.cover) {
            guard let cover = player.current?.cover else { return }
            let new = await Artwork.colors(cover)
            withAnimation(.easeInOut(duration: 0.5)) { colors = new }
        }
        .onAppear {
            if prefs.on(.lockScreenAlwaysOn) { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .onDisappear {
            if !prefs.on(.keepAwake) { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityIdentifier("mochy-lockscreen")
    }

    private var clockHeader: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 4) {
                Text(ctx.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .type(15, .semibold, em: -0.02)
                    .foregroundStyle(.white.opacity(0.75))
                Text(ctx.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 76, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            }
        }
    }

    private func flagshipArt(_ track: Track) -> some View {
        let side = min(screen.size.width - 84, 276)
        return MovingCoverView(track: track, playing: player.isPlaying, active: player.active)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .scaleEffect(player.isPlaying ? 1.0 : 0.92)
            .shadow(color: .black.opacity(0.42), radius: 24, y: 12)
            .animation(Motion.spring(0.8, 260), value: player.isPlaying)
    }

    private func turntableArt(_ track: Track) -> some View {
        let disc = min(screen.size.width - 84, 268)
        return TimelineView(.animation(paused: !player.isPlaying || !player.active)) { _ in
            let deg = (player.now * 32).truncatingRemainder(dividingBy: 360)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0x262629), Color(hex: 0x101012), Color(hex: 0x1D1D20)], center: .center, startRadius: disc * 0.14, endRadius: disc * 0.5))
                    .frame(width: disc, height: disc)
                    .overlay {
                        ForEach([0.28, 0.35, 0.42, 0.47], id: \.self) { ring in
                            Circle().stroke(.white.opacity(0.06), lineWidth: 1).frame(width: disc * ring * 2, height: disc * ring * 2)
                        }
                    }
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                CoverImage(track.cover, large: true)
                    .frame(width: disc * 0.48, height: disc * 0.48)
                    .clipShape(Circle())
                    .overlay { Circle().stroke(.black.opacity(0.5), lineWidth: 3) }
                Circle().fill(.black).frame(width: 14, height: 14)
                    .overlay { Circle().stroke(.white.opacity(0.35), lineWidth: 1.5) }
            }
            .rotationEffect(.degrees(deg))
        }
    }

    @ViewBuilder private func lyricStrip(_ track: Track) -> some View {
        if case .synced(let lines) = player.lyrics.state {
            let idx = LRC.index(at: player.now, in: lines)
            let line = idx.map { lines[$0].text }.flatMap { $0.isEmpty ? nil : $0 }
            let next = idx.flatMap { i in lines.dropFirst(i + 1).first { !$0.text.isEmpty }?.text }
            VStack(spacing: 4) {
                Text(line ?? "···")
                    .type(19, .bold, em: -0.03)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let next {
                    Text(next)
                        .type(13.5, .medium, em: -0.02)
                        .foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
            }
            .frame(minHeight: 54)
            .animation(Motion.fade, value: line)
        }
    }

    private func trackInfo(_ track: Track) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).type(20, .bold, em: -0.03).foregroundStyle(.white).lineLimit(1)
                Text(track.artist).type(14.5, .medium, em: -0.02).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
            }
            Spacer(minLength: 10)
            Button {
                Haptic.tick()
                prefs.set(.lockScreenStyle, turntable ? "Flagship" : "Turntable")
            } label: {
                Text(turntable ? "Turntable" : "Flagship")
                    .type(11.5, .semibold).foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(PressBounce())
        }
    }

    private var progressBar: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: geo.size.width * player.played)
                    }
            }
            .frame(height: 4)
            HStack {
                Text(player.time.clock)
                Spacer()
                Text(player.duration.clock)
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    private var controls: some View {
        HStack(spacing: 38) {
            Button { Haptic.tap(); player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 28)).foregroundStyle(.white).frame(width: 52, height: 52)
            }
            Button { Haptic.tap(); player.toggle() } label: {
                PlayPauseGlyph(playing: player.isPlaying, height: 28)
                    .foregroundStyle(.black)
                    .frame(width: 68, height: 68)
                    .background(.white, in: Circle())
            }
            Button { Haptic.tap(); player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 28)).foregroundStyle(.white).frame(width: 52, height: 52)
            }
        }
        .buttonStyle(PressBounce(scale: 0.9))
    }

    private var unlockFooter: some View {
        Button {
            Haptic.tap()
            withAnimation(Motion.player) { router.lockScreen = false }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "chevron.compact.up").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                Text("Swipe up or tap to unlock").type(12, .medium).foregroundStyle(.white.opacity(0.55))
            }
        }
        .buttonStyle(.plain)
    }
}
