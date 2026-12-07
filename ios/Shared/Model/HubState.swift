import Foundation

// The hub contract (docs/API.md, v1), decoded leniently: every field is optional, unknown fields are ignored, and a
// field of the wrong type reads as missing instead of failing the section. Nothing in this file knows about a look:
// colors stay the hub's `#RRGGBB` strings.

/// `ok`, `reason` and `as_of`, carried by every section.
struct SectionHead: Equatable, Sendable {
    var ok: Bool
    var reason: String?
    var asOf: Date?
}

struct HubState: Decodable, Equatable, Sendable {
    var v: Int?
    var generatedAt: Date?
    var tz: String?
    var weather: Weather?
    var today: TodaySection?
    var needsYou: NeedsYou?
    var scenes: Scenes?
    var tv: TV?
    var reading: Reading?
    var out: OutSection?
    var expiring: Expiring?
    var daisy: Daisy?

    static let sectionNames = ["weather", "today", "needs_you", "scenes", "tv", "reading", "out", "expiring", "daisy"]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        v = c.int("v")
        generatedAt = c.date("generated_at")
        tz = c.val("tz")
        weather = c.val("weather")
        today = c.val("today")
        needsYou = c.val("needs_you")
        scenes = c.val("scenes")
        tv = c.val("tv")
        reading = c.val("reading")
        out = c.val("out")
        expiring = c.val("expiring")
        daisy = c.val("daisy")
    }

    /// The head of a section by its contract name.
    func head(_ section: String) -> SectionHead? {
        switch section {
        case "weather": return weather?.head
        case "today": return today?.head
        case "needs_you": return needsYou?.head
        case "scenes": return scenes?.head
        case "tv": return tv?.head
        case "reading": return reading?.head
        case "out": return out?.head
        case "expiring": return expiring?.head
        case "daisy": return daisy?.head
        default: return nil
        }
    }

    static func decode(_ data: Data) -> HubState? { try? JSONDecoder().decode(HubState.self, from: data) }
}

struct Weather: Decodable, Equatable, Sendable {
    var head: SectionHead
    var place: String?
    var tempF: Int?
    var condition: String?
    var highF: Int?
    var lowF: Int?
    /// The feed's own words ("Overcast"), when it has them.
    var desc: String?
    var feelsF: Int?
    var precipPct: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        place = c.text("place")
        tempF = c.int("temp_f")
        condition = c.text("condition")
        highF = c.int("high_f")
        lowF = c.int("low_f")
        desc = c.text("desc")
        feelsF = c.int("feels_f")
        precipPct = c.int("precip_pct")
    }
}

struct TodaySection: Decodable, Equatable, Sendable {
    var head: SectionHead
    var event: Event?
    var after: After?

    struct Event: Decodable, Equatable, Sendable {
        var id: String?
        var title: String?
        var start: Date?
        var end: Date?
        var placeName: String?
        var placeArea: String?
        var leaveBy: Date?
        var travel: Travel?
        var mapsURL: URL?
        /// Why there is no leave time although there is a place: "already there", "too far".
        var leaveNote: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            id = c.text("id")
            title = c.text("title")
            start = c.date("start")
            end = c.date("end")
            placeName = c.text("place_name")
            placeArea = c.text("place_area")
            leaveBy = c.date("leave_by")
            travel = c.val("travel")
            mapsURL = c.url("maps_url")
            leaveNote = c.text("leave_note")
        }
    }

    struct Travel: Decodable, Equatable, Sendable {
        var mode: String?
        var minutes: Int?
        var legs: [Leg]
        /// The route as one line of text, as the hub says it.
        var detail: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            mode = c.text("mode")
            minutes = c.int("minutes")
            legs = c.list("legs")
            detail = c.text("detail")
        }
    }

    struct Leg: Decodable, Equatable, Sendable {
        var kind: String?
        var line: String?
        var color: HexColor?
        /// Where the ride starts. The real hub knows it for the first leg only.
        var from: String?
        /// Where the ride ends. The real hub knows it for the last leg only.
        var to: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            kind = c.text("kind")
            line = c.text("line")
            color = c.hex("color")
            from = c.text("from")
            to = c.text("to")
        }
    }

    struct After: Decodable, Equatable, Sendable {
        var title: String?
        var start: Date?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            title = c.text("title")
            start = c.date("start")
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        event = c.val("event")
        after = c.val("after")
    }
}

struct NeedsYou: Decodable, Equatable, Sendable {
    var head: SectionHead
    var count: Int?
    var items: [Ask]
    var stewardsWorking: Int?
    var url: URL?

    struct Ask: Decodable, Equatable, Sendable {
        var title: String?
        var matter: String?
        var url: URL?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            title = c.text("title")
            matter = c.text("matter")
            url = c.url("url")
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        count = c.int("count")
        items = c.list("items")
        stewardsWorking = c.int("stewards_working")
        url = c.url("url")
    }
}

