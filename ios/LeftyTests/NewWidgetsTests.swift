import XCTest

/// Out this week, Daisy and Use it or lose it: decoding, which rows and which photo at a moment, days left across
/// midnight, relevance, the photo cache's plan, and every white-on-color pair of their Vivid drawings.
final class NewWidgetsTests: XCTestCase {
    // MARK: Decoding

    func testTheNewSectionsDecode() {
        let s = HubState.decode(Fixtures.data("default"))!
        XCTAssertEqual(s.out?.items.count, 6)
        XCTAssertEqual(s.out?.researchedAt, at("2026-12-03T09:04:00-05:00"))
        XCTAssertEqual(s.out?.items[1].title, "Velvet Static")
        XCTAssertEqual(s.out?.items[1].hot, true)
        XCTAssertNil(s.out?.items[1].priceFrom)
        XCTAssertEqual(s.out?.items[0].priceFrom, 38)
        XCTAssertEqual(s.out?.items[0].url?.host, "example.com")
        XCTAssertEqual(s.expiring?.count, 4)
        XCTAssertEqual(s.expiring?.dueCount, 0)
        XCTAssertEqual(s.expiring?.items.first?.deadline, "2026-12-10")
        XCTAssertEqual(s.expiring?.items.first?.daysLeft, 7)
        XCTAssertEqual(s.daisy?.items.count, 8)
        XCTAssertEqual(s.daisy?.items.first?.id, "fixa")
        XCTAssertNil(s.daisy?.items[3].taken)
        XCTAssertEqual(s.head("daisy"), s.daisy?.head)
    }

    func testEveryFixtureHasTheNewSectionsAndModels() {
        for name in Fixtures.names {
            let (snap, now) = Fixtures.snapshot(name)
            XCTAssertNotNil(HubState.decode(Fixtures.data(name))?.out, name)
            XCTAssertNotNil(HubState.decode(Fixtures.data(name))?.expiring, name)
            XCTAssertNotNil(HubState.decode(Fixtures.data(name))?.daisy, name)
            let o = snap.outModel(now: now)
            XCTAssertLessThanOrEqual(o.rows.count, 3, name)
            XCTAssertEqual(o.week.count, 7, name)
            for r in o.rows { XCTAssertFalse(r.day.isEmpty, name) }
            let e = snap.expiringModel(now: now)
            if let s = e.shown { XCTAssertGreaterThanOrEqual(s.daysLeft, 0, name) }
            _ = snap.daisyModel(now: now, shelf: shelf())
        }
    }

    func testADaisyPhotoWithABadIdIsDropped() {
        let json = """
        {"v": 1, "daisy": {"ok": true, "items": [{"id": "../etc", "from": "2026-12-03T07:00:00-05:00"},
          {"id": "ABC"}, {"from": "2026-12-03T07:00:00-05:00"}, {"id": "ok1", "from": "2026-12-03T12:00:00-05:00"}]},
         "expiring": {"ok": true, "items": [{"label": "x", "days_left": "3"}], "count": "two"}}
        """
        let s = HubState.decode(Data(json.utf8))!
        XCTAssertEqual(s.daisy?.items.map(\.id), ["ok1"])
        XCTAssertNil(s.expiring?.items.first?.daysLeft)
        XCTAssertNil(s.expiring?.count)
        XCTAssertNil(s.out)
    }

    // MARK: Out this week

