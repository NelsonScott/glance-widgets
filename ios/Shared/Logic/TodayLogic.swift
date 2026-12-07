import Foundation

/// Where the next event stands at one moment. Pure: the Today widget's timeline is this, asked for many moments.
enum TodayPhase: Equatable, Sendable {
    /// Time to leave is ahead. Whole minutes left as a clock is read (5:53 to 6:05 is 12), at least 1.
    case leaveBy(minutes: Int)
    /// Leave-by is here or has passed; the event has not started.
    case leaveNow(minutesAgo: Int)
    /// An event with no place to travel to, not started yet. Whole minutes left, at least 1.
    case starts(minutes: Int)
    /// Started, not ended.
    case underway
    /// Nothing to show: no event, or it has ended.
    case clear
}

enum TodayLogic {
    /// An event with no reported end is shown as going on for this long.
    static let assumedLength: TimeInterval = 3600

    static func end(of event: TodaySection.Event) -> Date? {
        event.end ?? event.start?.addingTimeInterval(assumedLength)
    }

    /// Whole minutes until `d`, counted the way a clock is read: 5:53 and some seconds to 6:05 is 12. So the number
    /// changes exactly on the minute, where a timeline entry sits.
    static func minutes(until d: Date, from now: Date) -> Int {
        Int((d.timeIntervalSince(now) / 60).rounded(.up))
    }

    static func phase(event: TodaySection.Event?, now: Date) -> TodayPhase {
        guard let event, let start = event.start, let end = end(of: event) else { return .clear }
        if now >= end { return .clear }
        if now >= start { return .underway }
        if let leave = event.leaveBy {
            if leave > now { return .leaveBy(minutes: minutes(until: leave, from: now)) }
            return .leaveNow(minutesAgo: Int(now.timeIntervalSince(leave) / 60))
        }
        return .starts(minutes: minutes(until: start, from: now))
    }

    // MARK: Warmth

    /// 0 (calm) to 1 (leave now): how far the Today field has warmed. It starts 45 minutes before leave-by, is most
    /// of the way by 15, and stays at 1 from leave-by until the event starts. What color that is, is the look's call.
    static let warmthCurve: [(minutes: Double, warmth: Double)] =
        [(45, 0), (30, 0.3), (20, 0.6), (15, 0.8), (10, 0.9), (0, 1)]

    static func warmth(minutesToLeave m: Double) -> Double {
        let c = warmthCurve
        if m >= c[0].minutes { return 0 }
        for i in 1..<c.count where m >= c[i].minutes {
            let a = c[i - 1], b = c[i]
            return a.warmth + (b.warmth - a.warmth) * (a.minutes - m) / (a.minutes - b.minutes)
        }
        return 1
    }

    static func warmth(event: TodaySection.Event?, now: Date) -> Double {
        guard let event, let leave = event.leaveBy else { return 0 }
        switch phase(event: event, now: now) {
        case .leaveBy, .leaveNow: return warmth(minutesToLeave: leave.timeIntervalSince(now) / 60)
        default: return 0
        }
    }

    // MARK: Timeline

    /// Minutes-to-go at which the "in about N h" wording changes (see `Wording.countdown`), above one hour: the
    /// first value that reads as the next step up.
    static func wordingSteps(upTo maxMinutes: Int) -> [Int] {
        var out = [75, 105, 135, 165]
        var m = 210
        while m <= maxMinutes { out.append(m); m += 60 }
        return out.filter { $0 <= maxMinutes }
    }

    /// The moments the Today widget needs an entry for, so the countdown, the day line and the warmth stay right
    /// between refreshes with no network: every minute from an hour before leave-by (or the start) until the event
    /// starts and through the last hour of the event, every five minutes otherwise, plus the exact moments the
    /// wording or the phase changes. Minute entries are counted from the time they count down to, so the number on
    /// the widget changes when it should even if that time is not on a whole minute.
    static func timelineDates(event: TodaySection.Event?, now: Date, horizon: TimeInterval = 2 * 3600, cap: Int = 90) -> [Date] {
        let last = now.addingTimeInterval(horizon)
        var set = Set<Date>([now])
        func add(_ d: Date?) { if let d, d > now, d <= last { set.insert(d) } }
        func everyMinute(to key: Date, from a: Date, through b: Date) {
            var n = (max(a, now).timeIntervalSince(key) / 60).rounded(.up)
            while true {
                let d = key.addingTimeInterval(n * 60)
                if d > b || d > last { break }
                add(d)
                n += 1
            }
        }
        /// The moments "in about N h" changes on the way to `key`.
        func wordingChanges(to key: Date) {
            for step in wordingSteps(upTo: max(0, minutes(until: key, from: now))) {
                add(key.addingTimeInterval(-Double(step - 1) * 60))
            }
        }

        if let event, let start = event.start, let end = end(of: event), end > now {
            if start > now {
                let key = event.leaveBy ?? start
                everyMinute(to: key, from: key.addingTimeInterval(-3600), through: start)
                wordingChanges(to: key)
            }
            everyMinute(to: end, from: max(start, end.addingTimeInterval(-3600)), through: end)
            wordingChanges(to: end)
            add(event.leaveBy)
            add(start)
            add(end)
        }
        var t = (now.timeIntervalSinceReferenceDate / 300).rounded(.up) * 300
        while t <= last.timeIntervalSinceReferenceDate {
            add(Date(timeIntervalSinceReferenceDate: t))
            t += 300
        }
        return Array(set.sorted().prefix(cap))
    }

