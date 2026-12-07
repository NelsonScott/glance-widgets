import AppIntents
import SwiftUI
import WidgetKit

@main
struct LeftyWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        ScenesWidget()
        TVWidget()
        ReadingWidget()
        OutWidget()
        DaisyWidget()
        ExpiringWidget()
    }
}

/// Each widget's one option: its look. Auto follows the look chosen in the app.
struct LookOptionIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Look"
    static let description = IntentDescription("Auto follows the look chosen in Glance.")

    @Parameter(title: "Look", default: .auto)
    var look: LookChoice

    init() {}
}

struct LeftyEntry: TimelineEntry {
    /// The phone's clock.
    let date: Date
    let snapshot: Snapshot
    let configured: Bool
    let look: Look
    let clock: LeftyClock
    /// Smart Stack: how much this moment matters (Use it or lose it when something is due; Daisy never much).
    var relevance: TimelineEntryRelevance?

    /// The clock the widget draws by (the same, except in a simulator QA run).
    var now: Date { clock.appTime(date) }
}

/// One provider for all the widgets: the last good state from the App Group, refreshed from the hub, laid out as
/// the moments at which the picture changes with no network (the countdown, the day line, an age note appearing).
struct LeftyProvider: AppIntentTimelineProvider {
    let kind: WidgetKind

    /// How soon WidgetKit is asked to come back. It decides for itself; a visible widget gets about this.
    private var reloadAfter: TimeInterval {
        switch kind {
        case .reading, .expiring, .daisy: return 60 * 60
        case .out: return 30 * 60
        default: return 15 * 60
        }
    }

    /// How far ahead the timeline is laid out. Today's countdown needs every minute, so 2 hours; the newer widgets
    /// change at known moments (a start, a midnight, a photo's slot) and roll on with no network as far as they know.
    private var horizon: TimeInterval {
        switch kind {
        case .out: return 8 * 86400
        case .expiring, .daisy: return 49 * 3600
        default: return 2 * 3600
        }
    }

    private func relevance(_ snapshot: Snapshot, now: Date) -> TimelineEntryRelevance? {
        switch kind {
        case .expiring: return TimelineEntryRelevance(score: snapshot.expiringModel(now: now).relevance)
        case .daisy: return TimelineEntryRelevance(score: DaisyModel.relevance)
        default: return nil
        }
    }

    private func entry(_ snapshot: Snapshot, at date: Date, look: LookChoice, config: LeftyConfig, configured: Bool) -> LeftyEntry {
        let clock = LeftyClock(config: config, snapshot: snapshot)
        return LeftyEntry(date: date, snapshot: snapshot, configured: configured, look: look.resolve(config),
                          clock: clock, relevance: relevance(snapshot, now: clock.appTime(date)))
    }

    private func setup() -> (config: LeftyConfig, configured: Bool) {
        let store = ConfigStore()
        let c = store.load()
        return (c, c.isDemo || (c.baseURL != nil && store.token != nil))
    }

    func placeholder(in context: Context) -> LeftyEntry {
        let s = setup()
        return entry(StateStore(root: AppGroup.container).load(), at: Date(), look: .auto, config: s.config, configured: s.configured)
    }

    func snapshot(for configuration: LookOptionIntent, in context: Context) async -> LeftyEntry {
        let s = setup()
        // The picker shows what is known now. Nothing is made up: with no hub yet, the widget says so.
        let snap = context.isPreview ? StateStore(root: AppGroup.container).load() : await HubSync.shared.refresh()
        return entry(snap, at: Date(), look: configuration.look, config: s.config, configured: s.configured)
    }

    func timeline(for configuration: LookOptionIntent, in context: Context) async -> Timeline<LeftyEntry> {
        let snap = await HubSync.shared.refresh()
        let s = setup()
        let clock = LeftyClock(config: s.config, snapshot: snap)
        let real = Date()
        let now = clock.appTime(real)
        var moments: [Date] = [now]

        if kind == .today {
            moments += TodayLogic.timelineDates(event: snap.state.today?.event, now: now, horizon: horizon)
            // The date in the header turns at midnight.
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = snap.timeZone
            if let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) { moments.append(midnight) }
        }
        switch kind {
        case .out: moments += OutLogic.timelineDates(snap.state.out, now: now, timeZone: snap.timeZone, horizon: horizon)
        case .expiring: moments += ExpiringLogic.timelineDates(now: now, timeZone: snap.timeZone)
        case .daisy: moments += DaisyLogic.timelineDates(snap.state.daisy, now: now, horizon: horizon)
        default: break
        }
        // The moment a value becomes old enough to carry its age.
        for section in kind.sections {
            if let asOf = snap.state.head(section)?.asOf {
                moments.append(asOf.addingTimeInterval(StaleAfter.seconds(for: section) + 1))
            }
        }
        // The moment a "did not work" note goes away.
        if let a = snap.action, a.error != nil, kind.sections.contains(a.section) {
            moments.append(clock.appTime(a.at.addingTimeInterval(Snapshot.noticeFor + 0.5)))
        }

        let dates = Set(moments.filter { $0 >= now && $0 <= now.addingTimeInterval(horizon) }).sorted()
        let entries = dates.map {
            entry(snap, at: clock.realTime($0), look: configuration.look, config: s.config, configured: s.configured)
        }
        return Timeline(entries: entries, policy: .after(real.addingTimeInterval(reloadAfter)))
    }
}

struct LeftyWidgetView: View {
    let kind: WidgetKind
    let entry: LeftyEntry

    var body: some View {
        GeometryReader { g in
            content(g.size)
        }
        .containerBackground(for: .widget) {
            LeftyWidgetGround(kind: kind, look: entry.look, snapshot: entry.snapshot, now: entry.now)
        }
    }

    private func content(_ size: CGSize) -> some View {
        let c = LeftyWidgetContent(kind: kind, look: entry.look, snapshot: entry.snapshot, now: entry.now,
                                   realNow: entry.date, configured: entry.configured, size: size)
        return c.widgetURL(c.tapURL)
    }
}

private func configuration(_ kind: WidgetKind) -> some WidgetConfiguration {
    AppIntentConfiguration(kind: "glance." + kind.rawValue, intent: LookOptionIntent.self,
                           provider: LeftyProvider(kind: kind)) { entry in
        LeftyWidgetView(kind: kind, entry: entry)
    }
    .configurationDisplayName(kind.title)
    .description(kind.blurb)
    // The looks draw edge to edge and keep their own margins.
    .contentMarginsDisabled()
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration { configuration(.today).supportedFamilies([.systemLarge]) }
}

struct ScenesWidget: Widget {
    var body: some WidgetConfiguration { configuration(.scenes).supportedFamilies([.systemMedium]) }
}

struct TVWidget: Widget {
    var body: some WidgetConfiguration { configuration(.tv).supportedFamilies([.systemMedium]) }
}

struct ReadingWidget: Widget {
    var body: some WidgetConfiguration { configuration(.reading).supportedFamilies([.systemSmall]) }
}

struct OutWidget: Widget {
    var body: some WidgetConfiguration { configuration(.out).supportedFamilies([.systemMedium]) }
}

struct DaisyWidget: Widget {
    var body: some WidgetConfiguration { configuration(.daisy).supportedFamilies([.systemSmall]) }
}

struct ExpiringWidget: Widget {
    var body: some WidgetConfiguration { configuration(.expiring).supportedFamilies([.systemSmall]) }
}
