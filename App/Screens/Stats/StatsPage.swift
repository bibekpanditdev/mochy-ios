import SwiftUI

private enum Ink {
    static let accent = Color(hex: 0x88FF76), second = Color(hex: 0xB8B8B8), muted = Color(hex: 0x7A7A7A), grid = Color(hex: 0x242424)
    static let genres = [Color(hex: 0x3987E5), Color(hex: 0xD95926), Color(hex: 0x199E70), Color(hex: 0xC98500), Color(hex: 0xD55181)]
    static let other = Color(hex: 0x5A5A5A)
}

/// What was heard in a month or a year. Source: ui/screens/recap/StatsScreen.kt.
struct StatsPage: View {
    @Environment(Library.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.screen) private var screen
    @State private var range = StatsRange.now()
    @State private var open: Set<String> = []
    @State private var picking = false
    private static let cards = ["total", "genre", "artist", "song", "new", "weekday", "hour"]

    var body: some View {
        let stats = ListeningStats(library.listens, tracks: library.tracks, range: range)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Stats").type(44, .bold, em: -0.045).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { Haptic.tap(); picking = true } label: {
                        HStack(spacing: 3) { Text(String(range.year)); Ic("navigate_next", 16) }.type(15, .bold, em: -0.03).foregroundStyle(Ink.second).padding(.vertical, 8)
                    }
                    .accessibilityLabel("Choose a month or year").accessibilityIdentifier("stats-range")
                }
                .padding(.horizontal, 24)
                StatsRuler(range: $range, first: library.listens.first?.date ?? Date())
                if stats.plays == 0 { empty } else { cards(stats) }
                Text("Everything here is collected by your usage on this app and WILL NEVER BE SENT to some random server!")
                    .type(12, .medium, em: -0.01).foregroundStyle(Ink.muted).padding(.horizontal, 28).padding(.top, 8)
            }
            .padding(.top, screen.top + 58)
            .animation(Motion.fade, value: open)
        }
        .clearsBars()
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { TopFade() }
        .overlay(alignment: .topLeading) { BackButton().padding(.leading, 17).padding(.top, 6) }
        .background(.black)
        .sheet(isPresented: $picking) { StatsPicker(range: $range, first: library.listens.first?.date ?? Date()) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Nothing played in \(range.name) yet.").type(20, .bold).foregroundStyle(.white)
            Text("Play a few songs and this fills itself in.").type(14, .medium, em: -0.02).foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, 28).padding(.vertical, 30)
    }

    @ViewBuilder private func cards(_ s: ListeningStats) -> some View {
        let all = open.count >= Self.cards.count
        Button { Haptic.tap(); open = all ? [] : Set(Self.cards) } label: {
            Text(all ? "Collapse all" : "Expand all").type(13, .semibold, em: -0.02).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 32).background(Color(hex: 0x2A2A2A), in: Capsule())
        }
        .buttonStyle(PressBounce()).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20)
        .accessibilityIdentifier("stats-expand")

        total(s)
        if !s.genres.isEmpty { genres(s) }
        if let top = s.artists.first { artist(s, top) }
        if let top = s.songs.first { song(s, top) }
        if let again = s.onRepeat {
            card(nil) {
                Text("You couldn't stop playing this one").type(15, .bold, em: -0.02)
                pictured(again.song.cover, 64, 10) {
                    Text(again.song.title).type(18, .bold, em: -0.028)
                    Text(again.song.artist).type(12, .semibold, em: 0).foregroundStyle(Ink.muted)
                    Text("\(again.plays) times on \(Self.day(again.day))").type(13, .semibold, em: 0).foregroundStyle(Ink.accent).padding(.top, 4)
                }
            } more: { EmptyView() }
        }
        if let best = s.fresh.first {
            card("new") {
                Text("You found new music along the way").type(15, .bold, em: -0.02)
                Text(s.fresh.count == 1 ? "1 new song" : "\(s.fresh.count) new songs").type(32, .bold, em: -0.037).padding(.vertical, 2)
                Text("\(Int(s.fresh.reduce(0) { $0 + $1.seconds } * 100 / max(s.total, 1)))% of your listening was music you'd never played before").type(12, .semibold, em: 0).foregroundStyle(Ink.second)
                pictured(best.track.cover, 44, 8) {
                    Text("Best new find").type(11, .semibold, em: 0).foregroundStyle(Ink.muted)
                    Text("\(best.track.title) from \(best.track.artist)").type(14, .bold, em: -0.015)
                }
            } more: { ranked(s.fresh.prefix(10).map { songLine($0) }) }
        }
        Text("Let's see how often you like to listen to music").type(20, .bold, em: -0.03).foregroundStyle(.white).padding(.horizontal, 26).padding(.top, 12)
        weekday(s)
        hour(s)
        habits(s)
    }

    // MARK: Cards

    private func total(_ s: ListeningStats) -> some View {
        card("total") {
            Text(s.range.month == nil ? "This year, you've been listening for" : "This month, you've been listening for").type(15, .bold, em: -0.02)
            Text(String(format: "%d:%02d", Int(s.total) / 3600, Int(s.total) / 60 % 60)).type(52, .bold, em: -0.046)
                .accessibilityLabel(ListeningStats.short(s.total))
            if let line = s.comparison { Text(line.text).type(13, .semibold, em: 0).foregroundStyle(line.up ? Ink.accent : Ink.second).padding(.top, 2) }
            let facts = [("Songs", s.songs.count), ("Artists", s.artists.count), ("Albums", s.albums), ("plays", s.plays)]
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(Array(facts.enumerated()), id: \.offset) { i, fact in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(Ink.genres[i]).frame(width: 11, height: 11)
                        Text("\(fact.1) \(fact.1 == 1 ? String(fact.0.dropLast()) : fact.0)").type(13, .semibold, em: -0.01).foregroundStyle(Ink.second)
                    }
                }
            }
            .padding(.top, 12)
        } more: {
            Text(s.range.month == nil ? "Every month of \(String(s.range.year))" : "Every day of \(s.range.name)").type(12, .semibold, em: 0).foregroundStyle(Ink.muted).padding(.bottom, 6)
            LineChart(values: s.timeline) { i in
                s.range.month == nil ? Calendar.current.shortMonthSymbols[i] : String(i + 1)
            } shows: { i in s.range.month == nil ? i.isMultiple(of: 2) : i % 7 == 0 }
        }
    }

    private func genres(_ s: ListeningStats) -> some View {
        let top = Array(s.genres.prefix(5)), rest = s.genres.dropFirst(5).reduce(0) { $0 + $1.part }
        let slices = top.enumerated().map { ($1.part, Ink.genres[$0]) } + (rest > 0.001 ? [(rest, Ink.other)] : [])
        return card("genre") {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dominant Genre").type(15, .bold, em: -0.02)
                    Text(s.genres[0].name).type(28, .bold, em: -0.035).minimumScaleFactor(0.7).lineLimit(2)
                    ForEach(Array(top.dropFirst().prefix(3).enumerated()), id: \.offset) { i, share in
                        HStack(spacing: 7) {
                            Circle().fill(Ink.genres[i + 1]).frame(width: 8, height: 8)
                            Text(share.name).type(11, .medium, em: 0).foregroundStyle(Ink.muted).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                Donut(slices: slices).frame(width: 92, height: 92)
            }
        } more: {
            ranked(s.genres.prefix(10).map { Ranked(title: $0.name, detail: "\(Int(($0.part * 100).rounded()))% · \(ListeningStats.short($0.seconds))", value: $0.seconds) })
        }
    }

    private func artist(_ s: ListeningStats, _ top: ListeningStats.Artist) -> some View {
        card("artist") {
            Text("You really love listening to this artist").type(15, .bold, em: -0.02)
            pictured(top.cover, 80, 40) {
                Text(top.name).type(24, .bold, em: -0.033)
                Text("\(ListeningStats.short(top.seconds)) playtime and \(count(top.plays)) from \(top.name)").type(12, .semibold, em: 0).foregroundStyle(Ink.muted)
            }
        } more: {
            ranked(s.artists.prefix(10).map { Ranked(title: $0.name, detail: "\(ListeningStats.short($0.seconds)) · \(count($0.plays))", value: $0.seconds, cover: $0.cover, round: true) })
        }
    }

    private func song(_ s: ListeningStats, _ top: ListeningStats.Song) -> some View {
        card("song") {
            Text("And without noticing, this song is your #1").type(15, .bold, em: -0.02)
            pictured(top.track.cover, 78, 12) {
                Text("\(top.track.title) from \(top.track.artist)").type(20, .bold, em: -0.03)
                Text("\(ListeningStats.short(top.seconds)) playtime and \(count(top.plays))").type(12, .semibold, em: 0).foregroundStyle(Ink.muted)
            }
        } more: { ranked(s.songs.prefix(10).map { songLine($0) }) }
    }

    private func weekday(_ s: ListeningStats) -> some View {
        let best = s.weekdays.indices.max { s.weekdays[$0] < s.weekdays[$1] } ?? 0
        let names = Calendar.current.weekdaySymbols
        return card("weekday") {
            Text(s.range.month == nil ? "This year, you like to listen to music every" : "This month, you like to listen to music every").type(13, .semibold, em: -0.01)
            Text(names[(best + 1) % 7]).type(32, .bold, em: -0.037).padding(.vertical, 2)
            Text("totaling \(Self.hours(s.weekdays[best])) hours").type(12, .semibold, em: 0).foregroundStyle(Ink.second)
        } more: {
            BarChart(values: s.weekdays, labels: (0..<7).map { Calendar.current.veryShortWeekdaySymbols[($0 + 1) % 7] })
        }
    }

    private func hour(_ s: ListeningStats) -> some View {
        let best = s.hours.indices.max { s.hours[$0] < s.hours[$1] } ?? 0
        let part = switch best { case 5...11: "mornings"; case 12...16: "afternoons"; case 17...21: "evenings"; default: "nights" }
        return card("hour") {
            Text("And you love to listen in the \(part) exactly around").type(13, .semibold, em: -0.01)
            Text(Self.clock(best)).type(32, .bold, em: -0.037).padding(.vertical, 2)
            Text("totaling \(Self.hours(s.hours[best])) hours at this time!").type(12, .semibold, em: 0).foregroundStyle(Ink.second)
        } more: { LineChart(values: s.hours, name: Self.clock) { $0 % 6 == 0 } }
    }

    private func habits(_ s: ListeningStats) -> some View {
        card(nil) {
            Text("Your listening habits").type(15, .bold, em: -0.02).padding(.bottom, 12)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    habit("Days you listened", "\(s.activeDays) of \(s.elapsedDays)", "About \(ListeningStats.short(s.total / Double(max(s.activeDays, 1)))) a day")
                    habit("Longest streak", s.streak == 1 ? "1 day" : "\(s.streak) days", "Days in a row with music")
                }
                GridRow {
                    habit("Longest sitting", ListeningStats.short(s.longestSitting?.seconds ?? 0), s.longestSitting.map { "\(Self.day($0.start)) at \($0.start.formatted(date: .omitted, time: .shortened))" } ?? "")
                    habit("Biggest day", ListeningStats.short(s.biggestDay?.seconds ?? 0), s.biggestDay.map { Self.day($0.day) } ?? "")
                }
            }
        } more: { EmptyView() }
    }

    private func habit(_ label: String, _ value: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).type(12, .semibold, em: 0).foregroundStyle(Ink.muted)
            Text(value).type(22, .bold, em: -0.036)
            Text(hint).type(11, .medium, em: 0).foregroundStyle(Ink.second)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x1A1A1A), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Parts

    private func card<Content: View, More: View>(_ id: String?, @ViewBuilder _ content: () -> Content, @ViewBuilder more: () -> More) -> some View {
        let isOpen = id.map(open.contains) ?? false
        return VStack(alignment: .leading, spacing: 0) {
            content()
            if isOpen { VStack(alignment: .leading, spacing: 0) { more() }.padding(.top, 18).transition(.opacity) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 20).padding(.trailing, 18).padding(.top, 16).padding(.bottom, 14)
        .background(Color(hex: 0x0F0F0F), in: RoundedRectangle(cornerRadius: 22))
        .overlay(alignment: .topTrailing) {
            if let id {
                Button { Haptic.tap(); if isOpen { open.remove(id) } else { open.insert(id) } } label: {
                    Ic("expand_more", 16).foregroundStyle(Ink.second).rotationEffect(.degrees(isOpen ? 180 : 0))
                        .frame(width: 26, height: 26).background(Color(hex: 0x2A2A2A), in: Circle()).padding(12).contentShape(Rectangle())
                }
                .accessibilityLabel(isOpen ? "Collapse" : "Expand").accessibilityIdentifier("stats-" + id)
            }
        }
        .padding(.horizontal, 20)
    }

    private func pictured<Words: View>(_ cover: Cover, _ size: CGFloat, _ corner: CGFloat, @ViewBuilder _ words: () -> Words) -> some View {
        HStack(spacing: size > 50 ? 16 : 12) {
            CoverImage(cover).frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: corner))
            VStack(alignment: .leading, spacing: 2) { words() }.lineLimit(3)
        }
        .padding(.top, 12)
    }

    private struct Ranked { let title: String; let detail: String; let value: Double; var cover: Cover?; var round = false }

    private func songLine(_ song: ListeningStats.Song) -> Ranked {
        Ranked(title: song.track.title, detail: "\(song.track.artist) · \(count(song.plays)) · \(ListeningStats.short(song.seconds))", value: Double(song.plays), cover: song.track.cover)
    }

    private func ranked(_ rows: [Ranked]) -> some View {
        let best = max(rows.map(\.value).max() ?? 1, 1)
        return VStack(spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 0) {
                    Text(String(format: "%02d", i + 1)).font(.system(size: 13, design: .monospaced)).foregroundStyle(Ink.muted).frame(width: 28, alignment: .leading)
                    if let cover = row.cover {
                        CoverImage(cover).frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: row.round ? 20 : 8)).padding(.trailing, 12)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.title).type(15, .bold, em: -0.01).lineLimit(2)
                        Text(row.detail).type(12, .medium, em: 0).foregroundStyle(Ink.muted).lineLimit(2)
                        GeometryReader { geo in
                            Capsule().fill(Ink.grid).overlay(alignment: .leading) {
                                Capsule().fill(i == 0 ? Ink.accent : Ink.second.opacity(0.55)).frame(width: geo.size.width * max(CGFloat(row.value / best), 0.02))
                            }
                        }
                        .frame(height: 3).padding(.top, 5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func count(_ plays: Int) -> String { plays == 1 ? "1 play" : "\(plays) plays" }
    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    private static func hours(_ seconds: Double) -> String { (seconds / 3600).formatted(.number.precision(.fractionLength(0...1))) }
    private static func clock(_ hour: Int) -> String {
        Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 2, hour: hour))!.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: Charts. Source: StatsCharts.kt