    // MARK: Day line

    /// The day line, to scale: from now (left) to the event (right), with clock ticks between, the travel bar, and
    /// the event's mark. Positions are fractions of the window, 0 to 1.
    struct DayLine: Equatable, Sendable {
        struct Tick: Equatable, Sendable {
            var at: Date
            var x: Double
            var label: String
        }
        var start: Date
        var end: Date
        var ticks: [Tick]
        /// Leave to arrive.
        var travel: ClosedRange<Double>?
        /// The event's start, or its end while it is underway. Nil on a clear day.
        var mark: Double?
        /// Leaving now would arrive after the start.
        var late: Bool
    }

    /// How long the line is on a clear day.
    static let clearWindow: TimeInterval = 8 * 3600
    static let minWindow: TimeInterval = 15 * 60
    /// Tick spacing choices in minutes; the smallest that keeps columns at least this fraction of the line wide.
    static let tickChoices = [15, 30, 60, 120, 180, 360, 720]
    static let minTickGap = 0.18
    /// Where a tick may sit: clear of the "Now" label on the left and with room for its own label on the right.
    static let tickSpan = 0.12...0.86

    static func dayLine(event: TodaySection.Event?, now: Date, timeZone: TimeZone) -> DayLine {
        let ph = phase(event: event, now: now)
        var end = now.addingTimeInterval(clearWindow)
        var travelDates: (Date, Date)?
        var markDate: Date?
        var late = false
        if let event, let start = event.start {
            switch ph {
            case .leaveBy:
                end = start
                markDate = start
                if let leave = event.leaveBy, let min = event.travel?.minutes {
                    travelDates = (leave, leave.addingTimeInterval(Double(min) * 60))
                }
            case .leaveNow:
                end = start
                markDate = start
                if let min = event.travel?.minutes {
                    let arrive = now.addingTimeInterval(Double(min) * 60)
                    travelDates = (now, arrive)
                    if arrive > start { late = true; end = arrive }
                }
            case .starts:
                end = start
                markDate = start
            case .underway:
                end = TodayLogic.end(of: event) ?? end
                markDate = end
            case .clear:
                break
            }
        }
        if end.timeIntervalSince(now) < minWindow { end = now.addingTimeInterval(minWindow) }
        let span = end.timeIntervalSince(now)
        func x(_ d: Date) -> Double { min(1, max(0, d.timeIntervalSince(now) / span)) }

        let step = tickChoices.first { Double($0) * 60 / span >= minTickGap } ?? tickChoices.last!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var ticks: [DayLine.Tick] = []
        // Walk the quarter hours of the window; keep those on a multiple of the step by the wall clock.
        var t = (now.timeIntervalSinceReferenceDate / 900).rounded(.up) * 900
        while t < end.timeIntervalSinceReferenceDate {
            let d = Date(timeIntervalSinceReferenceDate: t)
            let c = cal.dateComponents([.hour, .minute], from: d)
            let minuteOfDay = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let fx = x(d)
            if minuteOfDay % step == 0, fx >= tickSpan.lowerBound, fx <= tickSpan.upperBound {
                ticks.append(.init(at: d, x: fx, label: Wording.tick(d, timeZone: timeZone)))
            }
            t += 900
        }
        return DayLine(start: now, end: end, ticks: ticks,
                       travel: travelDates.map { x($0.0)...x($0.1) },
                       mark: markDate.map(x), late: late)
    }

    // MARK: Route

