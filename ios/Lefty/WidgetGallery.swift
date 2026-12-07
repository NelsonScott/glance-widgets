import SwiftUI

// The QA surface: every widget, in every state the hub can be in, at exact widget sizes. On screen for a look on
// the phone; as PNG files for the review sheets (ios/qa). It draws the same views the widgets draw, from the
// repo's fixtures, each at the fixture's own clock. Buttons are pictures here: nothing is sent to the hub.

/// One state to draw.
struct GalleryCase: Identifiable {
    let id: String
    var title: String
    var snapshot: Snapshot
    var now: Date
    var realNow: Date?
    var configured = true
    /// Drawn as on a locked phone.
    var locked = false
    /// Drawn as in the system's tinted mode (opacity only).
    var flat = false
    /// Drawn with the Bold Text accessibility setting on (heavier type, wider lines).
    var bold = false
    var kinds: [WidgetKind] = WidgetKind.allCases
    /// Daisy's photos: the bundled fixtures, maybe with some taken away.
    var photos: PhotoShelf = .fixtures()
}

enum GallerySize: String, CaseIterable, Identifiable {
    /// my iPhone 16 with Display Zoom on (320 x 693 pt), measured from screenshots: see ios/README.md.
    case his
    /// A stock iPhone 16 (393 x 852 pt): the size the looks were drawn at.
    case ref

    var id: String { rawValue }

    var name: String {
        switch self {
        case .his: return "Zoomed"
        case .ref: return "Standard"
        }
    }

    func size(_ kind: WidgetKind) -> CGSize {
        switch (self, kind) {
        case (.ref, _): return kind.reference
        case (.his, .today): return CGSize(width: 860.0 / 3, height: 300)
        case (.his, .scenes), (.his, .tv), (.his, .out): return CGSize(width: 860.0 / 3, height: 412.0 / 3)
        case (.his, .reading), (.his, .daisy), (.his, .expiring): return CGSize(width: 412.0 / 3, height: 412.0 / 3)
        }
    }

    /// The system's widget corner, about 24 pt at the standard size.
    func corner(_ kind: WidgetKind) -> CGFloat { 24 * size(kind).height / kind.reference.height }

    @MainActor static var ofThisPhone: GallerySize { UIScreen.main.bounds.width < 350 ? .his : .ref }
}

