import XCTest

/// Every fixture decodes, and nothing the contract may leave out is needed.
final class FixtureDecodingTests: XCTestCase {
    func testEveryFixtureDecodes() {
        let names = Fixtures.names
        XCTAssertGreaterThanOrEqual(names.count, 19, "the fixtures are in the test bundle")
        for name in names {
            guard let state = HubState.decode(Fixtures.data(name)) else { XCTFail("\(name) does not decode"); continue }
            XCTAssertEqual(state.v, 1, name)
            XCTAssertNotNil(state.generatedAt, name)
            XCTAssertEqual(state.tz, "America/New_York", name)
            // Every section is there, ok or not.
            XCTAssertNotNil(state.weather, name)
            XCTAssertNotNil(state.today, name)
            XCTAssertNotNil(state.needsYou, name)
            XCTAssertNotNil(state.scenes, name)
            XCTAssertNotNil(state.tv, name)
            XCTAssertNotNil(state.reading, name)
        }
    }

    func testEveryFixtureMakesAStoryForEveryWidget() {
        for name in Fixtures.names {
            let (snap, now) = Fixtures.snapshot(name)
            let story = TodayStory(model: snap.todayModel(now: now))
            XCTAssertFalse(story.date.isEmpty, name)
            XCTAssertTrue((0...1).contains(story.warmth), name)
            for t in story.dayLine.ticks { XCTAssertTrue((0...1).contains(t.x), name) }
            // The locked version never carries your plans.
            let locked = TodayStory(model: snap.todayModel(now: now), locked: true)
            if case .note(let title, _) = locked.mid { XCTAssertEqual(title, "Unlock to see your day", name) }
            else { XCTFail("\(name): locked shows the event") }
            XCTAssertNil(locked.mapsURL, name)
            _ = snap.scenesModel(now: now)
            _ = snap.tvModel(now: now)
            _ = snap.readingModel(now: now)
        }
    }

    func testTheBoardFixture() {
        let s = HubState.decode(Fixtures.data("default"))!
        XCTAssertEqual(s.weather?.place, "Riverside")
        XCTAssertEqual(s.weather?.tempF, 53)
        XCTAssertEqual(s.today?.event?.title, "Book Club Social")
        XCTAssertEqual(s.today?.event?.leaveBy, at("2026-12-03T18:05:00-05:00"))
        XCTAssertEqual(s.today?.event?.travel?.minutes, 50)
        XCTAssertEqual(s.today?.event?.travel?.legs.map(\.line), ["G", "B"])
        XCTAssertEqual(s.today?.event?.travel?.legs.first?.color, HexColor("#2E9E4F"))
        XCTAssertEqual(s.today?.after?.title, "Saturday run club")
        XCTAssertEqual(s.needsYou?.count, 0)
        XCTAssertEqual(s.needsYou?.stewardsWorking, 4)
        XCTAssertEqual(s.scenes?.active, "evening_relax")
        XCTAssertEqual(s.scenes?.items.count, 4)
        XCTAssertEqual(s.scenes?.items.last?.effectColors.count, 3)
        XCTAssertEqual(s.scenes?.items.first?.available, true, "missing means available")
        XCTAssertEqual(s.tv?.volume, 25)
        XCTAssertEqual(s.reading?.percent, 42)
        XCTAssertEqual(s.reading?.openURL?.scheme, "kindle")
    }

    func testTheRealHubsShapes() {
        let s = HubState.decode(Fixtures.data("real_shapes"))!
        XCTAssertEqual(s.today?.event?.title, "Riverside Book Club Social")
        let legs = s.today!.event!.travel!.legs
        XCTAssertEqual(legs.map(\.from), ["Mill St", nil])
        XCTAssertEqual(legs.map(\.to), [nil, "Harbor Sq"])
        XCTAssertEqual(s.today?.event?.travel?.detail, "Green line from Mill St 6:12 PM, then Red to Harbor Sq")
        XCTAssertEqual(s.weather?.desc, "Overcast")
        XCTAssertNil(s.scenes?.active)
        XCTAssertEqual(s.scenes?.lightsOn, true)
        XCTAssertEqual(s.scenes?.items.map(\.available), [true, true, false, true])
        XCTAssertNil(s.tv?.volume)
        XCTAssertNil(s.tv?.muted)
        XCTAssertEqual(s.tv?.app, "Home")
        XCTAssertNil(s.reading?.percent)
        XCTAssertEqual(s.reading?.basis, "last_opened")
    }

    func testADownSectionKeepsItsReason() {
        let s = HubState.decode(Fixtures.data("all_down"))!
        for head in [s.weather?.head, s.today?.head, s.needsYou?.head, s.scenes?.head, s.tv?.head, s.reading?.head] {
            XCTAssertEqual(head?.ok, false)
            XCTAssertNotNil(head?.reason)
        }
    }

    func testUnknownAndWrongFieldsAreIgnored() {
        let json = """
        {"v": 1, "generated_at": "2026-12-03T14:10:00-05:00", "new_top_level": {"x": 1},
         "weather": {"ok": true, "temp_f": "warm", "condition": 7, "place": "", "future": [1, 2]},
         "today": {"ok": true, "event": {"title": "Dinner", "start": "not a date", "travel": {"minutes": 12.6, "legs": [
            {"line": "G", "color": "green"}, 5, {"line": "7", "color": "#B933AD"}]}}},
         "scenes": {"ok": true, "items": [{"name": "No id"}, {"id": "a", "color": "#FF8C32", "available": "yes"}]},
         "tv": {"ok": true, "volume": 25.0, "muted": "no"},
         "reading": {"ok": true, "percent": 140}}
        """
        let s = HubState.decode(Data(json.utf8))!
        XCTAssertNil(s.weather?.tempF)
        XCTAssertNil(s.weather?.condition)
        XCTAssertNil(s.weather?.place, "an empty string is no value")
        XCTAssertEqual(s.today?.event?.title, "Dinner")
        XCTAssertNil(s.today?.event?.start)
        XCTAssertEqual(s.today?.event?.travel?.minutes, 13)
        XCTAssertEqual(s.today?.event?.travel?.legs.map(\.line), ["G", "7"], "a broken leg is dropped, not the list")
        XCTAssertNil(s.today?.event?.travel?.legs.first?.color)
        XCTAssertEqual(s.scenes?.items.map(\.id), ["a"], "a scene with no id cannot be run")
        XCTAssertEqual(s.scenes?.items.first?.available, true)
        XCTAssertEqual(s.tv?.volume, 25)
        XCTAssertNil(s.tv?.muted)
        XCTAssertEqual(s.reading?.percent, 100)
        XCTAssertNil(s.needsYou, "a missing section is nil")
        XCTAssertNil(HubState.decode(Data("[]".utf8)))
    }
}