    /// The route strip's content: one bullet per ride, and the three labels under it.
    struct Route: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case transit, walk, other }
        struct Stop: Equatable, Sendable {
            var line: String?
            var color: HexColor?
        }
        var kind: Kind
        var stops: [Stop]
        /// Under the first bullet: where the first ride starts ("Mill St") when the hub knows it, else the
        /// travel time ("about 50 min").
        var start: String?
        /// Between: the travel time when the start is a station, else "change at 14 St-8 Av" or "2 changes".
        var middle: String?
        /// Under the end ring: where the last ride ends ("96 St").
        var end: String?
        /// `start` is the travel time (drawn bold), not a station.
        var startIsDuration: Bool
    }

    static func route(_ travel: TodaySection.Travel?) -> Route? {
        guard let travel else { return nil }
        let mode = (travel.mode ?? "").lowercased()
        let rides = travel.legs.filter { ($0.kind ?? "").lowercased() != "walk" }
        let time = travel.minutes.map { "about \(Wording.duration($0))" }
        if !rides.isEmpty {
            let stops = rides.map { Route.Stop(line: $0.line, color: $0.color) }
            if let from = rides[0].from {
                // The real hub: the first station, the time, the last station.
                return Route(kind: .transit, stops: stops, start: from, middle: time, end: rides.last?.to, startIsDuration: false)
            }
            let middle: String?
            switch rides.count {
            case 1: middle = nil
            case 2: middle = rides[0].to.map { "change at \($0)" }
            default: middle = "\(rides.count - 1) changes"
            }
            return Route(kind: .transit, stops: stops, start: time, middle: middle, end: rides.last?.to, startIsDuration: true)
        }
        guard let minutes = travel.minutes else { return nil }
        let d = Wording.duration(minutes)
        if mode.hasPrefix("walk") {
            return Route(kind: .walk, stops: [], start: "\(d) walk", middle: nil, end: nil, startIsDuration: true)
        }
        let how: String
        if mode.hasPrefix("bik") || mode.hasPrefix("bicycl") || mode.hasPrefix("cycl") { how = "about \(d) by bike" }
        else if mode.hasPrefix("driv") || mode == "car" || mode.hasPrefix("ride") || mode == "uber" || mode == "taxi" { how = "about \(d) by car" }
        else { how = "about \(d)" }
        return Route(kind: .other, stops: [], start: how, middle: nil, end: nil, startIsDuration: true)
    }
}

/// Every word and number format the widgets show. US English, 12 hour clock, as on the board. No em dashes.
enum Wording {
    private static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    /// "Thursday, Dec 3"
    static func headerDate(_ d: Date, timeZone: TimeZone) -> String { formatter("EEEE, MMM d", timeZone).string(from: d) }
    /// "Thursday"
    static func weekday(_ d: Date, timeZone: TimeZone) -> String { formatter("EEEE", timeZone).string(from: d) }
    /// "Dec 3"
    static func monthDay(_ d: Date, timeZone: TimeZone) -> String { formatter("MMM d", timeZone).string(from: d) }
    /// ("6:05", "PM")
    static func clock(_ d: Date, timeZone: TimeZone) -> (time: String, ampm: String) {
        (formatter("h:mm", timeZone).string(from: d), formatter("a", timeZone).string(from: d))
    }
    /// "7:00 PM"
    static func time(_ d: Date, timeZone: TimeZone) -> String { formatter("h:mm a", timeZone).string(from: d) }
    /// A day line tick: "3 PM" on the hour, "6:15" between.
    static func tick(_ d: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return formatter(cal.component(.minute, from: d) == 0 ? "h a" : "h:mm", timeZone).string(from: d)
    }

    /// When a later event is: "9:30 PM" today, "Sat 9:30 AM" another day.
    static func when(_ d: Date, now: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.isDate(d, inSameDayAs: now) ? time(d, timeZone: timeZone) : formatter("EEE h:mm a", timeZone).string(from: d)
    }

    /// The age note: "as of 2:09 PM", or "as of Tue 2:09 PM" when that was another day.
    static func asOf(_ d: Date, now: Date, timeZone: TimeZone) -> String { "as of \(when(d, now: now, timeZone: timeZone))" }

    /// Time to go: "in 12 min" under an hour, "in about 1.5 h" under three, "in about 4 h" beyond.
    static func countdown(minutes m: Int) -> String {
        if m < 1 { return "now" }
        if m < 60 { return "in \(m) min" }
        if m < 180 {
            let halves = (Double(m) / 30).rounded()
            let h = halves / 2
            return "in about \(h == h.rounded() ? String(Int(h)) : String(h)) h"
        }
        return "in about \(Int((Double(m) / 60).rounded())) h"
    }

