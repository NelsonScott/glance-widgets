import XCTest

/// The Today widget between refreshes: phase, countdown wording, warmth, the day line, and the timeline's moments.
final class TodayLogicTests: XCTestCase {
    private var board: TodaySection.Event { Fixtures.snapshot("default").0.state.today!.event! }
    private let leave = at("2026-12-03T18:05:00-05:00")
    private let start = at("2026-12-03T19:00:00-05:00")
    private let end = at("2026-12-03T21:00:00-05:00")

    // MARK: Phase

    func testPhaseThroughTheEvening() {
        let e = board
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T14:10:00-05:00")), .leaveBy(minutes: 235))
        // Read like a clock: all of 5:53 is "in 12 min", and the number turns on the minute.
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T17:53:00-05:00")), .leaveBy(minutes: 12))
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T17:53:59-05:00")), .leaveBy(minutes: 12))
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T17:54:00-05:00")), .leaveBy(minutes: 11))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave.addingTimeInterval(-61)), .leaveBy(minutes: 2))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave.addingTimeInterval(-60)), .leaveBy(minutes: 1))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave.addingTimeInterval(-1)), .leaveBy(minutes: 1))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave), .leaveNow(minutesAgo: 0))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave.addingTimeInterval(59)), .leaveNow(minutesAgo: 0))
        XCTAssertEqual(TodayLogic.phase(event: e, now: leave.addingTimeInterval(7 * 60)), .leaveNow(minutesAgo: 7))
        XCTAssertEqual(TodayLogic.phase(event: e, now: start), .underway)
        XCTAssertEqual(TodayLogic.phase(event: e, now: end.addingTimeInterval(-1)), .underway)
        XCTAssertEqual(TodayLogic.phase(event: e, now: end), .clear)
        XCTAssertEqual(TodayLogic.phase(event: nil, now: leave), .clear)
    }

    func testAnEventWithNoPlaceCountsToItsStart() {
        let e = Fixtures.snapshot("event_no_place").0.state.today!.event!
        XCTAssertNil(e.leaveBy)
        guard case .starts(let m) = TodayLogic.phase(event: e, now: at("2026-12-03T14:10:00-05:00")) else { return XCTFail() }
        XCTAssertEqual(m, Int(e.start!.timeIntervalSince(at("2026-12-03T14:10:00-05:00")) / 60))
        XCTAssertEqual(TodayLogic.phase(event: e, now: e.start!.addingTimeInterval(-30)), .starts(minutes: 1))
        XCTAssertEqual(TodayLogic.phase(event: e, now: e.start!), .underway)
    }

