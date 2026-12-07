import Foundation

// One model per widget: what the hub reported for it, how fresh that is, and the moment it is drawn for.
// No colors, no fonts, no layout: a look turns a model into a picture.

struct TodayModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var weather: Weather?
    var weatherStatus: SectionStatus
    var event: TodaySection.Event?
    var after: TodaySection.After?
    var todayStatus: SectionStatus
    var needs: NeedsYou?
    var needsStatus: SectionStatus

    var phase: TodayPhase { TodayLogic.phase(event: event, now: now) }
    /// The event, while there is something to say about it (not ended).
    var liveEvent: TodaySection.Event? { phase == .clear ? nil : event }
    var warmth: Double { TodayLogic.warmth(event: event, now: now) }
    var dayLine: TodayLogic.DayLine { TodayLogic.dayLine(event: event, now: now, timeZone: timeZone) }
    /// Weather fit to show as current.
    var freshWeather: Weather? { weatherStatus.isStale ? nil : weather }
    /// The later event, unless it has started too.
    var liveAfter: TodaySection.After? {
        guard let a = after, let s = a.start, s > now else { return nil }
        return a
    }
}

struct ScenesModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var scenes: Scenes?
    var status: SectionStatus
    /// A button press that did not work, said for a minute: "hub out of reach".
    var notice: String?

    var activeScene: Scenes.Scene? { scenes.flatMap { s in s.items.first { $0.id == s.active } } }
}

struct TVModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var tv: TV?
    var status: SectionStatus
    var notice: String?

    enum Power: Equatable, Sendable { case on, off, unknown }
    var power: Power {
        switch tv?.power?.lowercased() {
        case "on": return .on
        case "off": return .off
        default: return .unknown
        }
    }
}

struct ReadingModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var reading: Reading?
    var status: SectionStatus
}

extension Snapshot {
    /// How long a failed press is said on the widget.
    static let noticeFor: TimeInterval = 60

    private func status(_ section: String, _ head: SectionHead?, _ configured: Bool, _ now: Date) -> SectionStatus {
        SectionStatus.make(section: section, head: head, snapshot: self, configured: configured, now: now)
    }

    /// `realNow` is the phone's clock (a press is timed by it); `now` is the clock the widget draws by.
    private func notice(_ section: String, realNow: Date?) -> String? {
        guard let a = action, a.section == section, let e = a.error, let realNow else { return nil }
        let age = realNow.timeIntervalSince(a.at)
        return age >= 0 && age < Self.noticeFor ? e : nil
    }

    func todayModel(now: Date, configured: Bool = true) -> TodayModel {
        TodayModel(now: now, timeZone: timeZone,
                   weather: state.weather, weatherStatus: status("weather", state.weather?.head, configured, now),
                   event: state.today?.event, after: state.today?.after,
                   todayStatus: status("today", state.today?.head, configured, now),
                   needs: state.needsYou, needsStatus: status("needs_you", state.needsYou?.head, configured, now))
    }

    func scenesModel(now: Date, realNow: Date? = nil, configured: Bool = true) -> ScenesModel {
        ScenesModel(now: now, timeZone: timeZone, scenes: state.scenes,
                    status: status("scenes", state.scenes?.head, configured, now), notice: notice("scenes", realNow: realNow))
    }

    func tvModel(now: Date, realNow: Date? = nil, configured: Bool = true) -> TVModel {
        TVModel(now: now, timeZone: timeZone, tv: state.tv,
                status: status("tv", state.tv?.head, configured, now), notice: notice("tv", realNow: realNow))
    }

    func readingModel(now: Date, configured: Bool = true) -> ReadingModel {
        ReadingModel(now: now, timeZone: timeZone, reading: state.reading,
                     status: status("reading", state.reading?.head, configured, now))
    }

    func outModel(now: Date, configured: Bool = true) -> OutModel {
        OutModel(now: now, timeZone: timeZone, out: state.out, status: status("out", state.out?.head, configured, now))
    }

    func expiringModel(now: Date, configured: Bool = true) -> ExpiringModel {
        ExpiringModel(now: now, timeZone: timeZone, expiring: state.expiring,
                      status: status("expiring", state.expiring?.head, configured, now))
    }

    func daisyModel(now: Date, shelf: PhotoShelf, configured: Bool = true) -> DaisyModel {
        let ids = Set((state.daisy?.items ?? []).map(\.id))
        return DaisyModel(now: now, timeZone: timeZone, daisy: state.daisy,
                          status: status("daisy", state.daisy?.head, configured, now),
                          shelf: shelf, cached: Set(ids.filter(shelf.has)))
    }
}