    func testOutRowsAtAMoment() {
        let (snap, now) = Fixtures.snapshot("out_tonight")
        let m = snap.outModel(now: now)
        XCTAssertEqual(m.rows.map(\.day), ["TONIGHT", "FRI", "MON"])
        XCTAssertEqual(m.rows.map(\.isToday), [true, false, false])
        XCTAssertEqual(m.rows.map(\.time), ["7:30 PM", "8 PM", "7 PM"])
        XCTAssertEqual(m.rows[0].price, "from $38")
        XCTAssertNil(m.rows[1].price)
        // (the fixture gives this pick the Garden's page: the url is passed on as the hub said it)
        XCTAssertEqual(LeftyLinkTarget.target(of: m.rows[0].url!)?.host, "example.com")
        // The 7 day strip from Thursday: picks on Thu, Fri, Mon, Tue.
        XCTAssertEqual(m.week.map(\.letter), ["T", "F", "S", "S", "M", "T", "W"])
        XCTAssertEqual(m.week.map(\.hasPick), [true, true, false, false, true, true, false])

        // A row rolls off at its start; the next day the words move.
        let later = snap.outModel(now: at("2026-12-03T19:30:01-05:00"))
        XCTAssertEqual(later.rows.first?.title, "Velvet Static")
        XCTAssertEqual(later.week.first?.hasPick, false)
        let friday = snap.outModel(now: at("2026-12-04T00:00:01-05:00"))
        XCTAssertEqual(friday.rows.first?.day, "TONIGHT")
        XCTAssertEqual(friday.week.first?.letter, "F")
    }

    func testTodayBeforeFivePMIsToday() {
        let (snap, _) = Fixtures.snapshot("default")
        let m = snap.outModel(now: at("2026-12-05T08:00:00-05:00"))
        XCTAssertEqual(m.rows.map(\.day), ["TODAY", "TONIGHT", "MON"])
        XCTAssertEqual(m.rows.map(\.isToday), [true, true, false])
        XCTAssertEqual(m.rows.first?.time, "12 PM")
    }

    func testOutFewerAndNone() {
        XCTAssertEqual(Fixtures.snapshot("out_two").0.outModel(now: Fixtures.snapshot("out_two").1).rows.count, 2)
        XCTAssertEqual(Fixtures.snapshot("out_one").0.outModel(now: Fixtures.snapshot("out_one").1).rows.count, 1)
        let (empty, t) = Fixtures.snapshot("out_empty")
        XCTAssertNotNil(empty.outModel(now: t).out)
        XCTAssertTrue(empty.outModel(now: t).rows.isEmpty)
        let (off, t2) = Fixtures.snapshot("out_off")
        XCTAssertNil(off.outModel(now: t2).out)
        XCTAssertEqual(off.outModel(now: t2).missing.title, "No picks yet")
        XCTAssertEqual(off.outModel(now: t2).missing.sub, "Picks are not set up on the hub")
    }

    func testOutAgeLabel() {
        let (snap, now) = Fixtures.snapshot("stale")
        XCTAssertEqual(snap.outModel(now: now).ageLabel, "AS OF TUE 2:10 PM")
        let (fresh, t) = Fixtures.snapshot("default")
        XCTAssertNil(fresh.outModel(now: t).ageLabel)
    }

    func testOutTimelineHasEveryStartAndMidnight() {
        let (snap, now) = Fixtures.snapshot("out_tonight")
        let dates = OutLogic.timelineDates(snap.state.out, now: now, timeZone: newYork, horizon: 8 * 86400)
        for p in snap.state.out!.items { XCTAssertTrue(dates.contains(p.start!), "\(p.title!) starts on the timeline") }
        for d in ["2026-12-04", "2026-12-05", "2026-12-06", "2026-12-07", "2026-12-08"] {
            XCTAssertTrue(dates.contains(at(d + "T00:00:00-05:00")), "midnight before \(d)")
        }
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertTrue(dates.allSatisfy { $0 > now })
    }

    // MARK: Use it or lose it

    func testExpiringShowsTheSoonest() {
        let (snap, now) = Fixtures.snapshot("default")
        let m = snap.expiringModel(now: now)
        XCTAssertEqual(m.shown?.item.label, "Claude limit reset")
        XCTAssertEqual(m.shown?.daysLeft, 7)
        XCTAssertEqual(m.shown?.due, false)
        XCTAssertEqual(m.more, 3)
        XCTAssertEqual(m.deadlineTick, 7)
        XCTAssertEqual(m.relevance, 5)
        let (one, t) = Fixtures.snapshot("expiring_one")
        XCTAssertEqual(one.expiringModel(now: t).more, 0)
    }