    func testAnEventWithNoEndIsShownForAnHour() {
        let e = event(#"{"title": "Call", "start": "2026-12-03T15:00:00-05:00"}"#)
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T15:59:00-05:00")), .underway)
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T16:00:00-05:00")), .clear)
    }

    // MARK: Wording

    func testCountdownWording() {
        XCTAssertEqual(Wording.countdown(minutes: 235), "in about 4 h", "the board")
        XCTAssertEqual(Wording.countdown(minutes: 12), "in 12 min", "leave_soon")
        XCTAssertEqual(Wording.countdown(minutes: 1), "in 1 min")
        XCTAssertEqual(Wording.countdown(minutes: 0), "now")
        XCTAssertEqual(Wording.countdown(minutes: 59), "in 59 min")
        XCTAssertEqual(Wording.countdown(minutes: 60), "in about 1 h")
        XCTAssertEqual(Wording.countdown(minutes: 74), "in about 1 h")
        XCTAssertEqual(Wording.countdown(minutes: 75), "in about 1.5 h")
        XCTAssertEqual(Wording.countdown(minutes: 104), "in about 1.5 h")
        XCTAssertEqual(Wording.countdown(minutes: 105), "in about 2 h")
        XCTAssertEqual(Wording.countdown(minutes: 179), "in about 3 h")
        XCTAssertEqual(Wording.countdown(minutes: 209), "in about 3 h")
        XCTAssertEqual(Wording.countdown(minutes: 210), "in about 4 h")
        XCTAssertEqual(Wording.ago(minutes: 7), "7 min ago")
        XCTAssertEqual(Wording.duration(50), "50 min")
        XCTAssertEqual(Wording.duration(100), "1 h 40 min")
        XCTAssertEqual(Wording.duration(120), "2 h")
    }

    func testClockAndDates() {
        XCTAssertEqual(Wording.clock(leave, timeZone: newYork).time, "6:05")
        XCTAssertEqual(Wording.clock(leave, timeZone: newYork).ampm, "PM")
        XCTAssertEqual(Wording.headerDate(leave, timeZone: newYork), "Thursday, Dec 3")
        XCTAssertEqual(Wording.time(start, timeZone: newYork), "7:00 PM")
        XCTAssertEqual(Wording.tick(at("2026-12-03T15:00:00-05:00"), timeZone: newYork), "3 PM")
        XCTAssertEqual(Wording.tick(at("2026-12-03T18:15:00-05:00"), timeZone: newYork), "6:15")
        XCTAssertEqual(Wording.when(at("2026-12-05T09:30:00-05:00"), now: leave, timeZone: newYork), "Sat 9:30 AM")
        XCTAssertEqual(Wording.asOf(at("2026-12-03T14:09:00-05:00"), now: leave, timeZone: newYork), "as of 2:09 PM")
        // The phone may be elsewhere: the hub's zone decides.
        XCTAssertEqual(Wording.clock(leave, timeZone: TimeZone(identifier: "America/Los_Angeles")!).time, "3:05")
        for text in [Wording.headerDate(leave, timeZone: newYork), Wording.countdown(minutes: 90), Wording.asOf(leave, now: leave, timeZone: newYork)] {
            XCTAssertFalse(text.contains("\u{2014}"), "no em dashes")
        }
    }

    func testWeatherWords() {
        XCTAssertEqual(Wording.condition("partly_cloudy"), "Partly cloudy")
        XCTAssertEqual(Wording.condition("cloudy"), "Cloudy")
        XCTAssertEqual(Wording.sky("partly_cloudy"), .partly)
        XCTAssertEqual(Wording.sky("clear"), .sun)
        XCTAssertEqual(Wording.sky("thunder"), .storm)
        XCTAssertEqual(Wording.sky("drizzle"), .rain)
        XCTAssertNil(Wording.sky("volcanic ash"), "an unknown word gets no picture")
        XCTAssertNil(Wording.sky(nil))
    }

    // MARK: Warmth

    func testWarmthRisesOnlyNearLeaving() {
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 235), 0)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 45), 0)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 30), 0.3, accuracy: 0.001)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 15), 0.8, accuracy: 0.001)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 12), 0.86, accuracy: 0.001)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: 0), 1)
        XCTAssertEqual(TodayLogic.warmth(minutesToLeave: -9), 1)
        var last = 0.0
        for m in stride(from: 60.0, through: -5, by: -0.5) {
            let w = TodayLogic.warmth(minutesToLeave: m)
            XCTAssertGreaterThanOrEqual(w, last, "never cools while leaving gets closer")
            last = w
        }
        let e = board
        XCTAssertEqual(TodayLogic.warmth(event: e, now: at("2026-12-03T14:10:00-05:00")), 0, "the board is calm azure")
        XCTAssertEqual(TodayLogic.warmth(event: e, now: leave.addingTimeInterval(300)), 1)
        XCTAssertEqual(TodayLogic.warmth(event: e, now: start.addingTimeInterval(60)), 0, "calm again once you are there")
        XCTAssertEqual(TodayLogic.warmth(event: Fixtures.snapshot("event_no_place").0.state.today!.event, now: at("2026-12-03T14:10:00-05:00")), 0)
    }

    // MARK: Timeline

    func testTimelineHasEveryMinuteOfTheLastHour() {
        let now = at("2026-12-03T17:53:20-05:00")
        let dates = TodayLogic.timelineDates(event: board, now: now)
        XCTAssertEqual(dates.first, now)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(Set(dates).count, dates.count)
        // Each whole minute until the event starts at 7:00.
        var t = at("2026-12-03T17:54:00-05:00")
        while t <= start {
            XCTAssertTrue(dates.contains(t), "missing \(Wording.time(t, timeZone: newYork))")
            t = t.addingTimeInterval(60)
        }
        XCTAssertTrue(dates.contains(leave))
        XCTAssertTrue(dates.contains(start))
        // After the start: every five minutes.
        XCTAssertTrue(dates.contains(at("2026-12-03T19:05:00-05:00")))
        XCTAssertFalse(dates.contains(at("2026-12-03T19:06:00-05:00")))
        XCTAssertLessThanOrEqual(dates.count, 90)
        XCTAssertLessThanOrEqual(dates.last!, now.addingTimeInterval(2 * 3600))
    }

    func testTimelineFarFromLeavingIsSparseButHasTheWordingChanges() {
        let now = at("2026-12-03T14:10:00-05:00")
        let dates = TodayLogic.timelineDates(event: board, now: now)
        // 235 min to go: "in about 4 h" turns to "in about 3 h" when 209 min are left.
        let turn = leave.addingTimeInterval(-209 * 60)
        XCTAssertTrue(dates.contains(turn))
        XCTAssertEqual(Wording.countdown(minutes: TodayLogic.minutes(until: leave, from: turn)), "in about 3 h")
        XCTAssertEqual(Wording.countdown(minutes: TodayLogic.minutes(until: leave, from: turn.addingTimeInterval(-1))), "in about 4 h")
        XCTAssertFalse(dates.contains(at("2026-12-03T14:11:00-05:00")), "no minute entries this far out")
        XCTAssertTrue(dates.contains(at("2026-12-03T14:15:00-05:00")))
        XCTAssertLessThan(dates.count, 40)
    }

    /// The property the widget depends on: with only these entries, what it shows at any second of the next two hours
    /// is what it would show if it were redrawn that second.
    func testTheTimelineIsNeverBehindTheClock() {
        for name in ["default", "leave_soon", "leave_now", "walk", "event_no_place", "no_event", "real_shapes", "real_bike"] {
            let (snap, clock) = Fixtures.snapshot(name)
            let offsets: [TimeInterval] = [0, 37, 1811]
            for offset in offsets {
                let now = clock.addingTimeInterval(offset)
                let dates = TodayLogic.timelineDates(event: snap.state.today?.event, now: now)
                guard dates.count < 90 else { continue }  // capped: WidgetKit reloads before the end
                var i = 0
                var t = now
                while t <= dates.last! {
                    while i + 1 < dates.count, dates[i + 1] <= t { i += 1 }
                    let shown = TodayStory(model: snap.todayModel(now: dates[i]))
                    let live = TodayStory(model: snap.todayModel(now: t))
                    XCTAssertEqual(shown.hero.time, live.hero.time, "\(name) +\(Int(t.timeIntervalSince(now))) s")
                    t = t.addingTimeInterval(20)
                }
            }
        }
    }

    func testALeaveTimeOffTheMinuteStillTurnsWhenItShould() {
        let e = event(#"{"title": "X", "start": "2026-12-03T19:00:00-05:00", "end": "2026-12-03T20:00:00-05:00", "leave_by": "2026-12-03T18:05:30-05:00", "travel": {"mode": "walk", "minutes": 10}}"#)
        let now = at("2026-12-03T17:50:10-05:00")
        let dates = TodayLogic.timelineDates(event: e, now: now)
        XCTAssertTrue(dates.contains(at("2026-12-03T17:50:30-05:00")), "15 turns to 14 at :30")
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T17:50:29-05:00")), .leaveBy(minutes: 16))
        XCTAssertEqual(TodayLogic.phase(event: e, now: at("2026-12-03T17:50:30-05:00")), .leaveBy(minutes: 15))
        XCTAssertTrue(dates.contains(at("2026-12-03T18:05:30-05:00")))
    }

    // MARK: Day line

    func testDayLineOnTheBoard() {
        let now = at("2026-12-03T14:10:00-05:00")
        let line = TodayLogic.dayLine(event: board, now: now, timeZone: newYork)
        XCTAssertEqual(line.end, start)
        XCTAssertEqual(line.ticks.map(\.label), ["3 PM", "4 PM", "5 PM", "6 PM"], "the board's hour columns")
        let span = start.timeIntervalSince(now)
        XCTAssertEqual(line.travel!.lowerBound, leave.timeIntervalSince(now) / span, accuracy: 0.0001)
        XCTAssertEqual(line.travel!.upperBound, leave.addingTimeInterval(50 * 60).timeIntervalSince(now) / span, accuracy: 0.0001)
        XCTAssertEqual(line.mark, 1)
        XCTAssertFalse(line.late)
    }

    func testDayLineCloseToLeavingUsesQuarterHours() {
        let line = TodayLogic.dayLine(event: board, now: at("2026-12-03T17:53:00-05:00"), timeZone: newYork)
        XCTAssertEqual(line.ticks.map(\.label), ["6:15", "6:30", "6:45"], "6 PM would sit under the Now label")
        for (a, b) in zip(line.ticks, line.ticks.dropFirst()) { XCTAssertGreaterThanOrEqual(b.x - a.x, TodayLogic.minTickGap) }
    }

    func testLeavingLateRunsPastTheStart() {
        let now = at("2026-12-03T18:12:00-05:00")
        let line = TodayLogic.dayLine(event: board, now: now, timeZone: newYork)
        XCTAssertTrue(line.late, "50 min from 6:12 arrives at 7:02")
        XCTAssertEqual(line.end, now.addingTimeInterval(50 * 60))
        XCTAssertEqual(line.travel, 0...1)
        XCTAssertLessThan(line.mark!, 1)
    }

    func testDayLineOnAClearDay() {
        let now = at("2026-12-03T14:10:00-05:00")
        let line = TodayLogic.dayLine(event: nil, now: now, timeZone: newYork)
        XCTAssertNil(line.mark)
        XCTAssertNil(line.travel)
        XCTAssertEqual(line.end, now.addingTimeInterval(8 * 3600))
        XCTAssertEqual(line.ticks.map(\.label), ["4 PM", "6 PM", "8 PM"])
    }

    func testTicksLeaveRoomForTheirLabels() {
        for name in Fixtures.names {
            let (snap, clock) = Fixtures.snapshot(name)
            for minutes in stride(from: 0, through: 300, by: 7) {
                let now = clock.addingTimeInterval(Double(minutes) * 60)
                let line = TodayLogic.dayLine(event: snap.state.today?.event, now: now, timeZone: newYork)
                for t in line.ticks { XCTAssertTrue(TodayLogic.tickSpan.contains(t.x), "\(name) +\(minutes) min") }
                XCTAssertLessThanOrEqual(line.ticks.count, 5, "\(name) +\(minutes) min")
            }
        }
    }

    func testBookTitleSplitsOffTheSubtitle() {
        XCTAssertEqual(Wording.bookTitle("The Odyssey: A New Translation").title, "The Odyssey")
        XCTAssertEqual(Wording.bookTitle("The Odyssey: A New Translation").subtitle, "A New Translation")
        XCTAssertEqual(Wording.bookTitle("Dune (Dune Chronicles, Book 1)").title, "Dune")
        XCTAssertEqual(Wording.bookTitle("Dune (Dune Chronicles, Book 1)").subtitle, "Dune Chronicles, Book 1")
        XCTAssertEqual(Wording.bookTitle("Dune").title, "Dune")
        XCTAssertNil(Wording.bookTitle("Dune").subtitle)
        XCTAssertEqual(Wording.bookTitle("2:15 to Paddington").title, "2:15 to Paddington", "a colon inside a time is not a subtitle")
        XCTAssertEqual(Wording.bookTitle(nil).title, "Untitled")
        // Every word of the hub's title is still there.
        for name in Fixtures.names {
            guard let t = Fixtures.snapshot(name).0.state.reading?.title else { continue }
            let b = Wording.bookTitle(t)
            for part in [b.title, b.subtitle].compactMap({ $0 }) { XCTAssertTrue(t.contains(part), name) }
        }
    }

    func testPressFailedWords() {
        XCTAssertEqual(Wording.pressFailed("timeout"), "No answer in time")
        XCTAssertEqual(Wording.pressFailed("tv_off"), "The TV is off")
        XCTAssertEqual(Wording.pressFailed("http_502"), "Did not work")
        XCTAssertEqual(Wording.pressFailed(HubClient.Failure.unreachable("x").text), "Hub out of reach")
    }

    // MARK: Route

    func testRouteLabels() {
        let r = TodayLogic.route(board.travel)!
        XCTAssertEqual(r.kind, .transit)
        XCTAssertEqual(r.stops.map(\.line), ["G", "B"])
        XCTAssertEqual([r.start, r.middle, r.end], ["about 50 min", "change at Central", "Harbor Sq"], "the board")
        XCTAssertTrue(r.startIsDuration)

        let real = TodayLogic.route(Fixtures.snapshot("real_shapes").0.state.today!.event!.travel)!
        XCTAssertEqual([real.start, real.middle, real.end], ["Mill St", "about 48 min", "Harbor Sq"], "the real hub names no change station")
        XCTAssertFalse(real.startIsDuration)

        let walk = TodayLogic.route(Fixtures.snapshot("walk").0.state.today!.event!.travel)!
        XCTAssertEqual(walk.kind, .walk)
        XCTAssertTrue(walk.start!.hasSuffix("min walk"))

        let bike = TodayLogic.route(Fixtures.snapshot("real_bike").0.state.today!.event!.travel)!
        XCTAssertEqual(bike.kind, .other)
        XCTAssertEqual(bike.start, "about 14 min by bike")
        XCTAssertNil(TodayLogic.route(nil))
    }
}
