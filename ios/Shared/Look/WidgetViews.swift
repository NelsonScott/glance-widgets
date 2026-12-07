import SwiftUI
import WidgetKit

/// The widgets, in the widget picker's order.
enum WidgetKind: String, CaseIterable, Sendable, Identifiable {
    case today, scenes, tv, reading, out, daisy, expiring

    var id: String { rawValue }

    /// The name in the widget picker.
    var title: String {
        switch self {
        case .today: return "Today"
        case .scenes: return "Home scenes"
        case .tv: return "TV"
        case .reading: return "Reading"
        case .out: return "Out this week"
        case .daisy: return "Photo"
        case .expiring: return "Use it or lose it"
        }
    }

    var blurb: String {
        switch self {
        case .today: return "When to leave, your day, and what needs you."
        case .scenes: return "The light that is on, your scenes, all on, all off."
        case .tv: return "What is on, volume, play or pause, power."
        case .reading: return "The book you are in. Tap to open it."
        case .out: return "Your picks for the next few days. Tap one to open it."
        case .daisy: return "A photo that changes through the day."
        case .expiring: return "The credit or trial that runs out next."
        }
    }

    /// The hub sections this widget draws from.
    var sections: [String] {
        switch self {
        case .today: return ["today", "needs_you", "weather"]
        case .scenes: return ["scenes"]
        case .tv: return ["tv"]
        case .reading: return ["reading"]
        case .out: return ["out"]
        case .daisy: return ["daisy"]
        case .expiring: return ["expiring"]
        }
    }

    /// The size the looks were drawn at.
    var reference: CGSize {
        switch self {
        case .today: return WidgetRef.large
        case .scenes, .tv, .out: return WidgetRef.medium
        case .reading, .daisy, .expiring: return WidgetRef.small
        }
    }
}

/// One widget, drawn in one look from a snapshot at one moment. This is the only place that knows which view
/// belongs to which look: the widget extension and the app's gallery both draw through it.
struct LeftyWidgetContent: View {
    let kind: WidgetKind
    let look: Look
    let snapshot: Snapshot
    /// The clock the widget draws by.
    let now: Date
    /// The phone's clock, for how long ago a button was pressed.
    var realNow: Date?
    var configured = true
    let size: CGSize
    /// Where Daisy's photos are read from: the App Group cache, or the bundled fixtures in the gallery.
    var photos: PhotoShelf = .appGroup

    var body: some View {
        switch (kind, look) {
        case (.today, .vivid):
            VividTodayView(model: snapshot.todayModel(now: now, configured: configured), size: size)
        case (.scenes, .vivid):
            VividScenesView(model: snapshot.scenesModel(now: now, realNow: realNow, configured: configured), size: size)
        case (.tv, .vivid):
            VividTVView(model: snapshot.tvModel(now: now, realNow: realNow, configured: configured), size: size)
        case (.reading, .vivid):
            VividReadingView(model: snapshot.readingModel(now: now, configured: configured), size: size)
        case (.out, .vivid):
            VividOutView(model: snapshot.outModel(now: now, configured: configured), size: size)
        case (.daisy, .vivid):
            VividDaisyView(model: snapshot.daisyModel(now: now, shelf: photos, configured: configured), size: size)
        case (.expiring, .vivid):
            VividExpiringView(model: snapshot.expiringModel(now: now, configured: configured), size: size)
        }
    }

    /// What a tap on the widget as a whole opens (its buttons and bands have their own targets).
    var tapURL: URL {
        switch kind {
        case .reading: return LeftyLinkTarget.wrap(snapshot.state.reading?.openURL) ?? LeftyLinkTarget.app
        // The viewer at the photo drawn now (each timeline entry draws its own); no photo: the app.
        case .daisy: return snapshot.daisyModel(now: now, shelf: photos, configured: configured).tapURL
        default: return LeftyLinkTarget.app
        }
    }
}

/// What sits behind a widget's content (the system removes it in tinted mode and StandBy): the look's own ground,
/// so the rounded corners never show another color.
struct LeftyWidgetGround: View {
    let kind: WidgetKind
    let look: Look
    let snapshot: Snapshot
    let now: Date

    var body: some View {
        switch (kind, look) {
        case (.today, .vivid):
            VividTodayPalette(warmth: snapshot.todayModel(now: now).warmth).base.color
        case (.scenes, .vivid):
            Color(hex: 0x1B1512)
        case (.tv, .vivid):
            Color(hex: 0x07060B)
        case (.reading, .vivid):
            VividReadingView.clothDeep
        case (.out, .vivid):
            VividPalette.Out.deepest.color
        case (.daisy, .vivid):
            VividPalette.Daisy.band.color
        case (.expiring, .vivid):
            VividExpiringView.field(due: snapshot.expiringModel(now: now).shown?.due ?? false)[1].color
        }
    }
}
