import Foundation

/// Use it or lose it: the credit or trial that runs out next. Days left are worked out again from the deadline at
/// the drawn moment (New York days), so an old answer never shows a wrong count and a passed deadline is skipped.
struct ExpiringModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var expiring: Expiring?
    var status: SectionStatus

    /// The tick strip covers this many days, today first.
    static let tickDays = 30

    struct Shown: Equatable, Sendable {
        var item: Expiring.Item
        /// 0 on the last day.
        var daysLeft: Int
        var due: Bool
    }

    /// The soonest item whose deadline has not passed.
    var shown: Shown? { live.first }

    private var live: [Shown] {
        (expiring?.items ?? []).compactMap { item -> Shown? in
            guard let d = ExpiringLogic.daysLeft(item, now: now, asOf: status.asOf, timeZone: timeZone), d >= 0 else { return nil }
            // Inside the nudge window by the hub; the last day is always inside it.
            return Shown(item: item, daysLeft: d, due: (item.due ?? false) || d == 0)
        }
        .enumerated().sorted { ($0.element.daysLeft, $0.offset) < ($1.element.daysLeft, $1.offset) }.map(\.element)
    }

    /// How many more there are beyond the one shown ("+3"), passed ones taken off.
    var more: Int {
        guard expiring != nil, shown != nil else { return 0 }
        let items = expiring?.items ?? []
        let passed = items.count - live.count
        return max(0, (expiring?.count ?? items.count) - passed - 1)
    }

    /// "as of Dec 3", in place of the amount, when the list is old or the hub says it is down.
    var ageLine: String? {
        guard status.showAge, let a = status.asOf else { return nil }
        return "as of " + Wording.monthDay(a, timeZone: timeZone)
    }

    /// The tick strip: which tick is the deadline (nil when it is further out than the strip).
    var deadlineTick: Int? {
        guard let s = shown, s.daysLeft < Self.tickDays else { return nil }
        return s.daysLeft
    }

    /// Smart Stack: surface it when something is due, most on its last two days.
    var relevance: Float {
        guard let s = shown else { return 5 }
        if s.daysLeft <= 1 { return 100 }
        return s.due ? 80 : 5
    }

    /// With no list at all: why, in two lines.
    var missing: (title: String, sub: String?) {
        let st = status
        if st.notSetUp { return ("Not connected yet", "Open Glance to add the hub") }
        switch st.downReason {
        case "starting"?: return ("The hub is starting", "Back in a moment")
        case "not_configured"?: return ("No list yet", "Credits are not set up on the hub")
        case .some: return ("No list right now", "The hub could not read it")
        case nil: break
        }
        if st.neverReached { return ("Hub out of reach", "Is Tailscale on?") }
        return ("Waiting for the hub", nil)
    }
}

enum ExpiringLogic {
    private static func calendar(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    /// `YYYY-MM-DD` as that day's start in the time zone.
    static func day(_ s: String?, timeZone tz: TimeZone) -> Date? {
        guard let s else { return nil }
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar(tz).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Whole days from the drawn day to the deadline, 0 on the day, negative once passed. With no readable deadline,
    /// the hub's own count, moved on by the days since it was said.
    static func daysLeft(_ item: Expiring.Item, now: Date, asOf: Date?, timeZone tz: TimeZone) -> Int? {
        let cal = calendar(tz)
        let today = cal.startOfDay(for: now)
        if let deadline = day(item.deadline, timeZone: tz) {
            return cal.dateComponents([.day], from: today, to: deadline).day
        }
        guard let given = item.daysLeft else { return nil }
        let said = asOf.map { cal.startOfDay(for: $0) } ?? today
        return given - (cal.dateComponents([.day], from: said, to: today).day ?? 0)
    }

    /// The next two midnights: the count turns over, and a passed item gives way to the next.
    static func timelineDates(now: Date, timeZone tz: TimeZone) -> [Date] {
        let cal = calendar(tz)
        let today = cal.startOfDay(for: now)
        return (1...2).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }
}
