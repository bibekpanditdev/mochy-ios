import Foundation

/// A month or a year to look back on.
struct StatsRange: Hashable {
    var year: Int
    /// 1 to 12, or nil for the whole year.
    var month: Int?

    static func now(_ calendar: Calendar = .current, date: Date = Date()) -> StatsRange {
        StatsRange(year: calendar.component(.year, from: date), month: calendar.component(.month, from: date))
    }

    func dates(_ calendar: Calendar = .current) -> DateInterval {
        let start = calendar.date(from: DateComponents(year: year, month: month ?? 1))!
        return DateInterval(start: start, end: calendar.date(byAdding: month == nil ? .year : .month, value: 1, to: start)!)
    }

    var previous: StatsRange {
        guard let month else { return StatsRange(year: year - 1) }
        return month == 1 ? StatsRange(year: year - 1, month: 12) : StatsRange(year: year, month: month - 1)
    }

    func contains(_ date: Date, _ calendar: Calendar = .current) -> Bool {
        let dates = dates(calendar)
        return date >= dates.start && date < dates.end
    }

    var name: String { month.map { Calendar.current.monthSymbols[$0 - 1] } ?? String(year) }
}

/// Everything the stats page shows about one month or year, worked out from what was heard.
struct ListeningStats {
    struct Song: Identifiable { var id: String { track.id }; let track: Track; let plays: Int; let seconds: Double }
    struct Artist: Identifiable { var id: String { name }; let name: String; let plays: Int; let seconds: Double; let cover: Cover }
    struct Share: Identifiable { var id: String { name }; let name: String; let part: Double; let seconds: Double }
    struct Repeat { let song: Track; let plays: Int; let day: Date }

    let range: StatsRange
    let total: Double
    let plays: Int
    let songs: [Song]
    let artists: [Artist]
    let albums: Int
    let genres: [Share]
    /// Seconds from Monday to Sunday.
    let weekdays: [Double]
    /// Seconds for every hour of the day.
    let hours: [Double]
    /// Seconds for every day of the month, or every month of the year.
    let timeline: [Double]
    /// Nil when the time before was too quiet to compare with.
    let previous: Double?
    let stillRunning: Bool
    let fresh: [Song]
    let onRepeat: Repeat?
    let activeDays: Int
    let elapsedDays: Int
    let streak: Int
    let longestSitting: (seconds: Double, start: Date)?
    let biggestDay: (seconds: Double, day: Date)?

    init(_ listens: [Listen], tracks: [Track], range: StatsRange, now: Date = Date(), calendar: Calendar = .current) {
        let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let dates = range.dates(calendar)
        let here = listens.filter { $0.date >= dates.start && $0.date < dates.end && byID[$0.track] != nil }.sorted { $0.date < $1.date }
        self.range = range
        total = here.reduce(0) { $0 + $1.seconds }
        plays = here.count
        stillRunning = now < dates.end

        func songs(_ from: [Listen]) -> [Song] {
            Dictionary(grouping: from, by: \.track).map { Song(track: byID[$0]!, plays: $1.count, seconds: $1.reduce(0) { $0 + $1.seconds }) }
                .sorted { ($0.plays, $0.seconds, $1.track.title) > ($1.plays, $1.seconds, $0.track.title) }
        }
        let heard = songs(here)
        self.songs = heard
        artists = Dictionary(grouping: heard, by: \.track.artist).map { name, songs in
            Artist(name: name, plays: songs.reduce(0) { $0 + $1.plays }, seconds: songs.reduce(0) { $0 + $1.seconds }, cover: songs[0].track.cover)
        }.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
        albums = Set(heard.compactMap(\.track.albumID)).count
        let named = heard.filter { !$0.track.genre.isEmpty }
        let all = max(named.reduce(0) { $0 + $1.seconds }, 1)
        genres = Dictionary(grouping: named, by: \.track.genre).map { name, songs in
            let seconds = songs.reduce(0) { $0 + $1.seconds }
            return Share(name: name, part: seconds / all, seconds: seconds)
        }.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }

        var weekdays = [Double](repeating: 0, count: 7), hours = [Double](repeating: 0, count: 24), days: [Date: Double] = [:]
        let slots = range.month == nil ? 12 : calendar.range(of: .day, in: .month, for: dates.start)!.count
        var timeline = [Double](repeating: 0, count: slots)
        var sitting: (seconds: Double, start: Date)?, best: (seconds: Double, start: Date)?, end = Date.distantPast
        for listen in here {
            // Calendar counts Sunday as 1, Mochy starts with Monday.
            weekdays[(calendar.component(.weekday, from: listen.date) + 5) % 7] += listen.seconds
            hours[calendar.component(.hour, from: listen.date)] += listen.seconds
            days[calendar.startOfDay(for: listen.date), default: 0] += listen.seconds
            timeline[calendar.component(range.month == nil ? .month : .day, from: listen.date) - 1] += listen.seconds
            // Ten quiet minutes end a sitting.
            sitting = listen.date.timeIntervalSince(end) > 600 ? (listen.seconds, listen.date) : (sitting!.seconds + listen.seconds, sitting!.start)
            end = listen.date.addingTimeInterval(listen.seconds)
            if sitting!.seconds > (best?.seconds ?? 0) { best = sitting }
        }
        self.weekdays = weekdays
        self.hours = hours
        self.timeline = timeline
        longestSitting = best
        biggestDay = days.max { $0.value < $1.value }.map { ($0.value, $0.key) }
        activeDays = days.count
        elapsedDays = max(calendar.dateComponents([.day], from: dates.start, to: min(now, dates.end.addingTimeInterval(-1))).day ?? 0, 0) + 1
        var run = 0, longest = 0, last: Date?
        for day in days.keys.sorted() {
            run = last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } == day ? run + 1 : 1
            longest = max(longest, run)
            last = day
        }
        streak = longest

        // Compares a running month with the same stretch of the one before.
        let old = range.previous.dates(calendar)
        let until = stillRunning ? min(old.start.addingTimeInterval(now.timeIntervalSince(dates.start)), old.end) : old.end
        let before = listens.reduce(0) { $1.date >= old.start && $1.date < until ? $0 + $1.seconds : $0 }
        previous = before >= 600 ? before : nil

        let known = Set(listens.lazy.filter { $0.date < dates.start }.map(\.track))
        // A first month is all new, which says nothing.
        fresh = known.isEmpty ? [] : heard.filter { !known.contains($0.track.id) }
        let sameDay = Dictionary(grouping: here) { "\($0.track)|\(calendar.startOfDay(for: $0.date).timeIntervalSince1970)" }
        onRepeat = sameDay.values.max { ($0.count, $1[0].date) < ($1.count, $0[0].date) }.flatMap { plays in
            plays.count >= 4 ? Repeat(song: byID[plays[0].track]!, plays: plays.count, day: plays[0].date) : nil
        }
    }

    /// 2h 05m, or 45m under an hour.
    static func short(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? String(format: "%dh %02dm", minutes / 60, minutes % 60) : "\(minutes)m"
    }

    /// The line under the total, such as "↑ 12% more than May".
    var comparison: (text: String, up: Bool)? {
        guard let previous else { return nil }
        let percent = Int((total - previous) * 100 / previous), name = range.previous.name, end = stillRunning ? " at this point" : ""
        if percent >= 3 { return ("↑ \(percent)% more than \(name)\(end)", true) }
        if percent <= -3 { return ("↓ \(-percent)% less than \(name)\(end)", false) }
        return ("About the same as \(name)\(end)", false)
    }
}
