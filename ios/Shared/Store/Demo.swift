import Foundation

/// Demo mode: invented data, no hub. The app copies the bundled `Fixtures/default.json` and the placeholder photos
/// into the App Group (the widget extension has no fixtures of its own); `HubSync` then answers from that copy
/// instead of the network. The clock draws the moment the demo was made (a Thursday at 2:10 PM) and moves forward
/// from there until the next refresh puts it back. Buttons change only the demo copy, the way the hub's mock mode does.
enum Demo {
    static let fixture = "default"

    static func dir(_ root: URL) -> URL { root.appendingPathComponent("demo", isDirectory: true) }
    static func stateURL(_ root: URL) -> URL { dir(root).appendingPathComponent("state.json") }

    /// App only (it has the fixtures): copy the demo state and the photos into the App Group. False when the
    /// fixture is missing from the bundle.
    @discardableResult
    static func install(root: URL = AppGroup.container, bundle: Bundle = .main) -> Bool {
        let fixtures = (bundle.resourceURL ?? bundle.bundleURL).appendingPathComponent("Fixtures", isDirectory: true)
        guard let data = try? Data(contentsOf: fixtures.appendingPathComponent(fixture + ".json")) else { return false }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir(root), withIntermediateDirectories: true)
        guard (try? data.write(to: stateURL(root), options: .atomic)) != nil else { return false }
        let photos = root.appendingPathComponent("daisy", isDirectory: true)
        try? fm.createDirectory(at: photos, withIntermediateDirectories: true)
        let src = fixtures.appendingPathComponent("daisy", isDirectory: true)
        for f in (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "jpg" {
            let to = photos.appendingPathComponent(f.lastPathComponent)
            try? fm.removeItem(at: to)
            try? fm.copyItem(at: f, to: to)
        }
        return true
    }

    static func remove(root: URL = AppGroup.container) {
        try? FileManager.default.removeItem(at: dir(root))
    }

    /// The demo state, shaped like the hub's `GET /v1/state`.
    static func state(root: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: stateURL(root)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// A button press on the demo copy, answered the way the hub answers one (docs/API.md): `ok`, maybe `error`,
    /// and the section it changed. `path` is the hub path the button would POST, e.g. `v1/tv/mute`.
    static func act(_ path: String, root: URL) -> [String: Any] {
        guard var st = state(root: root) else { return ["ok": false, "error": "unreachable"] }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return ["ok": false, "error": "unknown"] }
        var answer: [String: Any] = ["ok": true]
        switch parts[1] {
        case "scenes", "lights":
            var sc = st["scenes"] as? [String: Any] ?? [:]
            if parts[1] == "scenes" {
                sc["active"] = parts[2].removingPercentEncoding ?? parts[2]
                sc["lights_on"] = true
            } else {
                let on = parts[2] == "on"
                sc["lights_on"] = on
                if !on { sc["active"] = NSNull() }
            }
            st["scenes"] = sc
            answer["scenes"] = sc
        case "tv":
            var tv = st["tv"] as? [String: Any] ?? [:]
            let on = tv["power"] as? String == "on"
            let key = parts[2]
            switch key {
            case "power_off":
                tv["power"] = "off"; tv["app"] = NSNull(); tv["title"] = NSNull(); tv["playing"] = NSNull()
            case "power_on":
                if !on { tv["power"] = "on"; tv["app"] = "Home"; tv["playing"] = false }
            case _ where !on:
                answer = ["ok": false, "error": "tv_off"]
            case "mute":
                if let m = tv["muted"] as? Bool { tv["muted"] = !m }
            case "play_pause":
                if let p = tv["playing"] as? Bool { tv["playing"] = !p }
            case "vol_up", "vol_down":
                if let v = tv["volume"] as? Int { tv["volume"] = max(0, min(100, v + (key == "vol_up" ? 1 : -1))) }
                if key == "vol_up", tv["muted"] is Bool { tv["muted"] = false }
            default:
                return ["ok": false, "error": "unknown"]
            }
            st["tv"] = tv
            answer["tv"] = tv
        default:
            return ["ok": false, "error": "unknown"]
        }
        if let d = try? JSONSerialization.data(withJSONObject: st) { try? d.write(to: stateURL(root), options: .atomic) }
        return answer
    }
}
