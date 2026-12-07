import XCTest

/// What the Today widget says in each fixture state: only what the hub reported.
final class TodayStoryTests: XCTestCase {
    private func story(_ name: String, at now: Date? = nil, locked: Bool = false) -> TodayStory {
        TodayStory(model: Fixtures.today(name, at: now), locked: locked)
    }

    func testTheBoard() {
        let s = story("default")
        XCTAssertEqual(s.date, "Thursday, Dec 3")
        XCTAssertEqual(s.weatherBrief, "Riverside 53°")
        XCTAssertEqual(s.sky, .cloud)
        XCTAssertEqual(s.hero.time?.label, "Leave by")
        XCTAssertEqual(s.hero.time?.time, "6:05")
        XCTAssertEqual(s.hero.time?.ampm, "PM")
        XCTAssertEqual(s.hero.time?.chip, "in about 4 h")
        guard case .event(let title, let time, let sub, let route, _, let week) = s.mid else { return XCTFail() }
        XCTAssertEqual(title, "Book Club Social")
        XCTAssertEqual(time, "7:00 PM")
        XCTAssertEqual(sub, "The Lantern Room, Harbor District")
        XCTAssertNotNil(route)
        XCTAssertNil(week)
        XCTAssertEqual(s.needs, .clear(title: "Nothing needs you", detail: "4 in progress", rings: 4))
        XCTAssertEqual(s.warmth, 0)
        XCTAssertNil(s.ageNote)
        XCTAssertEqual(LeftyLinkTarget.target(of: s.mapsURL!), URL(string: "https://www.google.com/maps"))
    }

    func testLeaveSoonAndNow() {
        let soon = story("leave_soon")
        XCTAssertEqual(soon.hero.time?.label, "Leave by")
        XCTAssertEqual(soon.hero.time?.chip, "in 12 min")
        XCTAssertGreaterThan(soon.warmth, 0.8)

        let now = story("leave_now")
        XCTAssertEqual(now.hero.time?.label, "Leave now")
        XCTAssertEqual(now.hero.time?.time, "6:05")
        XCTAssertEqual(now.hero.time?.chip, "7 min ago")
        XCTAssertEqual(now.warmth, 1)
        XCTAssertTrue(now.dayLine.late)
    }

    func testNoPlaceMeansStartsAt() {
        let s = story("event_no_place")
        XCTAssertEqual(s.hero.time?.label, "Starts at")
        guard case .event(_, _, let sub, let route, _, _) = s.mid else { return XCTFail() }
        XCTAssertNil(route, "no route is drawn when none was reported")
        XCTAssertTrue(sub?.hasPrefix("until ") ?? false)
        XCTAssertEqual(s.warmth, 0)
    }

    func testAlreadyThere() {
        let s = story("real_already_there")
        XCTAssertEqual(s.hero.time?.label, "Starts at")
        XCTAssertEqual(s.hero.time?.time, "7:00")
        guard case .event(_, _, let sub, let route, let note, let week) = s.mid else { return XCTFail() }
        XCTAssertNil(route)
        XCTAssertEqual(sub, "The Lantern Room, Harbor District")
        XCTAssertEqual(note, "Already there", "the hub's reason for no leave time, on a line of its own")
        XCTAssertNil(week)
    }

    func testUnderwayAndEnded() {
        let on = story("default", at: at("2026-12-03T19:20:00-05:00"))
        XCTAssertEqual(on.hero.time?.label, "On now, ends at")
        XCTAssertEqual(on.hero.time?.time, "9:00")
        let done = story("default", at: at("2026-12-03T21:05:00-05:00"))
        XCTAssertNil(done.hero.time)
        guard case .clear(let title, let sub, let week) = done.mid else { return XCTFail() }
        XCTAssertEqual(title, "Nothing else today")
        XCTAssertEqual(sub, "Next: Saturday run club")
        XCTAssertEqual(week.rightLabel, "Sat 9:30 AM")
        XCTAssertEqual(week.emptyDays, 2)
        XCTAssertTrue(week.hasEnd)
    }

