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
            // iOS's own music display stands beside this one and says the line, so the song is enough here.
            Whole(state: context.state, still: true)
                .padding(16)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { Whole(state: context.state, still: context.isStale).padding(.horizontal, 6).padding(.bottom, 4) }
            } compactLeading: {
                SmallCover(data: context.state.cover, side: 24)
            } compactTrailing: {
                Small(state: context.state, still: context.isStale)
            } minimal: {
                SmallCover(data: context.state.cover, side: 24)
            }
        }
    }
}

/// Keeps a line hidden until its moment, then covers everything below it.
///
/// iOS takes no updates from an app that only plays music behind others, but it keeps its own timers going. This one turns from 0:00 to 0:01 at that moment.
/// In the font reveal.ttf a 1 is a solid block and everything else is empty, each 5 em wide, so the last character opens and closes the view.
private struct Reveal: ViewModifier {
    let moment: Date
    let height: CGFloat
    let alignment: Alignment

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: alignment)
            .background(.black)
            .mask(alignment: .topLeading) {
                Text(timerInterval: moment.addingTimeInterval(-1)...moment, countsDown: false)
                    .font(.custom("MochyReveal", fixedSize: height)).lineLimit(1)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .frame(width: height * 20 + 8, height: height, alignment: .leading)
                    .offset(x: -height * 15)
            }
    }
}

/// The part of the line being sung, beside the camera.
private struct Small: View {
    let state: SungLine.ContentState
    let still: Bool
    /// The dimmed screen hides the seconds of a timer, so no line could show there. Leaving them out halves what iOS has to keep.
    @Environment(\.isLuminanceReduced) private var dim

    var body: some View {
        let parts = still || dim ? [] : SungLine.unpack(state.words)
        ZStack(alignment: .trailing) {
            Text(state.title)
            ForEach(parts.indices, id: \.self) { i in
                let text = parts[i].text.trimmingCharacters(in: .whitespaces)
                Text(text.isEmpty ? state.title : text)
                    .modifier(Reveal(moment: state.start.addingTimeInterval(parts[i].at), height: 27, alignment: .trailing))
            }
        }
        .font(.custom("Inter24pt-SemiBold", size: 13)).tracking(-0.4).foregroundStyle(.white).multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.7)
        .frame(width: 92, height: 27, alignment: .trailing)
        .accessibilityElement(children: .ignore).accessibilityLabel(state.title)
    }
}

private struct Whole: View {
    let state: SungLine.ContentState
    /// Only the song. Once it is over, or the app was closed, no line fits any more.
    let still: Bool
    @Environment(\.isLuminanceReduced) private var dim

    var body: some View {
        let lines = still || dim ? [] : SungLine.lines(SungLine.unpack(state.words))
        let song = state.artist.isEmpty ? state.title : "\(state.title) · \(state.artist)"
        HStack(spacing: 14) {
            if state.style == "Turntable" {
                ZStack {
                    Circle().fill(Color(white: 0.14)).frame(width: 52, height: 52)
                        .overlay { Circle().stroke(.white.opacity(0.16), lineWidth: 1.5) }
                    SmallCover(data: state.cover, side: 32, round: true)
                    Circle().fill(.black).frame(width: 7, height: 7)
                }
            } else {
                SmallCover(data: state.cover, side: 50)
            }
            ZStack(alignment: .leading) {
                Words(top: state.title, bottom: state.artist)
                ForEach(lines.indices, id: \.self) { i in
                    let line = lines[i], rests = line.text.isEmpty
                    Words(top: rests ? state.title : line.text, bottom: rests ? state.artist : song)
                        .modifier(Reveal(moment: state.start.addingTimeInterval(line.at), height: 66, alignment: .leading))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .leading)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(song)
    }
}

private struct Words: View {
    let top: String
    let bottom: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(top).font(.custom("Inter24pt-SemiBold", size: 17)).tracking(-0.5).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
            Text(bottom).font(.custom("Inter24pt-Medium", size: 13)).tracking(-0.3).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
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