private struct Donut: View {
    let slices: [(Double, Color)]
    @State private var grown = 0.0
    var body: some View {
        ZStack {
            ForEach(Array(slices.enumerated()), id: \.offset) { i, slice in
                let start = slices[..<i].reduce(0) { $0 + $1.0 }
                Circle().inset(by: 6.5).trim(from: start * grown + 0.004, to: max(start * grown + 0.004, (start + slice.0) * grown - 0.004))
                    .stroke(slice.1, lineWidth: 13).rotationEffect(.degrees(-90))
            }
        }
        .onAppear { withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.9)) { grown = 1 } }
        .accessibilityHidden(true)
    }
}

/// The value under the finger, or the highest one.
private struct Tip: View {
    let text: String
    let at: CGPoint
    let width: CGFloat
    @State private var size = CGSize.zero
    var body: some View {
        Text(text).type(12, .semibold, em: 0).foregroundStyle(.white).fixedSize().padding(.horizontal, 8).padding(.vertical, 4).background(Color(hex: 0x2C2C2C), in: Capsule())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .offset(x: min(max(at.x - size.width / 2, 0), max(width - size.width, 0)), y: max(at.y - size.height - 8, 0))
    }
}

private struct LineChart: View {
    let values: [Double]
    let name: (Int) -> String
    let shows: (Int) -> Bool
    @State private var touched: Int?
    @State private var grown: CGFloat = 0

