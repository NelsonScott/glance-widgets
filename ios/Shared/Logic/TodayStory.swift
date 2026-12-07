import Foundation

/// What the Today widget says at one moment, before any look draws it: which fact is the big one, the words, the
/// numbers, the graphics' data. Pure, so every fixture and every minute of the timeline can be tested.
///
/// The big fact, in order: the leave-by time; the start of an event with no travel; the end of an event that is on;
/// then, with nothing ahead, the temperature; and with no weather either, the date.
struct TodayStory: Equatable, Sendable {
    /// "Thursday, Dec 3"
    var date: String
    /// Top right, when the weather is not the big fact: "Riverside 53°".
    var weatherBrief: String?
    var sky: Wording.Sky?
    /// Top right instead of the weather when the calendar value is old: "as of 2:09 PM".
    var ageNote: String?
    var hero: Hero
    var mid: Mid
    var needs: Needs
    /// 0 calm to 1 leave now.
    var warmth: Double
    var dayLine: TodayLogic.DayLine
    /// Tap targets, already wrapped for the app to pass on.
    var mapsURL: URL?
    var needsURL: URL?

    enum Hero: Equatable, Sendable {
        /// "Leave by" / "6:05" / "PM" / "in about 4 h", and the two times the dial's arc runs between.
        case time(label: String, time: String, ampm: String, chip: String?, from: Date, to: Date)
        /// "Riverside" / "53°" / "Cloudy" / "H 55° L 41°"
        case weather(place: String?, temp: String, words: String?, chip: String?)
        /// "Thursday" / "Dec 3"
        case date(label: String, text: String)
    }

    enum Mid: Equatable, Sendable {
        /// The event band: title, "7:00 PM", the line under it, and one of: the route, the hub's note on why there
        /// is no leave time ("Already there"), or the days until what is next.
        case event(title: String, time: String, sub: String?, route: TodayLogic.Route?, note: String?, week: Week?)
        /// Nothing left today.
        case clear(title: String, sub: String?, week: Week)
        /// No calendar to show: not set up, hub out of reach, source down, or the phone is locked.
        case note(title: String, sub: String?)
    }

    /// The days from today to the next event, as a strip: a ring for today, one small ring per empty day between,
    /// a dot for the day of the event. With nothing in the next 7 days: seven rings and no dot.
    struct Week: Equatable, Sendable {
        /// Rings before the end, today included (1 = the event is today or tomorrow).
        var emptyDays: Int
        var hasEnd: Bool
        var leftLabel: String
        var rightLabel: String?
    }

    enum Needs: Equatable, Sendable {
        /// Nothing waits on you. `rings`: one per thing in progress, 0 when there are too many to draw.
        case clear(title: String, detail: String?, rings: Int)
        case asks(count: Int, title: String, detail: String?)
        case unknown(title: String, detail: String?)
    }

    /// More working stewards than this are said in words only.
    static let maxRings = 5