    /// Time since: "7 min ago".
    static func ago(minutes m: Int) -> String {
        if m < 1 { return "now" }
        if m < 60 { return "\(m) min ago" }
        return "over \(m / 60) h ago"
    }

    /// A travel time: "50 min", "1 h 40 min".
    static func duration(_ minutes: Int) -> String {
        if minutes < 100 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    /// "The Lantern Room, Harbor District"
    static func place(name: String?, area: String?) -> String? {
        let parts = [name, area].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The sky in words: the feed's own ("Overcast") when it has them, else the hub's code made readable
    /// ("partly_cloudy" to "Partly cloudy").
    static func condition(_ w: Weather) -> String? { w.desc ?? condition(w.condition) }

    static func condition(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let known = ["partlycloudy": "Partly cloudy", "clear-night": "Clear", "lightning-rainy": "Thunderstorm",
                     "snowy-rainy": "Sleet", "windy-variant": "Windy", "exceptional": "Unusual"]
        if let k = known[raw.lowercased()] { return k }
        let s = raw.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Which picture fits the condition. Nil when the word is not one we know: then no picture is drawn.
    enum Sky: Equatable, Sendable { case sun, moon, partly, cloud, rain, snow, storm, fog, wind }
    static func sky(_ raw: String?) -> Sky? {
        guard let s = raw?.lowercased() else { return nil }
        func has(_ words: String...) -> Bool { words.contains { s.contains($0) } }
        if has("lightning", "thunder", "storm") { return .storm }
        if has("snow", "sleet", "hail", "flurr") { return .snow }
        if has("rain", "pour", "drizzle", "shower") { return .rain }
        if has("fog", "mist", "haz") { return .fog }
        if has("partly", "mostly sunny", "mostly clear") { return .partly }
        if has("cloud", "overcast") { return .cloud }
        if has("night") { return .moon }
        if has("wind") { return .wind }
        if has("sun", "clear", "fair") { return .sun }
        return nil
    }

    /// "kindle" as the hub sends it: "on Kindle".
    static func source(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        return "on " + raw.prefix(1).uppercased() + raw.dropFirst()
    }

    /// A book's title as a cover sets it: the title, and the part after a colon or in a closing bracket as a line
    /// of its own ("The Odyssey" / "A New Translation", "Dune" / "Dune Chronicles, Book 1"). Nothing is reworded.
    static func bookTitle(_ raw: String?) -> (title: String, subtitle: String?) {
        guard let raw, !raw.isEmpty else { return ("Untitled", nil) }
        if let r = raw.range(of: ": ") {
            let head = raw[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
            let tail = raw[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if head.count >= 2, !tail.isEmpty { return (head, tail) }
        }
        if raw.hasSuffix(")"), let open = raw.range(of: " (", options: .backwards) {
            let head = raw[..<open.lowerBound].trimmingCharacters(in: .whitespaces)
            let tail = String(raw[open.upperBound...].dropLast()).trimmingCharacters(in: .whitespaces)
            if head.count >= 2, !tail.isEmpty { return (head, tail) }
        }
        return (raw, nil)
    }

    /// A button press that did not work, from the hub's error code or the client's own words, short enough for a
    /// widget's label line.
    static func pressFailed(_ error: String) -> String {
        switch error.lowercased() {
        case "hub out of reach": return "Hub out of reach"
        case "timeout": return "No answer in time"
        case "unreachable": return "Out of reach"
        case "token refused": return "Token refused"
        case "not set up", "not_configured": return "Not set up"
        case "tv_off": return "The TV is off"
        default: return "Did not work"
        }
    }

    /// A hub note as a line of its own: "already there" to "Already there".
    static func sentence(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    /// The bottom band of Today.
    struct NeedsLine: Equatable, Sendable {
        var count: Int
        var title: String
        var detail: String?
    }

    static func needs(_ n: NeedsYou) -> NeedsLine {
        let count = max(0, n.count ?? n.items.count)
        let working: String? = n.stewardsWorking.flatMap { $0 <= 0 ? nil : "\($0) in progress" }
        if count == 0 { return NeedsLine(count: 0, title: "Nothing needs you", detail: working) }
        guard let first = n.items.first, let title = first.title else {
            return NeedsLine(count: count, title: count == 1 ? "1 thing needs you" : "\(count) things need you", detail: working)
        }
        var bits: [String] = []
        if let m = first.matter { bits.append(m) }
        if count > 1 { bits.append("\(count - 1) more") }
        return NeedsLine(count: count, title: title, detail: bits.isEmpty ? nil : bits.joined(separator: " · "))
    }
}
