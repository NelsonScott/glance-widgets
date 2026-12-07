import XCTest

/// The cache: last good value per section, what is down now, and what a failed fetch or press leaves behind.
final class StateStoreTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("lefty-tests-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    func testASectionThatGoesDownKeepsItsLastGoodValue() {
        let store = StateStore(root: root)
        let t0 = at("2026-12-03T14:10:05-05:00")
        store.update { $0.merge(response: Fixtures.json("default"), receivedAt: t0, isFullState: true) }
        let after = store.update { $0.merge(response: Fixtures.json("all_down"), receivedAt: t0.addingTimeInterval(600), isFullState: true) }
        XCTAssertEqual(after.state.today?.event?.title, "Book Club Social", "the last good value is still drawn")
        XCTAssertEqual(Set(after.down.keys), Set(HubState.sectionNames))
        XCTAssertEqual(after.fetchedAt, t0.addingTimeInterval(600))

        let now = at("2026-12-03T14:20:00-05:00")
        let st = SectionStatus.make(section: "today", head: after.state.today?.head, snapshot: after, configured: true, now: now)
        XCTAssertTrue(st.hasValue)
        XCTAssertNotNil(st.downReason)
        XCTAssertTrue(st.showAge, "a down section's value carries its age even when it is not old")

        // Back up: the reason goes away.
        let back = store.update { $0.merge(response: Fixtures.json("default"), receivedAt: t0.addingTimeInterval(900), isFullState: true) }
        XCTAssertTrue(back.down.isEmpty)
    }

    func testAllDownWithNothingBefore() {
        let (snap, now) = Fixtures.snapshot("all_down")
        XCTAssertNil(snap.state.today)
        let st = SectionStatus.make(section: "today", head: nil, snapshot: snap, configured: true, now: now)
        XCTAssertFalse(st.hasValue)
        XCTAssertNotNil(st.downReason)
        XCTAssertFalse(st.showAge)
    }

    func testAnActionAnswerChangesOnlyItsSection() {
        let store = StateStore(root: root)
        let t0 = at("2026-12-03T14:10:05-05:00")
        store.update { $0.merge(response: Fixtures.json("default"), receivedAt: t0, isFullState: true) }
        var scenes = Fixtures.json("default")["scenes"] as! [String: Any]
        scenes["active"] = "cyberpunk"
        let after = store.update {
            $0.merge(response: ["ok": true, "scenes": scenes], receivedAt: t0.addingTimeInterval(30), isFullState: false)
            $0.noteAction(section: "scenes", error: nil, at: t0.addingTimeInterval(30))
        }
        XCTAssertEqual(after.state.scenes?.active, "cyberpunk")
        XCTAssertEqual(after.state.tv?.app, "YouTube")
        XCTAssertEqual(after.fetchedAt, t0, "an action is not a fetch")
        XCTAssertEqual(after.action?.section, "scenes")
        XCTAssertNil(after.action?.error)
    }

    func testAFailedPressIsSaidForAMinute() {
        let store = StateStore(root: root)
        let t0 = at("2026-12-03T14:10:05-05:00")
        store.update { $0.merge(response: Fixtures.json("default"), receivedAt: t0, isFullState: true) }
        let snap = store.update { $0.noteAction(section: "tv", error: "timeout", at: t0) }
        XCTAssertEqual(snap.tvModel(now: t0, realNow: t0.addingTimeInterval(10)).notice, "timeout")
        XCTAssertNil(snap.tvModel(now: t0, realNow: t0.addingTimeInterval(61)).notice)
        XCTAssertNil(snap.scenesModel(now: t0, realNow: t0.addingTimeInterval(10)).notice, "the other widget says nothing")
    }

    func testAFailedFetchKeepsTheCache() {
        let store = StateStore(root: root)
        let t0 = at("2026-12-03T14:10:05-05:00")
        store.update { $0.merge(response: Fixtures.json("default"), receivedAt: t0, isFullState: true) }
        let snap = store.update { $0.noteFailedFetch("hub out of reach", at: t0.addingTimeInterval(1200)) }
        XCTAssertEqual(snap.attemptError, "hub out of reach")
        XCTAssertEqual(snap.fetchedAt, t0)
        XCTAssertEqual(snap.state.reading?.title, "Moby-Dick")
        // Reload from disk: the same.
        XCTAssertEqual(StateStore(root: root).load(), snap)
    }

    func testNeverReached() {
        let store = StateStore(root: root)
        let snap = store.update { $0.noteFailedFetch("hub out of reach", at: Date()) }
        let st = SectionStatus.make(section: "tv", head: nil, snapshot: snap, configured: true, now: Date())
        XCTAssertTrue(st.neverReached)
        XCTAssertFalse(st.hasValue)
    }

    func testStaleThresholds() {
        let (snap, now) = Fixtures.snapshot("stale")
        // Every as_of is 3 h older than the clock: over every threshold but reading's 24 h.
        XCTAssertTrue(snap.todayModel(now: now).todayStatus.isStale)
        XCTAssertTrue(snap.todayModel(now: now).weatherStatus.isStale)
        XCTAssertNil(snap.todayModel(now: now).freshWeather, "old weather is not shown as current")
        XCTAssertTrue(snap.scenesModel(now: now).status.showAge)
        XCTAssertTrue(snap.tvModel(now: now).status.showAge)
        XCTAssertFalse(snap.readingModel(now: now).status.isStale)

        let (fresh, t) = Fixtures.snapshot("default")
        XCTAssertFalse(fresh.todayModel(now: t).todayStatus.isStale)
        XCTAssertTrue(fresh.todayModel(now: t.addingTimeInterval(46 * 60)).todayStatus.isStale, "today: 45 min")
        XCTAssertFalse(fresh.scenesModel(now: t.addingTimeInterval(29 * 60)).status.isStale)
        XCTAssertTrue(fresh.scenesModel(now: t.addingTimeInterval(31 * 60)).status.isStale, "lights: 30 min")
    }

    func testConfigBaseURL() {
        var c = LeftyConfig()
        XCTAssertNil(c.baseURL)
        c.server = " hub.example.ts.net:8493/ "
        XCTAssertEqual(c.baseURL?.absoluteString, "http://hub.example.ts.net:8493")
        c.server = "http://100.64.0.1:8493"
        XCTAssertEqual(c.baseURL?.host, "100.64.0.1")
        let store = ConfigStore(root: root, group: nil)
        c.autoLook = "toybox"
        store.save(c)
        XCTAssertEqual(store.load(), c)
        XCTAssertEqual(LookChoice.auto.resolve(c), .vivid, "a look this build does not have falls back to Vivid")
        XCTAssertEqual(LookChoice.vivid.resolve(c), .vivid)
    }

    func testClientBuildsTheContractsRequests() {
        let c = HubClient(base: URL(string: "http://127.0.0.1:18493")!, token: "t0", scenario: "leave_soon")
        let r = c.request("v1/scenes/evening_relax/run", method: "POST", timeout: 5)
        XCTAssertEqual(r.url?.absoluteString, "http://127.0.0.1:18493/v1/scenes/evening_relax/run?scenario=leave_soon")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer t0")
        XCTAssertEqual(r.httpMethod, "POST")
        let plain = HubClient(base: URL(string: "http://127.0.0.1:18493")!, token: nil)
        XCTAssertEqual(plain.request("v1/state", method: "GET", timeout: 3).url?.absoluteString, "http://127.0.0.1:18493/v1/state")
        XCTAssertNil(plain.request("v1/state", method: "GET", timeout: 3).value(forHTTPHeaderField: "Authorization"))
    }

    func testAddressProblem() {
        var c = LeftyConfig()
        XCTAssertNil(c.addressProblem, "nothing typed yet")
        c.server = "http://pc.tailnet-name.ts.net:8493"
        XCTAssertNil(c.addressProblem)
        XCTAssertEqual(c.baseURL?.absoluteString, "http://pc.tailnet-name.ts.net:8493")
        c.server = "pc.tailnet-name.ts.net:8493/"
        XCTAssertEqual(c.baseURL?.absoluteString, "http://pc.tailnet-name.ts.net:8493", "the scheme is added, the slash dropped")
        c.server = "http://127.0.0.1:18493"
        XCTAssertNil(c.addressProblem, "the simulator's fake hub")
        for blocked in ["http://100.64.0.1:8493", "100.100.50.4:8493", "http://100.127.255.254:8493"] {
            c.server = blocked
            XCTAssertNotNil(c.addressProblem, blocked)
        }
        for fine in ["http://100.63.0.1:8493", "http://100.128.0.1:8493", "http://192.168.0.5:8493"] {
            c.server = fine
            XCTAssertNil(c.addressProblem, "\(fine) is not a Tailscale address")
        }
    }
}