struct Scenes: Decodable, Equatable, Sendable {
    var head: SectionHead
    var lightsOn: Bool?
    var active: String?
    var items: [Scene]

    struct Scene: Decodable, Equatable, Sendable, Identifiable {
        var id: String
        var name: String?
        /// `solid` (one color), `dim` (lights mostly off), `effect` (animated).
        var kind: String?
        var color: HexColor?
        var effectColors: [HexColor]
        /// False when Home Assistant cannot run the scene right now. Missing means available.
        var available: Bool

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            // A scene without an id cannot be run: it fails here and is dropped from the list.
            id = try c.decode(String.self, forKey: "id")
            name = c.text("name")
            kind = c.text("kind")
            color = c.hex("color")
            effectColors = (c.val("effect_colors", [String].self) ?? []).compactMap(HexColor.init)
            available = c.val("available") ?? true
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        lightsOn = c.val("lights_on")
        active = c.text("active")
        items = c.list("items")
    }
}

struct TV: Decodable, Equatable, Sendable {
    var head: SectionHead
    var name: String?
    /// `on`, `off` or `unknown`.
    var power: String?
    var app: String?
    var title: String?
    var playing: Bool?
    var volume: Int?
    var muted: Bool?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        name = c.text("name")
        power = c.text("power")
        app = c.text("app")
        title = c.text("title")
        playing = c.val("playing")
        volume = c.int("volume")
        muted = c.val("muted")
    }
}

struct Reading: Decodable, Equatable, Sendable {
    var head: SectionHead
    var source: String?
    var title: String?
    var author: String?
    /// 0 to 100, or nil when the source does not give one.
    var percent: Int?
    var openURL: URL?
    /// How the book was picked: "last_opened" (the one opened most recently) on the real hub.
    var basis: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        source = c.text("source")
        title = c.text("title")
        author = c.text("author")
        percent = c.int("percent").map { min(100, max(0, $0)) }
        openURL = c.url("open_url")
        basis = c.text("basis")
    }
}

/// my Glance picks for the next 7 days (the dashboard's "This week for you" tile), soonest first.
struct OutSection: Decodable, Equatable, Sendable {
    var head: SectionHead
    /// When the picks file was last written by the research run.
    var researchedAt: Date?
    var items: [Pick]

    struct Pick: Decodable, Equatable, Sendable {
        var id: String?
        var title: String?
        var start: Date?
        var venue: String?
        var area: String?
        var why: String?
        var category: String?
        /// Dollars, when known.
        var priceFrom: Int?
        var hot: Bool?
        var url: URL?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            id = c.text("id")
            title = c.text("title")
            start = c.date("start")
            venue = c.text("venue")
            area = c.text("area")
            why = c.text("why")
            category = c.text("category")
            priceFrom = c.int("price_from")
            hot = c.val("hot")
            url = c.url("url")
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        researchedAt = c.date("researched_at")
        items = c.list("items")
    }
}

/// The expiry-watch ledger: credits, trials and renewals with a deadline still to come, soonest first.
struct Expiring: Decodable, Equatable, Sendable {
    var head: SectionHead
    /// How many such entries there are in all (the list carries at most 6).
    var count: Int?
    var dueCount: Int?
    var items: [Item]

    struct Item: Decodable, Equatable, Sendable {
        var id: String?
        var label: String?
        var amount: String?
        /// The last day, `YYYY-MM-DD` in New York.
        var deadline: String?
        /// Whole days from the hub's today to the deadline, 0 on the day.
        var daysLeft: Int?
        /// Inside its nudge window.
        var due: Bool?
        var how: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            id = c.text("id")
            label = c.text("label")
            amount = c.text("amount")
            deadline = c.text("deadline")
            daysLeft = c.int("days_left")
            due = c.val("due")
            how = c.text("how")
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        count = c.int("count")
        dueCount = c.int("due_count")
        items = c.list("items")
    }
}

/// The photo widget's photos for today and tomorrow: each shows from its `from` until the next one's.
struct Daisy: Decodable, Equatable, Sendable {
    var head: SectionHead
    var items: [Photo]

    struct Photo: Decodable, Equatable, Sendable {
        /// The JPEG's content hash: the file name in the photo cache. Only `[a-z0-9]{1,40}` is accepted.
        var id: String
        var from: Date?
        /// The day the photo was taken, `YYYY-MM-DD`, when known.
        var taken: String?
        var url: String?
        /// How to find the original in the phone's own Photos library, when the hub knows. Nil for an old pool
        /// entry; each field inside may be nil too.
        var asset: Asset?

        init(id: String, from: Date? = nil, taken: String? = nil, url: String? = nil, asset: Asset? = nil) {
            self.id = id; self.from = from; self.taken = taken; self.url = url; self.asset = asset
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            // An item without a usable id cannot be fetched or cached: it fails here and is dropped from the list.
            let raw = try c.decode(String.self, forKey: "id")
            guard Daisy.validID(raw) else {
                throw DecodingError.dataCorruptedError(forKey: "id", in: c, debugDescription: "not a photo id")
            }
            id = raw
            from = c.date("from")
            taken = c.text("taken")
            url = c.text("url")
            asset = c.val("asset")
            if asset?.isEmpty == true { asset = nil }
        }
    }

