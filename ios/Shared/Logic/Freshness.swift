import Foundation

/// How old a section may be before a widget says so. The age is `now - as_of`: the hub's own time for the value.
/// A widget refresh comes every 15 to 40 minutes at best, so these are set past the normal gap; under them the value
/// is shown as current, over them it is shown with "as of 2:09 PM".
enum StaleAfter {
    /// Leave-by moves with the trains and the calendar: the most time-critical section.
    static let today: TimeInterval = 45 * 60
    static let needsYou: TimeInterval = 90 * 60
    static let weather: TimeInterval = 2 * 3600
    /// Lights and the TV change behind the widget's back (Alexa, the remote): "on now" is only claimed this long.
    static let scenes: TimeInterval = 30 * 60
    static let tv: TimeInterval = 30 * 60
    /// A book moves slowly, and the source reports rarely.
    static let reading: TimeInterval = 24 * 3600
    /// Picks are researched twice a week and refreshed every few minutes; a day and a bit covers a missed refresh.
    static let out: TimeInterval = 26 * 3600
    /// The ledger changes when you use something; days left are worked out again from the deadline anyway.
    static let expiring: TimeInterval = 26 * 3600
    /// The photo list covers 48 hours. A photo is not a claim, so an old one carries no age.
    static let daisy: TimeInterval = 26 * 3600

    static func seconds(for section: String) -> TimeInterval {
        switch section {
        case "today": return today
        case "needs_you": return needsYou
        case "weather": return weather
        case "scenes": return scenes
        case "tv": return tv
        case "reading": return reading
        case "out": return out
        case "expiring": return expiring
        case "daisy": return daisy
        default: return 3600
        }
    }
}

/// What a widget knows about one section at one moment.
struct SectionStatus: Equatable, Sendable {
    /// There is a last good value to draw.
    var hasValue: Bool
    /// When that value was true, by the hub.
    var asOf: Date?
    /// The hub said the section is down now (the value shown, if any, is the last good one).
    var downReason: String?
    /// Older than the section's threshold.
    var isStale: Bool
    /// No server address or token on the phone.
    var notSetUp: Bool
    /// The last try to reach the hub failed, and there has never been an answer.
    var neverReached: Bool

    /// The value is shown but should carry its age: old, or the hub says the source is down.
    var showAge: Bool { hasValue && asOf != nil && (isStale || downReason != nil) }

    var notConfiguredSource: Bool { downReason == "not_configured" }

    static func make(section: String, head: SectionHead?, snapshot: Snapshot, configured: Bool, now: Date) -> SectionStatus {
        let asOf = head?.asOf
        let age = asOf.map { now.timeIntervalSince($0) }
        return SectionStatus(
            hasValue: head != nil,
            asOf: asOf,
            downReason: snapshot.down[section],
            isStale: (age ?? 0) > StaleAfter.seconds(for: section),
            notSetUp: !configured,
            neverReached: snapshot.fetchedAt == nil && snapshot.attemptError != nil)
    }
}

/// The clock the widgets draw by. On the phone it is the phone's clock. In a QA run on the simulator
/// (`LeftyConfig.qaClock`) it is the fetched state's `generated_at` plus the time since the fetch, so a fixture draws
/// as it was made and still moves forward.
struct LeftyClock: Equatable, Sendable {
    /// App time minus real time.
    var offset: TimeInterval = 0

    static let real = LeftyClock()

    init(offset: TimeInterval = 0) { self.offset = offset }

    init(config: LeftyConfig, snapshot: Snapshot) {
        offset = 0
        // Demo mode draws the demo's own moment, moving forward from the last refresh.
        if config.isDemo, let gen = snapshot.state.generatedAt, let fetched = snapshot.fetchedAt {
            offset = gen.timeIntervalSince(fetched)
            return
        }
        #if targetEnvironment(simulator)
        if config.qaClock == true, let gen = snapshot.state.generatedAt, let fetched = snapshot.fetchedAt {
            offset = gen.timeIntervalSince(fetched)
        }
        #endif
    }

    func appTime(_ real: Date) -> Date { real.addingTimeInterval(offset) }
    func realTime(_ app: Date) -> Date { app.addingTimeInterval(-offset) }
}