enum GalleryCases {
    static func fixtureNames() -> [String] {
        (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures") ?? [])
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    static func json(_ name: String) -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
              let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func snapshot(_ docs: [[String: Any]]) -> (Snapshot, Date)? {
        var file = StateFile()
        var clock: Date?
        for doc in docs {
            let gen = (doc["generated_at"] as? String).flatMap(HubDate.parse) ?? Date()
            file.merge(response: doc, receivedAt: gen, isFullState: true)
            clock = gen
        }
        return clock.map { (file.snapshot, $0) }
    }

    /// A fixture moved in time: the hub answering at `now`, with every value a minute old.
    private static func retimed(_ doc: [String: Any], to now: Date) -> [String: Any] {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = (doc["tz"] as? String).flatMap(TimeZone.init(identifier:)) ?? .current
        var out = doc
        out["generated_at"] = f.string(from: now)
        for name in HubState.sectionNames {
            if var s = out[name] as? [String: Any], s["as_of"] != nil {
                s["as_of"] = f.string(from: now.addingTimeInterval(-60))
                out[name] = s
            }
        }
        return out
    }

    /// A fixture drawn later than it was made, its values as old as that makes them.
    private static func aged(_ doc: [String: Any], to now: Date) -> [String: Any] {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = (doc["tz"] as? String).flatMap(TimeZone.init(identifier:)) ?? .current
        var out = doc
        out["generated_at"] = f.string(from: now)
        return out
    }

    /// Clock cases for the newer widgets: a fixture at another moment, fresh (`retimed`) or old (`aged`).
    private static func moments(_ kind: WidgetKind, _ fixture: String, _ list: [(id: String, title: String, at: String, old: Bool)])
        -> [GalleryCase] {
        guard let doc = json(fixture) else { return [] }
        return list.compactMap { m in
            guard let at = HubDate.parse(m.at), let (s, now) = snapshot([m.old ? aged(doc, to: at) : retimed(doc, to: at)]) else { return nil }
            return GalleryCase(id: m.id, title: m.title, snapshot: s, now: now, kinds: [kind])
        }
    }

    static func all() -> [GalleryCase] {
        var cases: [GalleryCase] = []
        for name in fixtureNames() {
            guard let doc = json(name), let (snap, now) = snapshot([doc]) else { continue }
            cases.append(GalleryCase(id: name, title: name.replacingOccurrences(of: "_", with: " "), snapshot: snap, now: now))
        }

        // The hours before leaving, on the leave_soon fixture: the countdown, the day line and the field's warmth.
        if let doc = json("leave_soon"), let (base, _) = snapshot([doc]), let e = base.state.today?.event,
           let leave = e.leaveBy, let start = e.start {
            var moments: [(String, String, Date)] = []
            for m in [120, 60, 45, 30, 20, 15, 10, 5, 1] {
                moments.append((String(format: "clock_a_leave_minus_%03d", m), "\(m) min before leaving", leave.addingTimeInterval(TimeInterval(-m * 60))))
            }
            moments.append(("clock_b_leave_plus_004", "4 min after leave-by", leave.addingTimeInterval(4 * 60)))
            moments.append(("clock_c_underway", "20 min into the event", start.addingTimeInterval(20 * 60)))
            if let end = TodayLogic.end(of: e) {
                moments.append(("clock_d_ended", "5 min after it ended", end.addingTimeInterval(5 * 60)))
            }
            for (id, title, at) in moments {
                if let (s, now) = snapshot([retimed(doc, to: at)]) {
                    cases.append(GalleryCase(id: id, title: title, snapshot: s, now: now, kinds: [.today]))
                }
            }
        }

        // Out this week: rows roll off at each start, and the day words move at midnight.
        cases += moments(.out, "out_tonight", [
            ("clock_out_a_tonight_started", "out tonight: 1 min after the first started", "2026-12-03T19:31:00-05:00", false),
            ("clock_out_b_next_midnight", "out tonight: just after midnight", "2026-12-04T00:01:00-05:00", false),
        ])
        cases += moments(.out, "default", [
            ("clock_out_c_today_and_tonight", "default: Saturday morning", "2026-12-05T08:00:00-05:00", false),
            ("clock_out_d_last_one", "default: one left", "2026-12-08T19:00:00-05:00", false),
            ("clock_out_e_all_passed", "default: all passed", "2026-12-08T19:31:00-05:00", false),
        ])
        // Use it or lose it across midnight, and an old list (days left worked out again, the passed one skipped).
        cases += moments(.expiring, "expiring_due", [
            ("clock_exp_a_last_day", "expiring due: the next day, last day", "2026-12-04T00:01:00-05:00", false),
            ("clock_exp_b_passed", "expiring due: two days on, first one passed", "2026-12-05T00:01:00-05:00", false),
            ("clock_exp_c_old", "expiring due: list 2 days old", "2026-12-05T09:00:00-05:00", true),
        ])
        // Daisy through the day: each slot's photo.
        cases += moments(.daisy, "default", [
            ("clock_daisy_a_1730", "daisy at 5:30 PM", "2026-12-03T17:30:00-05:00", false),
            ("clock_daisy_b_2130", "daisy at 9:30 PM", "2026-12-03T21:30:00-05:00", false),
            ("clock_daisy_c_next_0730", "daisy the next day 7:30 AM", "2026-12-04T07:30:00-05:00", false),
        ])
        // The photo for now is not fetched yet: the one before it is drawn.
        if let doc = json("default"), let (s, now) = snapshot([doc]) {
            var shelf = PhotoShelf.fixtures()
            shelf.hidden = ["fixb"]
            cases.append(GalleryCase(id: "x_daisy_not_fetched", title: "daisy: this slot's photo not fetched yet",
                                     snapshot: s, now: now, kinds: [.daisy], photos: shelf))
        }

        // The hub answers, but every source is down, after a good answer earlier: last good values, with their age.
        if let good = json("leave_soon"), let down = json("all_down"),
           let t = (good["generated_at"] as? String).flatMap(HubDate.parse)?.addingTimeInterval(600),
           let (s, now) = snapshot([good, retimed(down, to: t)]) {
            cases.append(GalleryCase(id: "x_all_down_after_good", title: "all down, after a good answer", snapshot: s, now: now))
        }
        // No server address or token yet.
        cases.append(GalleryCase(id: "x_not_set_up", title: "not set up", snapshot: Snapshot(), now: Date(), configured: false))
        // Set up, but the hub has never answered.
        var never = Snapshot()
        never.attemptAt = Date()
        never.attemptError = "hub out of reach"
        cases.append(GalleryCase(id: "x_out_of_reach", title: "hub never reached", snapshot: never, now: Date()))
        // A button press that did not work, said for a minute.
        for (id, section, error, fixture) in [("x_press_failed_scenes", "scenes", "hub out of reach", "default"),
                                              ("x_press_failed_tv", "tv", "timeout", "tv_playing"),
                                              ("x_press_tv_off", "tv", "tv_off", "tv_off")] {
            if let doc = json(fixture), let (s0, now) = snapshot([doc]) {
                var s = s0
                s.action = .init(section: section, at: now.addingTimeInterval(-5), error: error)
                cases.append(GalleryCase(id: id, title: "press failed: \(error)", snapshot: s, now: now, realNow: now,
                                         kinds: [section == "tv" ? .tv : .scenes]))
            }
        }
        // A locked phone, and the system's tinted mode.
        for name in ["leave_soon", "needs_you", "tv_playing", "expiring_due", "out_tonight"] {
            if let doc = json(name), let (s, now) = snapshot([doc]) {
                cases.append(GalleryCase(id: "y_locked_" + name, title: "locked: " + name.replacingOccurrences(of: "_", with: " "),
                                         snapshot: s, now: now, locked: true))
            }
        }
        for name in ["leave_soon", "needs_you", "lights_on_no_scene", "tv_off", "reading_no_percent", "expiring_due", "out_tonight"] {
            if let doc = json(name), let (s, now) = snapshot([doc]) {
                cases.append(GalleryCase(id: "z_tinted_" + name, title: "tinted: " + name.replacingOccurrences(of: "_", with: " "),
                                         snapshot: s, now: now, flat: true))
            }
        }
        // Bold Text on: the widest the type gets on my phone.
        for name in ["default", "five_stewards"] {
            if let doc = json(name), let (s, now) = snapshot([doc]) {
                cases.append(GalleryCase(id: "w_bold_" + name, title: "bold text: " + name.replacingOccurrences(of: "_", with: " "),
                                         snapshot: s, now: now, bold: true, kinds: [.today]))
            }
        }
        return cases
    }
}

/// One widget of one case, at an exact size, as the system would frame it.
struct GalleryWidget: View {
    let item: GalleryCase
    let kind: WidgetKind
    let size: GallerySize
    var look: Look = .vivid

    var body: some View {
        let s = size.size(kind)
        LeftyWidgetContent(kind: kind, look: look, snapshot: item.snapshot, now: item.now, realNow: item.realNow,
                           configured: item.configured, size: s, photos: item.photos)
            .frame(width: s.width, height: s.height)
            .background(item.flat ? Color(hex: 0x23262D) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: size.corner(kind), style: .continuous))
            .environment(\.vividInteractive, false)
            .environment(\.vividFlat, item.flat)
            .redacted(reason: item.locked ? .privacy : [])
            .environment(\.colorScheme, .light)
            .transformEnvironment(\.legibilityWeight) { if item.bold { $0 = .bold } }
            .dynamicTypeSize(.large)
    }
}

struct WidgetGallery: View {
    @EnvironmentObject private var model: AppModel
    @State private var size: GallerySize = .ofThisPhone
    @State private var cases: [GalleryCase] = []