    func testAQuietDayShowsTheWeather() {
        let s = story("no_event")
        guard case .weather(let place, let temp, let words, let chip) = s.hero else { return XCTFail("\(s.hero)") }
        XCTAssertEqual(place, "Riverside")
        XCTAssertEqual(temp, "53°")
        XCTAssertEqual(words, "Cloudy")
        XCTAssertEqual(chip, "H 55° L 41°")
        XCTAssertNil(s.weatherBrief, "not said twice")
        guard case .clear = s.mid else { return XCTFail() }

        let none = story("nothing_ahead")
        guard case .clear(_, let sub, let week) = none.mid else { return XCTFail() }
        XCTAssertEqual(sub, "Nothing in the next 7 days")
        XCTAssertFalse(week.hasEnd)
        XCTAssertEqual(week.emptyDays, 7)
    }

    func testNeedsYou() {
        let s = story("needs_you")
        guard case .asks(let count, let title, let detail) = s.needs else { return XCTFail() }
        XCTAssertEqual(count, 2)
        XCTAssertFalse(title.isEmpty)
        XCTAssertTrue(detail?.hasSuffix("1 more") ?? false)
        // Locked: the count, not what it is about.
        guard case .asks(let c2, let t2, let d2) = story("needs_you", locked: true).needs else { return XCTFail() }
        XCTAssertEqual(c2, 2)
        XCTAssertEqual(t2, "2 things need you")
        XCTAssertEqual(d2, "Unlock to see")
    }

    func testEverythingDown() {
        let s = story("all_down")
        guard case .date(let label, let text) = s.hero else { return XCTFail("\(s.hero)") }
        XCTAssertEqual(label, "Thursday")
        XCTAssertEqual(text, "Dec 3")
        XCTAssertEqual(s.date, "Today")
        guard case .note(let title, _) = s.mid else { return XCTFail() }
        XCTAssertEqual(title, "No calendar right now")
        guard case .unknown(_, let detail) = s.needs else { return XCTFail() }
        XCTAssertNil(detail, "the reason is said once, in the band above")

        guard case .note(let t2, let sub2) = story("real_starting").mid else { return XCTFail() }
        XCTAssertEqual(t2, "The hub is starting")
        XCTAssertEqual(sub2, "Back in a moment")
    }

    func testStaleSaysItsAge() {
        let s = story("stale")
        XCTAssertNotNil(s.ageNote)
        XCTAssertTrue(s.ageNote!.hasPrefix("as of "))
        XCTAssertNil(s.weatherBrief, "3 h old weather is not shown as current")
        guard case .clear(_, let detail, _) = s.needs else { return XCTFail() }
        XCTAssertTrue(detail?.hasPrefix("as of ") ?? false)
    }

    func testNotSetUp() {
        let m = Snapshot().todayModel(now: at("2026-12-03T14:10:00-05:00"), configured: false)
        let s = TodayStory(model: m)
        guard case .note(let title, let sub) = s.mid else { return XCTFail() }
        XCTAssertEqual(title, "Not connected yet")
        XCTAssertEqual(sub, "Open Glance to add the hub")
        guard case .date = s.hero else { return XCTFail() }
    }

    func testFiveStewardsAreAllDrawn() {
        XCTAssertEqual(story("five_stewards").needs, .clear(title: "Nothing needs you", detail: "5 in progress", rings: 5))
    }

    func testManyStewardsAreSaidNotDrawn() {
        var doc = Fixtures.json("default")
        var needs = doc["needs_you"] as! [String: Any]
        needs["stewards_working"] = 12
        doc["needs_you"] = needs
        let snap = Snapshot.from(stateJSON: try! JSONSerialization.data(withJSONObject: doc), receivedAt: Date())!
        let s = TodayStory(model: snap.todayModel(now: snap.state.generatedAt!))
        XCTAssertEqual(s.needs, .clear(title: "Nothing needs you", detail: "12 in progress", rings: 0))
    }

    func testLinksAreWrappedForTheApp() {
        let url = URL(string: "https://www.google.com/maps/dir/?api=1&destination=A%20B&travelmode=transit")!
        let wrapped = LeftyLinkTarget.wrap(url)!
        XCTAssertEqual(wrapped.scheme, "lefty")
        XCTAssertEqual(LeftyLinkTarget.target(of: wrapped), url)
        XCTAssertNil(LeftyLinkTarget.target(of: URL(string: "lefty://app")!))
        XCTAssertNil(LeftyLinkTarget.wrap(nil))
    }
}
