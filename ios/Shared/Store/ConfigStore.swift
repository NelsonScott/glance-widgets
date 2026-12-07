import Foundation
import Security

/// Where the app and the widget extension meet: the App Group container.
enum AppGroup {
    /// From Info.plist (`LeftyAppGroup`, filled from Config/App.xcconfig), so the id lives in one place.
    static var id: String? { Bundle.main.object(forInfoDictionaryKey: "LeftyAppGroup") as? String }

    static var container: URL {
        if let id, let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) { return u }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
}

/// Settings shared with the widgets. The token is not in here (see `ConfigStore.token`).
struct LeftyConfig: Codable, Equatable, Sendable {
    /// `http://<PC tailscale name>:8493`, as typed. Empty until set up.
    var server = ""
    /// The look that "Auto" means right now (later: by weekday and Focus). A `Look` raw value.
    var autoLook = "vivid"
    /// Demo mode (`Demo`): invented data from the app's bundle, no hub. Works on a real phone too.
    var demo: Bool?
    /// QA on the simulator only: the fake hub's scenario, sent as `?scenario=`.
    var scenario: String?
    /// QA on the simulator only: the clock is the fetched state's `generated_at`, so a fixture draws as it was made.
    var qaClock: Bool?

    var isDemo: Bool { demo == true }

    var baseURL: URL? {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let u = URL(string: s), u.host != nil else { return nil }
        return u
    }

    /// Why iOS will refuse this address, or nil. Plain HTTP is let through to a Tailscale name (`*.ts.net`) but not
    /// to a 100.x Tailscale address: App Transport Security has no exception for an address range (ios/README.md,
    /// Network).
    var addressProblem: String? {
        guard let host = baseURL?.host else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let n = parts.compactMap { Int($0) }
        guard parts.count == 4, n.count == 4, n[0] == 100, (64...127).contains(n[1]) else { return nil }
        return "iOS blocks plain HTTP to a 100.x address. Use the PC's Tailscale name, the one that ends in .ts.net."
    }
}

struct ConfigStore {
    let root: URL
    /// The Keychain access group, nil for tests.
    let group: String?
    private var url: URL { root.appendingPathComponent("config.json") }
    private var tokenFile: URL { root.appendingPathComponent("qa-token.txt") }

    init(root: URL = AppGroup.container, group: String? = AppGroup.id) {
        self.root = root
        self.group = group
    }

    func load() -> LeftyConfig {
        guard let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(LeftyConfig.self, from: d) else {
            return LeftyConfig()
        }
        return c
    }

    func save(_ c: LeftyConfig) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        try? e.encode(c).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The hub token: the one secret on the phone. In the Keychain, in the App Group's access group so the widget
    /// extension reads the same item, readable after the first unlock (widgets refresh while the phone is locked).
    /// On the simulator only, a build without the group entitlement falls back to a file in the container: the fake
    /// hub's token is not a secret.
    var token: String? {
        if let t = Keychain.read(group: group) { return t }
        #if targetEnvironment(simulator)
        if let t = try? String(contentsOf: tokenFile, encoding: .utf8), !t.isEmpty { return t }
        #endif
        return nil
    }

    /// Returns where the token went: "keychain", "file" (simulator fallback) or nil when it could not be stored.
    @discardableResult
    func setToken(_ value: String?) -> String? {
        let v = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        try? FileManager.default.removeItem(at: tokenFile)
        if Keychain.write(v, group: group) { return "keychain" }
        #if targetEnvironment(simulator)
        if let v, !v.isEmpty, (try? v.write(to: tokenFile, atomically: true, encoding: .utf8)) != nil { return "file" }
        #endif
        return nil
    }
}

enum Keychain {
    static let service = "glance.hub"
    static let account = "hub-token"

    private static func query(group: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func read(group: String?) -> String? {
        var q = query(group: group)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    /// Store, or with nil or empty remove. True when the Keychain now holds exactly this.
    static func write(_ value: String?, group: String?) -> Bool {
        SecItemDelete(query(group: group) as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var q = query(group: group)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
