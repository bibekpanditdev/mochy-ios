import ActivityKit
import SwiftUI
import WidgetKit

@main
struct IslandBundle: WidgetBundle {
    var body: some Widget { SungLineWidget() }
}

/// The song's cover next to the line being sung, over the song and its artist. Source: playback/IslandLyrics.kt.
struct SungLineWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SungLine.self) { context in
            Whole(state: context.state, stale: context.isStale)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { Whole(state: context.state, stale: context.isStale).padding(.horizontal, 6).padding(.bottom, 4) }
            } compactLeading: {
                SmallCover(data: context.state.cover, side: 24)
            } compactTrailing: {
                Text(context.isStale || context.state.piece.isEmpty ? context.state.title : context.state.piece)
                    .font(.custom("Inter24pt-SemiBold", size: 13)).tracking(-0.4).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            } minimal: {
                SmallCover(data: context.state.cover, side: 24)
            }
        }
    }
}

private struct Whole: View {
    let state: SungLine.ContentState
    /// The app was closed, so nobody changes the line any more.
    let stale: Bool

    var body: some View {
        let sings = !stale && !state.line.isEmpty
        let turntable = state.style == "Turntable"
        HStack(spacing: 14) {
            if turntable {
                ZStack {
                    Circle().fill(Color(white: 0.14)).frame(width: 52, height: 52)
                        .overlay { Circle().stroke(.white.opacity(0.16), lineWidth: 1.5) }
                    SmallCover(data: state.cover, side: 32, round: true)
                    Circle().fill(.black).frame(width: 7, height: 7)
                }
            } else {
                SmallCover(data: state.cover, side: 50)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(sings ? state.line : state.title).font(.custom("Inter24pt-SemiBold", size: 17)).tracking(-0.5).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
                Text(!sings ? state.artist : state.artist.isEmpty ? state.title : "\(state.title) · \(state.artist)")
                    .font(.custom("Inter24pt-Medium", size: 13)).tracking(-0.3).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SmallCover: View {
    let data: Data?
    let side: CGFloat
    var round = false

    var body: some View {
        Group {
            if let image = data.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.system(size: side * 0.5, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.16)) }
        }
        .frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: round ? side / 2 : side * 0.24))
        .accessibilityHidden(true)
    }
}