    init(values: [Double], name: @escaping (Int) -> String, shows: @escaping (Int) -> Bool) { self.values = values; self.name = name; self.shows = shows }

    var body: some View {
        GeometryReader { geo in
            let top: CGFloat = 22, bottom = geo.size.height - 18, most = max(values.max() ?? 0, 60)
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))
            let points = values.enumerated().map { CGPoint(x: CGFloat($0) * step, y: bottom - CGFloat($1 / most) * (bottom - top)) }
            let line = Path { path in
                for (i, point) in points.enumerated() {
                    if i == 0 { path.move(to: point); continue }
                    let middle = (points[i - 1].x + point.x) / 2
                    path.addCurve(to: point, control1: CGPoint(x: middle, y: points[i - 1].y), control2: CGPoint(x: middle, y: point.y))
                }
            }
            let shown = touched ?? values.indices.max { values[$0] < values[$1] } ?? 0
            ZStack(alignment: .topLeading) {
                Path { $0.move(to: CGPoint(x: 0, y: bottom)); $0.addLine(to: CGPoint(x: geo.size.width, y: bottom)) }.stroke(Ink.grid, lineWidth: 1)
                Path { $0.move(to: CGPoint(x: 0, y: (top + bottom) / 2)); $0.addLine(to: CGPoint(x: geo.size.width, y: (top + bottom) / 2)) }.stroke(Ink.grid, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ZStack {
                    Path { path in path.addPath(line); path.addLine(to: CGPoint(x: geo.size.width, y: bottom)); path.addLine(to: CGPoint(x: 0, y: bottom)); path.closeSubpath() }
                        .fill(LinearGradient(colors: [Ink.accent.opacity(0.22), Ink.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                    line.stroke(Ink.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                .mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * grown + 1) }
                ForEach(values.indices.filter(shows), id: \.self) { i in
                    Text(name(i)).type(11, .regular, em: 0).foregroundStyle(Ink.muted).fixedSize()
                        .position(x: min(max(CGFloat(i) * step, 14), geo.size.width - 14), y: bottom + 11)
                }
                if points.indices.contains(shown), grown == 1 {
                    if touched != nil { Path { $0.move(to: CGPoint(x: points[shown].x, y: top)); $0.addLine(to: CGPoint(x: points[shown].x, y: bottom)) }.stroke(Ink.muted, lineWidth: 1) }
                    Circle().fill(Ink.accent).frame(width: 8, height: 8).padding(2).background(Color(hex: 0x0F0F0F), in: Circle()).position(points[shown])
                    Tip(text: "\(name(shown)) · \(ListeningStats.short(values[shown]))", at: points[shown], width: geo.size.width)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { touched = min(max(Int(($0.location.x / step).rounded()), 0), values.count - 1) }.onEnded { _ in touched = nil })
        }
        .frame(height: 150)
        .onAppear { withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.9)) { grown = 1 } }
        .accessibilityElement()
        .accessibilityLabel("Chart. Most: \(name(values.indices.max { values[$0] < values[$1] } ?? 0)), \(ListeningStats.short(values.max() ?? 0))")
    }
}

private struct BarChart: View {
    let values: [Double]
    let labels: [String]
    @State private var touched: Int?
    @State private var grown: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let top: CGFloat = 24, bottom = geo.size.height - 18, most = max(values.max() ?? 0, 60), slot = geo.size.width / CGFloat(values.count)
            let peak = values.indices.max { values[$0] < values[$1] } ?? 0, shown = touched ?? peak
            ZStack(alignment: .topLeading) {
                Path { $0.move(to: CGPoint(x: 0, y: bottom)); $0.addLine(to: CGPoint(x: geo.size.width, y: bottom)) }.stroke(Ink.grid, lineWidth: 1)
                ForEach(values.indices, id: \.self) { i in
                    let height = CGFloat(values[i] / most) * (bottom - top) * grown, width = min(slot * 0.46, 22)
                    UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(i == peak ? Ink.accent : Color(hex: 0x3A3A3A)).frame(width: width, height: height)
                        .position(x: slot * (CGFloat(i) + 0.5), y: bottom - height / 2)
                    Text(labels[i]).type(11, .regular, em: 0).foregroundStyle(Ink.muted).position(x: slot * (CGFloat(i) + 0.5), y: bottom + 11)
                }
                if grown == 1 { Tip(text: ListeningStats.short(values[shown]), at: CGPoint(x: slot * (CGFloat(shown) + 0.5), y: bottom - CGFloat(values[shown] / most) * (bottom - top)), width: geo.size.width) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { touched = min(max(Int($0.location.x / slot), 0), values.count - 1) }.onEnded { _ in touched = nil })
        }
        .frame(height: 150)
        .onAppear { withAnimation(.timingCurve(0.2, 0, 0, 1, duration: 0.9)) { grown = 1 } }
        .accessibilityElement()
        .accessibilityLabel("Chart. Most: \(ListeningStats.short(values.max() ?? 0))")
    }
}

