import Foundation

/// The hub's HTTP API (docs/API.md). Short timeouts: a widget refresh gets a few seconds in all.
struct HubClient: Sendable {
    let base: URL
    let token: String?
    /// QA: the fake hub's scenario.
    var scenario: String?

    /// A widget refresh must finish well inside its few seconds; the hub promises `/v1/state` under 1.5 s.
    static let stateTimeout: TimeInterval = 3.5
    /// The hub promises an action's answer within 4 s.
    static let actionTimeout: TimeInterval = 5
    /// One photo for the photo widget (at most 600 x 600, tens of KB).
    static let photoTimeout: TimeInterval = 5

    enum Failure: Error, Equatable {
        case notConfigured
        case unreachable(String)
        case unauthorized
        case http(Int)
        case badAnswer

        /// Short and plain, for the status line and the widgets' quiet notes.
        var text: String {
            switch self {
            case .notConfigured: return "not set up"
            case .unreachable: return "hub out of reach"
            case .unauthorized: return "token refused"
            case .http(let code): return "hub error \(code)"
            case .badAnswer: return "hub answer not understood"
            }
        }
    }

    init?(config: LeftyConfig, token: String?) {
        guard let base = config.baseURL else { return nil }
        self.base = base
        self.token = token
        #if targetEnvironment(simulator)
        self.scenario = config.scenario
        #else
        self.scenario = nil
        #endif
    }

    init(base: URL, token: String?, scenario: String? = nil) {
        self.base = base
        self.token = token
        self.scenario = scenario
    }

    func request(_ path: String, method: String, timeout: TimeInterval) -> URLRequest {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if let scenario { comps.queryItems = [URLQueryItem(name: "scenario", value: scenario)] }
        var r = URLRequest(url: comps.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.httpMethod = method
        if let token, !token.isEmpty { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.waitsForConnectivity = false
        c.timeoutIntervalForResource = 8
        c.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: c)
    }()

    private func send(_ req: URLRequest) async throws -> [String: Any] {
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await Self.session.data(for: req)
        } catch {
            throw Failure.unreachable((error as? URLError).map { "\($0.code.rawValue)" } ?? "error")
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw Failure.unauthorized }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        // An action that failed still answers JSON (`ok: false`, the section as it is): let the caller read it.
        if let obj, (200..<300).contains(code) || obj["ok"] != nil { return obj }
        if !(200..<300).contains(code) { throw Failure.http(code) }
        throw Failure.badAnswer
    }

    /// `GET /v1/state`.
    func state() async throws -> [String: Any] {
        try await send(request("v1/state", method: "GET", timeout: Self.stateTimeout))
    }

    /// `POST <path>` with an empty body. The answer carries `ok`, maybe `error`, and the section it changed.
    func action(_ path: String) async throws -> [String: Any] {
        var r = request(path, method: "POST", timeout: Self.actionTimeout)
        r.httpBody = Data()
        return try await send(r)
    }

    /// `GET /v1/daisy/photo/<id>.jpg`: the JPEG, or nil (not there, not a JPEG, no answer in time).
    func photo(_ id: String) async -> Data? {
        guard Daisy.validID(id) else { return nil }
        var r = request("v1/daisy/photo/\(id).jpg", method: "GET", timeout: Self.photoTimeout)
        r.setValue("image/jpeg", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await Self.session.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              data.count > 3, data.starts(with: [0xFF, 0xD8, 0xFF]) else { return nil }
        return data
    }

    /// `GET /v1/health` (no token needed): is anything there at all?
    func health() async -> Bool {
        (try? await send(request("v1/health", method: "GET", timeout: Self.stateTimeout)))?["ok"] as? Bool == true
    }
}

/// One place that talks to the hub and folds the answer into the store. Four widgets asking at once share one fetch.
actor HubSync {
    static let shared = HubSync()

    private var inFlight: Task<Snapshot, Never>?

    /// A cache this fresh is used as is: four widgets reload together, and a button's answer already carries the
    /// section it changed.
    static let freshFor: TimeInterval = 20

    /// The state to draw: fetched now if the cache is older than `freshFor`, else the cache. Never throws: on
    /// failure the cached state comes back with `attemptError` set.
    func refresh(root: URL = AppGroup.container, force: Bool = false) async -> Snapshot {
        if let t = inFlight { return await t.value }
        let t = Task { await Self.fetch(root: root, force: force) }
        inFlight = t
        let s = await t.value
        inFlight = nil
        return s
    }

    private static func fetch(root: URL, force: Bool) async -> Snapshot {
        let store = StateStore(root: root)
        let configs = ConfigStore(root: root)
        let config = configs.load()
        let cached = store.load()
        let now = Date()
        if config.isDemo {
            // Demo mode: the copy in the App Group stands in for the hub (Demo.swift). Nothing goes on the network.
            if !force, let f = cached.fetchedAt, now.timeIntervalSince(f) < freshFor, cached.attemptError == nil { return cached }
            guard let st = Demo.state(root: root) else { return store.update { $0.noteFailedFetch("demo data missing", at: now) } }
            return store.update { $0.merge(response: st, receivedAt: now, isFullState: true) }
        }
        guard let client = HubClient(config: config, token: configs.token) else { return cached }
        if !force {
            if let f = cached.fetchedAt, now.timeIntervalSince(f) < freshFor, cached.attemptError == nil { return cached }
            if let a = cached.action, a.error == nil, now.timeIntervalSince(a.at) < 5 { return cached }
        }
        do {
            let answer = try await client.state()
            let snap = store.update { $0.merge(response: answer, receivedAt: Date(), isFullState: true) }
            // Daisy's photos: fetched here, the one place that talks to the hub, so a widget only reads files.
            if let daisy = snap.state.daisy {
                await PhotoCache.sync(ids: daisy.items.map(\.id), dir: root.appendingPathComponent("daisy", isDirectory: true),
                                      client: client)
            }
            return snap
        } catch {
            let text = (error as? HubClient.Failure)?.text ?? "hub out of reach"
            return store.update { $0.noteFailedFetch(text, at: Date()) }
        }
    }

    /// Run an action and fold its answer in. Returns the error text, or nil when the hub said ok.
    @discardableResult
    func act(_ path: String, section: String, root: URL = AppGroup.container) async -> String? {
        let store = StateStore(root: root)
        let configs = ConfigStore(root: root)
        if configs.load().isDemo {
            let answer = Demo.act(path, root: root)
            let error = answer["ok"] as? Bool == true ? nil : ((answer["error"] as? String) ?? "did not work")
            store.update {
                $0.merge(response: answer, receivedAt: Date(), isFullState: false)
                $0.noteAction(section: section, error: error, at: Date())
            }
            return error
        }
        guard let client = HubClient(config: configs.load(), token: configs.token) else {
            store.update { $0.noteAction(section: section, error: HubClient.Failure.notConfigured.text, at: Date()) }
            return HubClient.Failure.notConfigured.text
        }
        do {
            let answer = try await client.action(path)
            let ok = answer["ok"] as? Bool == true
            let error = ok ? nil : ((answer["error"] as? String) ?? "did not work")
            store.update {
                $0.merge(response: answer, receivedAt: Date(), isFullState: false)
                $0.noteAction(section: section, error: error, at: Date())
            }
            return error
        } catch {
            let text = (error as? HubClient.Failure)?.text ?? "hub out of reach"
            store.update { $0.noteAction(section: section, error: text, at: Date()) }
            return text
        }
    }
}