    init(model m: TodayModel, locked: Bool = false) {
        let tz = m.timeZone, now = m.now
        date = Wording.headerDate(now, timeZone: tz)
        let event = locked ? nil : m.liveEvent
        let phase = locked ? TodayPhase.clear : m.phase
        warmth = locked ? 0 : m.warmth
        dayLine = TodayLogic.dayLine(event: event, now: now, timeZone: tz)
        mapsURL = LeftyLinkTarget.wrap(event?.mapsURL)
        needsURL = locked ? nil : LeftyLinkTarget.wrap(m.needs?.url ?? m.needs?.items.first?.url)
        sky = nil
        weatherBrief = nil
        ageNote = nil

        // The big fact.
        var hero: Hero?
        if let e = event {
            switch phase {
            case .leaveBy(let min):
                if let leave = e.leaveBy {
                    let c = Wording.clock(leave, timeZone: tz)
                    hero = .time(label: "Leave by", time: c.time, ampm: c.ampm, chip: Wording.countdown(minutes: min), from: now, to: leave)
                }
            case .leaveNow(let ago):
                if let leave = e.leaveBy {
                    let c = Wording.clock(leave, timeZone: tz)
                    hero = .time(label: "Leave now", time: c.time, ampm: c.ampm, chip: ago < 1 ? nil : Wording.ago(minutes: ago), from: leave, to: now)
                }
            case .starts(let min):
                if let start = e.start {
                    let c = Wording.clock(start, timeZone: tz)
                    hero = .time(label: "Starts at", time: c.time, ampm: c.ampm, chip: Wording.countdown(minutes: min), from: now, to: start)
                }
            case .underway:
                if let end = e.end {
                    let c = Wording.clock(end, timeZone: tz)
                    let left = max(0, TodayLogic.minutes(until: end, from: now))
                    hero = .time(label: "On now, ends at", time: c.time, ampm: c.ampm, chip: Wording.countdown(minutes: left), from: now, to: end)
                } else if let start = e.start {
                    let c = Wording.clock(start, timeZone: tz)
                    let ago = max(0, Int(now.timeIntervalSince(start) / 60))
                    hero = .time(label: "Started at", time: c.time, ampm: c.ampm, chip: Wording.ago(minutes: ago), from: start, to: now)
                }
            case .clear:
                break
            }
        }
        let w = m.weather
        if hero == nil, let w, let t = w.tempF {
            // The temperature is shown even when old, then with its age in place of the high and low.
            var chip: String?
            if m.weatherStatus.showAge, let a = w.head.asOf {
                chip = Wording.asOf(a, now: now, timeZone: tz)
            } else if let hi = w.highF, let lo = w.lowF {
                chip = "H \(hi)° L \(lo)°"
            }
            hero = .weather(place: w.place, temp: "\(t)°", words: Wording.condition(w), chip: chip)
            sky = Self.sky(w, now: now, tz: tz)
        }
        if case .time = hero, let w = m.freshWeather, let t = w.tempF {
            weatherBrief = [w.place, "\(t)°"].compactMap { $0 }.joined(separator: " ")
            sky = Self.sky(w, now: now, tz: tz)
        }
        self.hero = hero ?? .date(label: Wording.weekday(now, timeZone: tz), text: Wording.monthDay(now, timeZone: tz))
        if case .date = self.hero { date = "Today" }

        // The event band.
        let st = m.todayStatus
        if locked {
            mid = .note(title: "Unlock to see your day", sub: nil)
        } else if !st.hasValue {
            mid = Self.missing(st, what: "calendar")
        } else if let e = event {
            if st.showAge, let a = st.asOf { ageNote = Wording.asOf(a, now: now, timeZone: tz) }
            let showRoute: Bool
            switch phase {
            case .leaveBy, .leaveNow: showRoute = true
            default: showRoute = false
            }
            let route = showRoute ? TodayLogic.route(e.travel) : nil
            var bits: [String] = []
            if let p = Wording.place(name: e.placeName, area: e.placeArea) { bits.append(p) }
            var note: String?
            if route == nil, phase != .underway {
                if let n = e.leaveNote, e.leaveBy == nil { note = Wording.sentence(n) }
                else if let end = e.end { bits.append("until \(Wording.time(end, timeZone: tz))") }
            }
            let week = route == nil && note == nil ? Self.week(after: m.liveAfter, now: now, tz: tz, withEvent: true) : nil
            mid = .event(title: e.title ?? "Untitled event", time: e.start.map { Wording.time($0, timeZone: tz) } ?? "",
                         sub: bits.isEmpty ? nil : bits.joined(separator: " · "), route: route, note: note, week: week)
        } else {
            if st.showAge, let a = st.asOf { ageNote = Wording.asOf(a, now: now, timeZone: tz) }
            let after = m.liveAfter
            let week = Self.week(after: after, now: now, tz: tz, withEvent: false)
                ?? Week(emptyDays: 7, hasEnd: false, leftLabel: "Today", rightLabel: nil)
            mid = .clear(title: "Nothing else today",
                         sub: after.map { "Next: \($0.title ?? "an event")" } ?? "Nothing in the next 7 days", week: week)
        }

        // The bottom band.
        let ns = m.needsStatus
        if let n = m.needs, ns.hasValue {
            let line = Wording.needs(n)
            let age = ns.showAge ? ns.asOf.map { Wording.asOf($0, now: now, timeZone: tz) } : nil
            if line.count == 0 {
                let working = n.stewardsWorking ?? 0
                needs = .clear(title: line.title, detail: age ?? line.detail, rings: working <= Self.maxRings ? max(0, working) : 0)
            } else if locked {
                needs = .asks(count: line.count, title: line.count == 1 ? "1 thing needs you" : "\(line.count) things need you", detail: "Unlock to see")
            } else {
                needs = .asks(count: line.count, title: line.title, detail: age ?? line.detail)
            }
        } else {
            let note = Self.missing(ns, what: "to-do list")
            if case .note(_, let sub) = note { needs = .unknown(title: "No word on what needs you", detail: ns.notSetUp ? nil : sub) }
            else { needs = .unknown(title: "No word on what needs you", detail: nil) }
        }
        // The same reason is not said twice, one band above the other.
        if case .note(_, let why) = mid, case .unknown(let title, let detail) = needs, detail == why {
            needs = .unknown(title: title, detail: nil)
        }
    }

    private static func sky(_ w: Weather, now: Date, tz: TimeZone) -> Wording.Sky? {
        guard let s = Wording.sky(w.condition) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let hour = cal.component(.hour, from: now)
        // A clear sky after dark is a moon. Sunrise and sunset are not reported, so this is by the clock.
        return s == .sun && (hour >= 20 || hour < 6) ? .moon : s
    }

    /// The words for a section with nothing to show, by why.
    static func missing(_ st: SectionStatus, what: String) -> Mid {
        if st.notSetUp { return .note(title: "Not connected yet", sub: "Open Glance to add the hub") }
        switch st.downReason {
        case "starting"?: return .note(title: "The hub is starting", sub: "Back in a moment")
        case "not_configured"?: return .note(title: "No \(what) set up", sub: "The hub has no source for it")
        case .some: return .note(title: "No \(what) right now", sub: "The hub could not read it")
        case nil: break
        }
        if st.neverReached { return .note(title: "Hub out of reach", sub: "Is Tailscale on?") }
        return .note(title: "Waiting for the hub", sub: nil)
    }

    static func week(after: TodaySection.After?, now: Date, tz: TimeZone, withEvent: Bool) -> Week? {
        guard let after, let start = after.start else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: start)).day ?? 0
        let left = withEvent ? "Then: \(after.title ?? "an event")" : "Today"
        return Week(emptyDays: max(1, min(7, days)), hasEnd: true, leftLabel: left,
                    rightLabel: Wording.when(start, now: now, timeZone: tz))
    }
}

/// Wraps a URL for a widget tap (see `LeftyLink` in the look layer; kept here so the logic has no SwiftUI).
enum LeftyLinkTarget {
    static func wrap(_ target: URL?) -> URL? {
        guard let target else { return nil }
        var c = URLComponents()
        c.scheme = "lefty"
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "to", value: target.absoluteString)]
        return c.url
    }

    static func target(of url: URL) -> URL? {
        guard url.scheme == "lefty", url.host == "open",
              let to = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "to" })?.value
        else { return nil }
        return URL(string: to)
    }

    static let app = URL(string: "lefty://app")!
}