    /// The original in the Photos library (iCloud Photos syncs the Mac's and the phone's; their local identifiers
    /// differ, so the phone matches by these). docs/API.md, `daisy.items[].asset`.
    struct Asset: Decodable, Equatable, Sendable {
        /// The Mac library's id. Not used on the phone; kept for the record.
        var uuid: String?
        /// A `PHCloudIdentifier` string: the phone turns it into its own local identifier.
        var cloudID: String?
        /// When it was taken, to the second.
        var takenAt: Date?
        /// The offset it was taken in ("-04:00" in the hub's string), so the time reads as on the camera.
        var takenAtZone: TimeZone?
        /// The original file name, "IMG_2455.HEIC".
        var filename: String?
        /// The pixel size of the current version, as `PHAsset.pixelWidth` and `pixelHeight`.
        var width: Int?
        var height: Int?

        init(uuid: String? = nil, cloudID: String? = nil, takenAt: Date? = nil, filename: String? = nil,
             width: Int? = nil, height: Int? = nil) {
            self.uuid = uuid; self.cloudID = cloudID; self.takenAt = takenAt; self.filename = filename
            self.width = width; self.height = height
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HubKey.self)
            uuid = c.text("uuid")
            cloudID = c.text("cloud_id")
            takenAt = c.date("taken_at")
            takenAtZone = takenAt == nil ? nil : c.text("taken_at").flatMap(Asset.zone)
            filename = c.text("filename")
            width = c.int("width").flatMap { $0 > 0 ? $0 : nil }
            height = c.int("height").flatMap { $0 > 0 ? $0 : nil }
        }

        /// The offset at the end of an ISO 8601 time: "+hh:mm", "-hh:mm" or "Z".
        static func zone(_ iso: String) -> TimeZone? {
            if iso.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) }
            let tail = iso.suffix(6)
            guard tail.count == 6, let sign = tail.first, sign == "+" || sign == "-",
                  let h = Int(tail.dropFirst().prefix(2)), let m = Int(tail.suffix(2)), tail.dropFirst(3).first == ":"
            else { return nil }
            return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (h * 3600 + m * 60))
        }

        var isEmpty: Bool { cloudID == nil && takenAt == nil && filename == nil && width == nil && height == nil && uuid == nil }
    }

    /// `^[a-z0-9]{1,40}$`: no path tricks in a cache file name.
    static func validID(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 40 && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: HubKey.self)
        head = c.head()
        items = c.list("items")
    }
}

/// A `#RRGGBB` color from the hub, as numbers. What it turns into on screen is the look's business.
struct HexColor: Equatable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    static let white = HexColor(hex: 0xFFFFFF)
    static let black = HexColor(hex: 0x000000)

    init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = UInt32(s, radix: 16) else { return nil }
        r = Double((n >> 16) & 0xFF) / 255
        g = Double((n >> 8) & 0xFF) / 255
        b = Double(n & 0xFF) / 255
    }

    /// WCAG relative luminance, 0 (black) to 1 (white).
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// Contrast ratio against another color (WCAG).
    func contrast(_ o: HexColor) -> Double {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

// MARK: - Lenient decoding

/// String coding keys, so sections read `c.int("temp_f")` without a key enum each.
struct HubKey: CodingKey, ExpressibleByStringLiteral {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
    init(stringLiteral value: String) { stringValue = value }
}

/// ISO 8601 with an offset, with or without fractional seconds.
enum HubDate {
    static func parse(_ s: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: s) { return d }
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return frac.date(from: s)
    }
}

extension KeyedDecodingContainer where Key == HubKey {
    /// The value, or nil when the key is missing, null, or of another type.
    func val<T: Decodable>(_ key: HubKey, _ type: T.Type = T.self) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// A non-empty string.
    func text(_ key: HubKey) -> String? {
        guard let s: String = val(key) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    func int(_ key: HubKey) -> Int? {
        if let i: Int = val(key) { return i }
        if let d: Double = val(key), d.isFinite { return Int(d.rounded()) }
        return nil
    }

    func date(_ key: HubKey) -> Date? { text(key).flatMap(HubDate.parse) }

    func url(_ key: HubKey) -> URL? { text(key).flatMap(URL.init(string:)) }

    func hex(_ key: HubKey) -> HexColor? { text(key).flatMap(HexColor.init) }

    /// A list that drops the elements it cannot read instead of failing as a whole.
    func list<T: Decodable>(_ key: HubKey) -> [T] {
        (val(key, [Lossy<T>].self) ?? []).compactMap(\.value)
    }

    func head() -> SectionHead {
        SectionHead(ok: val("ok") ?? false, reason: text("reason"), asOf: date("as_of"))
    }
}

private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
