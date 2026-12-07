import Foundation

/// Out this week: the picks that have not started at the drawn moment, soonest first, and the words for each.
struct OutModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var out: OutSection?
    var status: SectionStatus

    /// The widget shows this many rows at most.
    static let maxRows = 3

    /// Picks that have not started, soonest first. A pick with no start cannot be placed and is left out.
    var upcoming: [OutSection.Pick] {
        (out?.items ?? []).filter { ($0.start ?? .distantPast) > now }.sorted { $0.start! < $1.start! }
    }

    /// The rows drawn now: the first three that have not started.
    var rows: [Row] { upcoming.prefix(Self.maxRows).map { OutLogic.row($0, now: now, timeZone: timeZone) } }

    /// The 7 day strip, today first.
    var week: [OutLogic.Day] { OutLogic.week(upcoming, now: now, timeZone: timeZone) }

    /// "AS OF 2:10 PM" in place of the label when the list is old or the hub says it is down.
    var ageLabel: String? {
        guard status.showAge, let a = status.asOf else { return nil }
        return Wording.asOf(a, now: now, timeZone: timeZone).uppercased()
    }

    /// With no list at all: why, in two lines.
    var missing: (title: String, sub: String?) {
        let st = status
        if st.notSetUp { return ("Not connected yet", "Open Glance to add the hub") }
        switch st.downReason {
        case "starting"?: return ("The hub is starting", "Back in a moment")
        case "not_configured"?: return ("No picks yet", "Picks are not set up on the hub")
        case .some: return ("No picks right now", "The hub could not read them")
        case nil: break
        }
        if st.neverReached { return ("Hub out of reach", "Is Tailscale on?") }
        return ("Waiting for the hub", nil)
    }

    struct Row: Equatable, Sendable {
        /// "SAT", "TODAY", "TONIGHT"
        var day: String
        /// The pick is today: the day word gets the accent.
        var isToday: Bool
        /// "8 PM", "7:30 PM"
        var time: String
        var title: String
        var venue: String?
        /// "from $38", added to the venue line only if it fits whole.
        var price: String?
        var url: URL?
    }
}

enum OutLogic {
    private static func calendar(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    private static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    /// The day word: "TONIGHT" for a pick today at 5 PM or later, "TODAY" before, else the weekday ("SAT").
    /// Tomorrow is its weekday too: "TOMORROW" does not fit the column.
    static func dayWord(_ start: Date, now: Date, timeZone tz: TimeZone) -> (word: String, today: Bool) {
        let cal = calendar(tz)
        if cal.isDate(start, inSameDayAs: now) {
            return (cal.component(.hour, from: start) >= 17 ? "TONIGHT" : "TODAY", true)
        }
        return (formatter("EEE", tz).string(from: start).uppercased(), false)
    }

    /// "8 PM" on the hour, "7:30 PM" otherwise.
    static func time(_ d: Date, timeZone tz: TimeZone) -> String {
        formatter(calendar(tz).component(.minute, from: d) == 0 ? "h a" : "h:mm a", tz).string(from: d)
    }

    static func row(_ p: OutSection.Pick, now: Date, timeZone tz: TimeZone) -> OutModel.Row {
        let start = p.start ?? now
        let day = dayWord(start, now: now, timeZone: tz)
        return OutModel.Row(day: day.word, isToday: day.today, time: time(start, timeZone: tz),
                            title: p.title ?? "A pick", venue: p.venue ?? p.area,
                            price: p.priceFrom.flatMap { $0 > 0 ? "from $\($0)" : nil },
                            url: LeftyLinkTarget.wrap(p.url))
    }

    struct Day: Equatable, Sendable {
        /// "T", "F", "S"
        var letter: String
        var hasPick: Bool
    }

    /// Seven days from today: a letter each, and whether a pick that has not started falls on it.
    static func week(_ upcoming: [OutSection.Pick], now: Date, timeZone tz: TimeZone) -> [Day] {
        let cal = calendar(tz)
        let today = cal.startOfDay(for: now)
        let letter = formatter("EEEEE", tz)
        return (0..<7).map { i in
            let day = cal.date(byAdding: .day, value: i, to: today) ?? today
            let has = upcoming.contains { p in p.start.map { cal.isDate($0, inSameDayAs: day) } ?? false }
            return Day(letter: letter.string(from: day), hasPick: has)
        }
    }

    /// The moments the picture changes with no network: each start (a row rolls off), and each midnight before
    /// the last one (the day words move: "SAT" turns into "TODAY").
    static func timelineDates(_ out: OutSection?, now: Date, timeZone tz: TimeZone, horizon: TimeInterval) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        let starts = (out?.items ?? []).compactMap(\.start).filter { $0 > now && $0 <= end }
        var dates = starts
        let cal = calendar(tz)
        var day = cal.startOfDay(for: now)
        let last = starts.max() ?? now
        while let next = cal.date(byAdding: .day, value: 1, to: day), next <= max(last, now.addingTimeInterval(1)), next <= end {
            dates.append(next)
            day = next
        }
        // The first midnight always: "TONIGHT" and the strip turn over even with nothing left this week.
        if let first = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)), first <= end { dates.append(first) }
        return Array(Set(dates)).sorted()
    }
}