// MARK: Choosing the time

/// Months or years on a ruler with a line for every day. Source: StatsRuler.kt.
private struct StatsRuler: View {
    @Binding var range: StatsRange
    let first: Date
    @State private var place: CGFloat?
    @State private var start: CGFloat = 0
    private static let width: CGFloat = 160, rest: CGFloat = 68

    private var items: [StatsRange] {
        if range.month != nil { return (1...12).map { StatsRange(year: range.year, month: $0) } }
        let years = Calendar.current.component(.year, from: first), now = Calendar.current.component(.year, from: Date())
        return (min(years, now) - 2...now + 1).map { StatsRange(year: $0) }
    }
    private func available(_ item: StatsRange) -> Bool { item.dates().start <= Date() && item.dates().end > first }

    var body: some View {
        let items = items, at = place ?? CGFloat(items.firstIndex(of: range) ?? 0)
        RulerDrawing(at: at, lift: place == nil ? 0 : 1, items: items, available: items.map(available))
            .frame(height: 88)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8).onChanged { drag in
                if place == nil { start = at }
                let new = min(max(start - drag.translation.width / Self.width, -0.45), CGFloat(items.count) - 0.55)
                if Int(new.rounded()) != Int((place ?? start).rounded()) { Haptic.tick() }
                withAnimation(place == nil ? Motion.fade : nil) { place = new }
            }.onEnded { drag in
                let aim = (place ?? at) - drag.velocity.width / Self.width * 0.18
                pick(items, min(max(Int(aim.rounded()), 0), items.count - 1))
            })
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in pick(items, Int((at + (tap.location.x - Self.rest) / Self.width).rounded())) })
            .accessibilityElement()
            .accessibilityLabel("Showing \(range.name)")
            .accessibilityAdjustableAction { pick(items, (items.firstIndex(of: range) ?? 0) + ($0 == .increment ? 1 : -1)) }
            .accessibilityIdentifier("stats-ruler")
    }

    private func pick(_ items: [StatsRange], _ i: Int) {
        withAnimation(Motion.spring(0.82, 260)) {
            place = nil
            if items.indices.contains(i), available(items[i]) { range = items[i] }
        }
    }

    private struct RulerDrawing: View, Animatable {
        var at: CGFloat
        var lift: CGFloat
        let items: [StatsRange]
        let available: [Bool]
        var animatableData: AnimatablePair<CGFloat, CGFloat> {
            get { .init(at, lift) }
            set { at = newValue.first; lift = newValue.second }
        }
        var body: some View {
            Canvas { c, size in
                let anchor = mix(StatsRuler.rest, size.width / 2, lift), width = StatsRuler.width
                func edge(_ x: CGFloat) -> Double { Double(smoothstep(0, 40, x) * smoothstep(0, 40, size.width - x)) }
                for (i, item) in items.enumerated() {
                    let x0 = anchor + (CGFloat(i) - at) * width
                    guard x0 < size.width + width, x0 + width > -width else { continue }
                    let ticks = item.month == nil ? 12 : Calendar.current.range(of: .day, in: .month, for: item.dates().start)!.count
                    for k in 0..<ticks {
                        let x = x0 + CGFloat(k) * width / CGFloat(ticks), major = k == 0, tall: CGFloat = major ? 34 : 22
                        let shade = (available[i] ? (major ? 0.9 : 0.58) : (major ? 0.3 : 0.18)) * edge(x)
                        guard shade > 0.01 else { continue }
                        var tick = Path()
                        tick.move(to: CGPoint(x: x, y: 66 - tall / 2)); tick.addLine(to: CGPoint(x: x, y: 66 + tall / 2))
                        c.stroke(tick, with: .color(.white.opacity(shade)), style: StrokeStyle(lineWidth: major ? 2 : 1.3, lineCap: .round))
                    }
                    let near = min(max(1 - abs(CGFloat(i) - at), 0), 1)
                    let grey = available[i] ? mix(0x7A, 0xFF, near) : mix(0x47, 0x6E, near)
                    let label = c.resolve(Text(item.name).font(.custom(Inter.bold.rawValue, size: 30)).tracking(-1.1).foregroundStyle(Color(white: Double(grey) / 255)))
                    let scale = mix(0.48, 1, near), measured = label.measure(in: size)
                    let left = max(mix(x0 - measured.width * scale / 2, x0 - StatsRuler.rest + 24, near * (1 - lift)), 6)
                    var copy = c
                    copy.opacity = max(edge(x0), Double(near))
                    copy.translateBy(x: left, y: 40)
                    copy.scaleBy(x: scale, y: scale)
                    copy.draw(label, at: .zero, anchor: .bottomLeading)
                }
            }
        }
    }
}