    /// The board's wallpaper, so the colors are judged against what is behind them.
    static let wallpaper = LinearGradient(stops: [
        .init(color: Color(hex: 0x7D95A1), location: 0), .init(color: Color(hex: 0xDCC6B0), location: 0.28),
        .init(color: Color(hex: 0xE3202F), location: 0.48), .init(color: Color(hex: 0x0D2046), location: 0.73),
        .init(color: Color(hex: 0x0A1A3A), location: 1),
    ], startPoint: .top, endPoint: .bottom)

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 28) {
                if model.configured {
                    block(GalleryCase(id: "live", title: "what the hub says now", snapshot: model.snapshot,
                                      now: model.clock.appTime(Date()), realNow: Date()))
                }
                ForEach(cases) { block($0) }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .background(Self.wallpaper.ignoresSafeArea())
        .navigationTitle("Gallery")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Picker("Size", selection: $size) {
                ForEach(GallerySize.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .task { if cases.isEmpty { cases = GalleryCases.all() } }
        .overlay(alignment: .bottom) {
            if let e = model.exported {
                Text(e).font(.footnote).padding(8).background(.thinMaterial, in: Capsule()).padding()
                    .accessibilityIdentifier("exported")
            }
        }
    }

    private func block(_ item: GalleryCase) -> some View {
        VStack(spacing: 12) {
            Text(item.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.black.opacity(0.35), in: Capsule())
            ForEach(item.kinds) { kind in
                GalleryWidget(item: item, kind: kind, size: size)
                    .frame(maxWidth: .infinity, alignment: kind.reference == WidgetRef.small ? .leading : .center)
                    .padding(.leading, kind.reference == WidgetRef.small ? 17 : 0)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Writes every case as PNG files (3x, transparent corners) to Documents/gallery, with an index. Run by
/// `LEFTY_GALLERY=1` at launch; `ios/scripts/ios-sim.sh gallery` fetches the files.
@MainActor
enum GalleryExport {
    static func run() async -> String {
        let fm = FileManager.default
        let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("gallery")
        try? fm.removeItem(at: dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var index: [[String: Any]] = []
        var failed = 0
        for item in GalleryCases.all() {
            for kind in item.kinds {
                for size in GallerySize.allCases {
                    let name = "\(kind.rawValue)__\(item.id)__\(size.rawValue).png"
                    let renderer = ImageRenderer(content: GalleryWidget(item: item, kind: kind, size: size))
                    renderer.scale = 3
                    renderer.isOpaque = false
                    if let data = renderer.uiImage?.pngData(), (try? data.write(to: dir.appendingPathComponent(name))) != nil {
                        let s = size.size(kind)
                        index.append(["file": name, "widget": kind.rawValue, "case": item.id, "title": item.title,
                                      "size": size.rawValue, "w": s.width, "h": s.height])
                    } else {
                        failed += 1
                    }
                    await Task.yield()
                }
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: index, options: [.prettyPrinted, .sortedKeys])) ?? Data()
        try? data.write(to: dir.appendingPathComponent("index.json"))
        let line = "gallery: \(index.count) pictures" + (failed > 0 ? ", \(failed) failed" : "")
        try? Data(line.utf8).write(to: dir.appendingPathComponent("done.txt"))
        return line
    }
}