    func testDaysLeftAcrossMidnight() {
        let (snap, _) = Fixtures.snapshot("expiring_due")
        let before = snap.expiringModel(now: at("2026-12-03T23:59:00-05:00"))
        XCTAssertEqual(before.shown?.daysLeft, 1)
        XCTAssertEqual(before.relevance, 100)
        let after = snap.expiringModel(now: at("2026-12-04T00:00:30-05:00"))
        XCTAssertEqual(after.shown?.daysLeft, 0)
        XCTAssertEqual(after.shown?.due, true)
        // The day after its deadline it is skipped, and the count beyond it drops.
        let next = snap.expiringModel(now: at("2026-12-05T00:00:30-05:00"))
        XCTAssertEqual(next.shown?.item.id, "gym-credit")
        XCTAssertEqual(next.shown?.daysLeft, 3)
        XCTAssertEqual(next.relevance, 80)
        XCTAssertEqual(next.more, 2)
        // An old list carries its date in place of the amount.
        XCTAssertEqual(next.ageLine, "as of Dec 3")
        XCTAssertNil(snap.expiringModel(now: at("2026-12-03T15:00:00-05:00")).ageLine)
    }

    func testExpiringTodayAndFarOut() {
        let (today, t) = Fixtures.snapshot("expiring_today")
        XCTAssertEqual(today.expiringModel(now: t).shown?.daysLeft, 0)
        XCTAssertEqual(today.expiringModel(now: t).relevance, 100)
        let (long, t2) = Fixtures.snapshot("long_text")
        // Sorted by days left: the 28 day credit comes before the 128 day one.
        XCTAssertEqual(long.expiringModel(now: t2).shown?.daysLeft, 28)
        let json = """
        {"v": 1, "tz": "America/New_York", "generated_at": "2026-12-03T14:10:00-05:00",
         "expiring": {"ok": true, "as_of": "2026-12-03T14:09:00-05:00", "count": 1,
                      "items": [{"label": "Far", "deadline": "2027-04-10", "days_left": 128}]}}
        """
        let s = Snapshot.from(stateJSON: Data(json.utf8), receivedAt: Date())!
        let m = s.expiringModel(now: at("2026-12-03T14:10:00-05:00"))
        XCTAssertEqual(m.shown?.daysLeft, 128)
        XCTAssertNil(m.deadlineTick, "past the 30 day strip: no yellow tick")
    }

    func testExpiringNoneAndOff() {
        let (none, t) = Fixtures.snapshot("expiring_none")
        XCTAssertNil(none.expiringModel(now: t).shown)
        XCTAssertNotNil(none.expiringModel(now: t).expiring)
        let (off, t2) = Fixtures.snapshot("expiring_off")
        XCTAssertNil(off.expiringModel(now: t2).expiring)
        XCTAssertEqual(off.expiringModel(now: t2).missing.title, "No list yet")
    }

    func testExpiringTimelineIsTheNextTwoMidnights() {
        XCTAssertEqual(ExpiringLogic.timelineDates(now: at("2026-12-03T14:10:00-05:00"), timeZone: newYork),
                       [at("2026-12-04T00:00:00-05:00"), at("2026-12-05T00:00:00-05:00")])
    }

    // MARK: Daisy

    private func shelf(hidden: Set<String> = []) -> PhotoShelf {
        var s = PhotoShelf.fixtures(Bundle(for: NewWidgetsTests.self))
        s.hidden = hidden
        return s
    }

    func testTheFixturePhotosAreBundled() {
        for id in ["fixa", "fixb", "fixc", "fixd"] {
            XCTAssertTrue(shelf().has(id), id)
            let img = PhotoShelf.image(at: shelf().url(id)!, maxPixel: 412)
            XCTAssertEqual(img.map { max($0.width, $0.height) }, 412, "downsampled for drawing")
        }
        XCTAssertFalse(shelf().has("gone"))
        XCTAssertNil(shelf().url("../x"))
    }