private struct StatsPicker: View {
    @Binding var range: StatsRange
    let first: Date
    @Environment(\.dismiss) private var dismiss
    @State private var year = 2026
    @State private var month = 1
    @State private var byMonth = true

    var body: some View {
        let now = StatsRange.now(), start = StatsRange.now(date: min(first, Date()))
        let months = Array((year == start.year ? start.month! : 1)...(year == now.year ? now.month! : 12))
        SheetFrame {
            Text("Show by").type(36, .bold, em: -0.039).foregroundStyle(.white).padding(.bottom, 10)
            option("Month", byMonth) { byMonth = true }
            option("Year", !byMonth) { byMonth = false }
            Rectangle().fill(Color(hex: 0x555555)).frame(height: 1).padding(.vertical, 18)
            Text("What year?").type(36, .bold, em: -0.039).foregroundStyle(.white)
            Picker("Year", selection: $year) { ForEach(start.year...now.year, id: \.self) { Text(String($0)).tag($0) } }.pickerStyle(.wheel).frame(height: 130)
            if byMonth {
                Text("What month?").type(36, .bold, em: -0.039).foregroundStyle(.white).padding(.top, 10)
                Picker("Month", selection: $month) {
                    ForEach(months, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1] + (year == now.year && $0 == now.month ? " (this month)" : "")).tag($0) }
                }
                .pickerStyle(.wheel).frame(height: 130)
            }
            WideButton(title: "Done") {
                range = StatsRange(year: year, month: byMonth ? min(max(month, months.first!), months.last!) : nil)
                dismiss()
            }
            .padding(.top, 12)
        }
        .onAppear { year = range.year; month = range.month ?? now.month!; byMonth = range.month != nil }
    }

    private func option(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.tick(); withAnimation(Motion.fade) { action() } } label: {
            HStack(spacing: 14) {
                Circle().fill(Color(hex: 0xD9D9D9)).frame(width: 28, height: 28).overlay { if on { Circle().fill(Color(hex: 0x2A2A2A)).frame(width: 12, height: 12) } }
                Text(title).type(18, .bold, em: -0.02).foregroundStyle(.white)
                Spacer()
                if on { Text("Selected").type(13, .semibold, em: 0).foregroundStyle(Ink.muted) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color(hex: on ? 0x4A4A4A : 0x2A2A2A), in: RoundedRectangle(cornerRadius: 14))
            .overlay { if on { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.45), lineWidth: 1) } }
        }
        .buttonStyle(.plain).padding(.vertical, 5)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
