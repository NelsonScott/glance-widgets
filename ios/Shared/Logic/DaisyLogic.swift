import Foundation

/// Daisy: the photo for the drawn moment. Each item shows from its `from` until the next one's. The item drawn is
/// the last one whose `from` has come; if its file is not in the cache yet, the newest earlier one that is.
struct DaisyModel: Equatable, Sendable {
    var now: Date
    var timeZone: TimeZone
    var daisy: Daisy?
    var status: SectionStatus
    /// Where the files are read from.
    var shelf: PhotoShelf
    /// The ids whose file is there, read when the model is made (a widget reads its few files once per entry).
    var cached: Set<String>

    /// The photo to draw, or nil for the empty state.
    var photo: Daisy.Photo? { DaisyLogic.pick(daisy?.items ?? [], now: now, cached: cached) }

    var photoURL: URL? { photo.flatMap { shelf.url($0.id) } }

    /// "Oct 22" this year, "Oct 2025" another year, nil when the hub does not know.
    var takenLabel: String? { photo.flatMap { DaisyLogic.takenLabel($0.taken, now: now, timeZone: timeZone) } }

    /// The empty state's words, by why there is no photo.
    var missing: (title: String, sub: String?) {
        let st = status
        let title = "No photo yet"
        if st.notSetUp { return (title, "Open Glance to add the hub") }
        if daisy == nil {
            switch st.downReason {
            case "starting"?: return (title, "The hub is starting")
            case "not_configured"?: return (title, "Photos are not set up on the hub")
            case .some: return (title, "The hub could not read them")
            case nil: break
            }
            if st.neverReached { return (title, "Hub out of reach. Is Tailscale on?") }
            return (title, "Waiting for the hub")
        }
        if daisy?.items.isEmpty == true { return (title, "No photos on the hub") }
        return (title, "On its way from the hub")
    }

    /// Smart Stack: a photo is never urgent.
    static let relevance: Float = 10
}

enum DaisyLogic {
    static func pick(_ items: [Daisy.Photo], now: Date, cached: Set<String>) -> Daisy.Photo? {
        items.filter { ($0.from ?? .distantFuture) <= now }
            .enumerated()
            .sorted { ($0.element.from!, $0.offset) > ($1.element.from!, $1.offset) }
            .map(\.element)
            .first { cached.contains($0.id) }
    }

    static func takenLabel(_ taken: String?, now: Date, timeZone tz: TimeZone) -> String? {
        guard let d = ExpiringLogic.day(taken, timeZone: tz) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = cal.component(.year, from: d) == cal.component(.year, from: now) ? "MMM d" : "MMM yyyy"
        return f.string(from: d)
    }

    /// The moments a new photo takes over.
    static func timelineDates(_ daisy: Daisy?, now: Date, horizon: TimeInterval) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        return Array(Set((daisy?.items ?? []).compactMap(\.from).filter { $0 > now && $0 <= end })).sorted()
    }
}
