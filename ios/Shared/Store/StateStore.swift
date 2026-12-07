import Foundation

/// The last good state, kept in the App Group so the widgets draw at once and offline.
///
/// The file keeps, per section, the last version the hub reported with `ok: true`, and separately which sections the
/// hub said were down at the last fetch. So a source that goes down keeps showing its last good value (with its age)
/// instead of going blank. Raw JSON is kept as it came, so fields this build does not know survive.
struct StateFile {
    /// `good`: section name to its last `ok: true` JSON. `down`: section name to the reason, as of the last fetch.
    var json: [String: Any] = [:]

    init(json: [String: Any] = [:]) { self.json = json }

    init(data: Data) {
        json = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    var data: Data { (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data("{}".utf8) }

    private var good: [String: Any] {
        get { json["good"] as? [String: Any] ?? [:] }
        set { json["good"] = newValue }
    }

    private var down: [String: String] {
        get { json["down"] as? [String: String] ?? [:] }
        set { json["down"] = newValue }
    }

    /// Fold a hub answer (`GET /v1/state`, or an action's answer carrying the section it changed) into the file.
    /// Returns the names of the sections the answer carried.
    @discardableResult
    mutating func merge(response: [String: Any], receivedAt: Date, isFullState: Bool) -> [String] {
        var g = good, d = down, seen: [String] = []
        for name in HubState.sectionNames {
            guard let section = response[name] as? [String: Any] else { continue }
            seen.append(name)
            if section["ok"] as? Bool == true {
                g[name] = section
                d[name] = nil
            } else {
                d[name] = (section["reason"] as? String) ?? "down"
            }
        }
        good = g
        down = d
        if isFullState {
            if let tz = response["tz"] as? String { json["tz"] = tz }
            if let gen = response["generated_at"] as? String { json["generated_at"] = gen }
            json["fetched_at"] = receivedAt.timeIntervalSince1970
            json["attempt_at"] = receivedAt.timeIntervalSince1970
            json["attempt_error"] = nil
        }
        return seen
    }

    mutating func noteFailedFetch(_ error: String, at: Date) {
        json["attempt_at"] = at.timeIntervalSince1970
        json["attempt_error"] = error
    }

    /// The result of a button press: which section, when, and the error if it failed.
    mutating func noteAction(section: String, error: String?, at: Date) {
        var a: [String: Any] = ["section": section, "at": at.timeIntervalSince1970]
        if let error { a["error"] = error }
        json["action"] = a
    }

    var snapshot: Snapshot {
        var doc: [String: Any] = good
        if let tz = json["tz"] { doc["tz"] = tz }
        if let gen = json["generated_at"] { doc["generated_at"] = gen }
        let state = (try? JSONSerialization.data(withJSONObject: doc)).flatMap(HubState.decode) ?? HubState()
        func time(_ key: String) -> Date? { (json[key] as? Double).map(Date.init(timeIntervalSince1970:)) }
        var action: Snapshot.Action?
        if let a = json["action"] as? [String: Any], let s = a["section"] as? String, let at = a["at"] as? Double {
            action = .init(section: s, at: Date(timeIntervalSince1970: at), error: a["error"] as? String)
        }
        return Snapshot(state: state, down: down, fetchedAt: time("fetched_at"), attemptAt: time("attempt_at"),
                        attemptError: json["attempt_error"] as? String, action: action)
    }
}

/// What the widgets and the app draw from: the last good value of each section plus what is known about now.
struct Snapshot: Equatable, Sendable {
    /// Each section is its last `ok: true` version, or nil when there never was one.
    var state = HubState()
    /// Sections the hub reported down at the last fetch: name to reason.
    var down: [String: String] = [:]
    /// Phone time of the last fetch that got an answer.
    var fetchedAt: Date?
    var attemptAt: Date?
    /// Set when the last attempt failed (hub out of reach, wrong token).
    var attemptError: String?
    var action: Action?

    struct Action: Equatable, Sendable {
        var section: String
        var at: Date
        var error: String?
    }

    var timeZone: TimeZone { state.tz.flatMap(TimeZone.init(identifier:)) ?? .current }

    /// A fixture or a hub answer, as a snapshot with nothing before it (previews, the gallery, tests).
    static func from(stateJSON data: Data, receivedAt: Date) -> Snapshot? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var f = StateFile()
        f.merge(response: obj, receivedAt: receivedAt, isFullState: true)
        return f.snapshot
    }
}

/// Reads and writes `state.json` in a directory (the App Group container; a temp directory in tests).
struct StateStore {
    let root: URL
    private var url: URL { root.appendingPathComponent("state.json") }

    init(root: URL) { self.root = root }

    func loadFile() -> StateFile {
        (try? Data(contentsOf: url)).map(StateFile.init(data:)) ?? StateFile()
    }

    func load() -> Snapshot { loadFile().snapshot }

    func save(_ file: StateFile) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Readable while the phone is locked after the first unlock: widgets refresh in a pocket.
        try? file.data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Read, change, write. The app and the extension both write; the last writer wins, a fetch replaces every section.
    @discardableResult
    func update(_ change: (inout StateFile) -> Void) -> Snapshot {
        var f = loadFile()
        change(&f)
        save(f)
        return f.snapshot
    }

    func clear() { try? FileManager.default.removeItem(at: url) }
}