    func testWhichPhotoAtAMoment() {
        let (snap, now) = Fixtures.snapshot("default")
        let m = snap.daisyModel(now: now, shelf: shelf())
        XCTAssertEqual(m.photo?.id, "fixb")
        XCTAssertEqual(m.takenLabel, "Jul 2025")
        XCTAssertEqual(snap.daisyModel(now: at("2026-12-03T21:00:00-05:00"), shelf: shelf()).photo?.id, "fixd")
        XCTAssertNil(snap.daisyModel(now: at("2026-12-03T21:00:00-05:00"), shelf: shelf()).takenLabel)
        let morning = snap.daisyModel(now: at("2026-12-04T07:30:00-05:00"), shelf: shelf())
        XCTAssertEqual(morning.photo?.id, "fixa")
        XCTAssertEqual(morning.takenLabel, "Oct 22")
        // This slot's file not fetched yet: the one before it.
        XCTAssertEqual(snap.daisyModel(now: now, shelf: shelf(hidden: ["fixb"])).photo?.id, "fixa")
        // Nothing has started yet: nothing is drawn.
        XCTAssertNil(snap.daisyModel(now: at("2026-12-03T06:00:00-05:00"), shelf: shelf()).photo)
    }

    func testDaisyEmptyWords() {
        let (gone, t) = Fixtures.snapshot("daisy_missing_file")
        XCTAssertNil(gone.daisyModel(now: t, shelf: shelf()).photo)
        XCTAssertEqual(gone.daisyModel(now: t, shelf: shelf()).missing.title, "No photo yet")
        let (off, t2) = Fixtures.snapshot("daisy_off")
        XCTAssertEqual(off.daisyModel(now: t2, shelf: shelf()).missing.sub, "Photos are not set up on the hub")
        let (none, t3) = Fixtures.snapshot("daisy_none")
        XCTAssertEqual(none.daisyModel(now: t3, shelf: shelf()).missing.sub, "No photos on the hub")
        let (nodate, t4) = Fixtures.snapshot("daisy_no_date")
        XCTAssertEqual(nodate.daisyModel(now: t4, shelf: shelf()).photo?.id, "fixd")
        XCTAssertNil(nodate.daisyModel(now: t4, shelf: shelf()).takenLabel)
    }

    func testDaisyTimeline() {
        let (snap, now) = Fixtures.snapshot("default")
        let dates = DaisyLogic.timelineDates(snap.state.daisy, now: now, horizon: 49 * 3600)
        XCTAssertEqual(dates.first, at("2026-12-03T17:00:00-05:00"))
        XCTAssertEqual(dates.count, 6)
        XCTAssertEqual(DaisyModel.relevance, 10)
    }

    func testPhotoCachePlan() {
        let p = PhotoCache.plan(wanted: ["a1", "b2", "a1", "c3", "BAD", "../x"], present: ["b2", "old"])
        XCTAssertEqual(p.fetch, ["a1", "c3"])
        XCTAssertEqual(p.remove, ["old"])
        let many = PhotoCache.plan(wanted: (0..<12).map { "p\($0)" }, present: [])
        XCTAssertEqual(many.fetch.count, PhotoCache.perRefresh)
        XCTAssertEqual(PhotoCache.plan(wanted: [], present: ["a", "b"]).remove, ["a", "b"])
    }

    func testPhotoCacheFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data([0xFF, 0xD8, 0xFF]).write(to: dir.appendingPathComponent("abc.jpg"))
        try Data().write(to: dir.appendingPathComponent("notes.txt"))
        XCTAssertEqual(PhotoCache.present(in: dir), ["abc"])
        XCTAssertTrue(PhotoShelf(dir: dir).has("abc"))
        XCTAssertFalse(PhotoShelf(dir: dir, hidden: ["abc"]).has("abc"))
    }

    // MARK: Contrast

    func testWhiteInkIsAtLeast4p5() {
        let all = VividPalette.Out.underWhite + VividPalette.Daisy.underWhite + VividPalette.Expiring.underWhite
        for c in all {
            XCTAssertGreaterThanOrEqual(HexColor.white.contrast(c), 4.5, "white on \(c)")
        }
        XCTAssertGreaterThanOrEqual(VividPalette.Out.nowInk.contrast(VividPalette.Out.now), 4.5, "the pill's ink")
    }

    func testStaleThresholdsOfTheNewSections() {
        for s in ["out", "expiring", "daisy"] { XCTAssertEqual(StaleAfter.seconds(for: s), 26 * 3600, s) }
    }
}
