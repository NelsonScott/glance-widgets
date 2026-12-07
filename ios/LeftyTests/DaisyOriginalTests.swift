import XCTest

/// A tap on Daisy opens the viewer at that photo, which finds the original in the phone's library: the asset fields,
/// the link the widget emits per entry, link parsing, the matcher against a fake library, the viewer's words.
final class DaisyOriginalTests: XCTestCase {

    // MARK: Decoding

    func testFixturesCarryTheAssetWithAndWithoutNulls() {
        let s = HubState.decode(Fixtures.data("default"))!
        let by = Dictionary(s.daisy!.items.map { ($0.id, $0.asset) }, uniquingKeysWith: { a, _ in a })
        let a = by["fixa"]!!
        XCTAssertEqual(a.cloudID, "5D2E9A71-3C44-4F6B-8E1D-7A0B9C2F6E31:001:AQx3fixtureAAAAAAAAAAAAAAAAA")
        XCTAssertEqual(a.takenAt, at("2026-10-22T16:41:07-04:00"))
        XCTAssertEqual(a.takenAtZone?.secondsFromGMT(), -4 * 3600)
        XCTAssertEqual(a.filename, "IMG_4127.JPG")
        XCTAssertEqual(a.width, 1600)
        XCTAssertEqual(a.height, 1200)
        XCTAssertNil(by["fixb"]!!.cloudID)
        XCTAssertNotNil(by["fixb"]!!.takenAt)
        XCTAssertNil(by["fixd"]!, "an old pool entry: no asset at all")
        let gone = HubState.decode(Fixtures.data("daisy_missing_file"))!.daisy!.items[0].asset!
        XCTAssertNotNil(gone.uuid)
        XCTAssertNil(gone.takenAt)
        XCTAssertNil(gone.filename)
        XCTAssertNil(gone.width)
    }

    func testEveryFixtureStillDecodes() {
        for name in Fixtures.names {
            XCTAssertNotNil(HubState.decode(Fixtures.data(name)), name)
        }
    }

    func testWithoutTheAssetAndWithOddValues() {
        let json = """
        {"v": 1, "daisy": {"ok": true, "items": [
          {"id": "plain", "from": "2026-12-03T07:00:00-05:00", "taken": "2024-01-02", "url": "/v1/daisy/photo/plain.jpg"},
          {"id": "odd", "asset": {"cloud_id": 7, "taken_at": "yesterday", "filename": "", "width": -1, "height": "x",
                                  "uuid": null, "extra": true}},
          {"id": "nulls", "asset": {"cloud_id": null, "taken_at": null, "filename": null, "width": null, "height": null}},
          {"id": "zulu", "asset": {"taken_at": "2024-01-02T03:04:05Z", "width": 4032.0, "height": 3024}},
          {"id": "notobj", "asset": "IMG_1.HEIC"}
        ]}}
        """
        let items = HubState.decode(Data(json.utf8))!.daisy!.items
        XCTAssertEqual(items.map(\.id), ["plain", "odd", "nulls", "zulu", "notobj"], "an odd asset never drops the photo")
        XCTAssertNil(items[0].asset)
        XCTAssertNil(items[1].asset, "nothing usable in it")
        XCTAssertNil(items[2].asset)
        XCTAssertEqual(items[3].asset?.takenAt, at("2024-01-02T03:04:05Z"))
        XCTAssertEqual(items[3].asset?.takenAtZone?.secondsFromGMT(), 0)
        XCTAssertEqual(items[3].asset?.width, 4032)
        XCTAssertNil(items[4].asset)
    }

    // MARK: The link

    private func shelf(hidden: Set<String> = []) -> PhotoShelf {
        var s = PhotoShelf.fixtures(Bundle(for: DaisyOriginalTests.self))
        s.hidden = hidden
        return s
    }

    func testTheWidgetLinksToThePhotoItDrawsAtEachEntry() {
        let (snap, now) = Fixtures.snapshot("default")
        let entries = [now] + DaisyLogic.timelineDates(snap.state.daisy, now: now, horizon: 49 * 3600)
        let urls = entries.map { snap.daisyModel(now: $0, shelf: shelf()).tapURL.absoluteString }
        XCTAssertEqual(urls, ["lefty://daisy/fixb", "lefty://daisy/fixc", "lefty://daisy/fixd", "lefty://daisy/fixa",
                              "lefty://daisy/fixb", "lefty://daisy/fixc", "lefty://daisy/fixd"])
        // This slot's file not fetched yet: the link follows the photo drawn, the one before.
        XCTAssertEqual(snap.daisyModel(now: now, shelf: shelf(hidden: ["fixb"])).tapURL.absoluteString, "lefty://daisy/fixa")
    }

    func testEmptyAndDownStatesOpenTheAppPlainly() {
        for name in ["daisy_none", "daisy_off", "daisy_missing_file", "all_down", "real_starting"] {
            let (snap, now) = Fixtures.snapshot(name)
            XCTAssertEqual(snap.daisyModel(now: now, shelf: shelf()).tapURL, LeftyLinkTarget.app, name)
        }
        let (snap, _) = Fixtures.snapshot("default")
        XCTAssertEqual(snap.daisyModel(now: at("2026-12-03T06:00:00-05:00"), shelf: shelf()).tapURL, LeftyLinkTarget.app,
                       "nothing has started yet")
        XCTAssertEqual(Snapshot().daisyModel(now: Date(), shelf: shelf(), configured: false).tapURL, LeftyLinkTarget.app)
    }

    func testLinkParsing() {
        XCTAssertEqual(LeftyLinkTarget.daisy("fixa")?.absoluteString, "lefty://daisy/fixa")
        XCTAssertNil(LeftyLinkTarget.daisy("../x"))
        XCTAssertNil(LeftyLinkTarget.daisy("ABC"))
        XCTAssertEqual(LeftyLinkTarget.daisyID(of: URL(string: "lefty://daisy/6a05697605d02c6b")!), "6a05697605d02c6b")
        XCTAssertEqual(LeftyLinkTarget.daisyID(of: LeftyLinkTarget.daisy("fixa")!), "fixa")
        for bad in ["lefty://daisy/", "lefty://daisy", "lefty://daisy/a/b", "lefty://daisy/ABC", "lefty://daisy/a.b",
                    "lefty://app", "lefty://open?to=https://example.com", "https://daisy/fixa", "lefty://photo/fixa",
                    "lefty://daisy/" + String(repeating: "a", count: 41)] {
            XCTAssertNil(LeftyLinkTarget.daisyID(of: URL(string: bad)!), bad)
        }
        // The other links are not taken for the viewer.
        XCTAssertNil(LeftyLinkTarget.target(of: URL(string: "lefty://daisy/fixa")!))
    }

    // MARK: The matcher

    struct FakeLibrary: PhotoLibraryLookup {
        var cloud: [String: String] = [:]
        var all: [LibraryPhoto] = []
        func localID(forCloudID cloudID: String) -> String? { cloud[cloudID] }
        func photos(createdFrom from: Date, to: Date) -> [LibraryPhoto] {
            all.filter { ($0.created.map { $0 >= from && $0 < to }) ?? false }
        }
    }

    private let t = at("2026-10-22T16:41:07-04:00")
    private func asset(cloud: String? = nil, taken: Date?, name: String? = "IMG_4127.JPG", w: Int? = 1600, h: Int? = 1200) -> Daisy.Asset {
        Daisy.Asset(uuid: "U", cloudID: cloud, takenAt: taken, filename: name, width: w, height: h)
    }
    private func lp(_ id: String, _ dt: TimeInterval, _ name: String?, _ w: Int = 1600, _ h: Int = 1200) -> LibraryPhoto {
        LibraryPhoto(localID: id, created: t.addingTimeInterval(dt), filename: name, width: w, height: h)
    }

    func testFoundByCloudID() {
        let lib = FakeLibrary(cloud: ["C1": "L-cloud"], all: [lp("L-time", 0.4, "IMG_4127.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(cloud: "C1", taken: t), in: lib), .found(localID: "L-cloud", how: .cloudID))
    }

    func testACloudIDThatDoesNotResolveFallsBackToTheTime() {
        let lib = FakeLibrary(cloud: [:], all: [lp("L-time", 0.4, "IMG_4127.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(cloud: "C1", taken: t), in: lib), .found(localID: "L-time", how: .time))
    }

    func testFoundByTimeAloneAndWithinTheSecond() {
        // The hub's time is cut to the second; the phone's has the fraction.
        let lib = FakeLibrary(all: [lp("L1", 0.73, nil), lp("far", 5, "IMG_4127.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t, name: nil, w: nil, h: nil), in: lib), .found(localID: "L1", how: .time))
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: lib), .found(localID: "L1", how: .time),
                       "name unknown on the phone, size agrees")
    }

    func testAnAmbiguousTimeIsResolvedByFileNameThenSize() {
        let lib = FakeLibrary(all: [lp("a", 0.1, "IMG_4126.JPG"), lp("b", 0.2, "IMG_4127.JPG", 1200, 1600), lp("c", 0.3, "IMG_4128.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: lib), .found(localID: "b", how: .time),
                       "the name wins; a size turned on its side still agrees")
        let sizes = FakeLibrary(all: [lp("a", 0.1, nil, 4032, 3024), lp("b", 0.2, nil, 1600, 1200)])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: sizes), .found(localID: "b", how: .time))
        // Same name and size twice (a duplicate import): the closest in time, every time.
        let dup = FakeLibrary(all: [lp("z", 0.9, "IMG_4127.JPG"), lp("y", 0.1, "IMG_4127.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: dup), .found(localID: "y", how: .time))
        let tie = FakeLibrary(all: [lp("q", 0.5, "IMG_4127.JPG"), lp("p", 0.5, "IMG_4127.JPG")])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: tie), .found(localID: "p", how: .time))
    }

    func testNotFound() {
        // Only a photo that contradicts both the name and the size in that second: not hers.
        let other = FakeLibrary(all: [lp("x", 0.2, "IMG_9999.HEIC", 4032, 3024)])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: other), .notFound)
        // Edited (new size) but the same name: still hers.
        let edited = FakeLibrary(all: [lp("e", 0.2, "IMG_4127.JPG", 1200, 900)])
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: edited), .found(localID: "e", how: .time))
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: FakeLibrary()), .notFound, "empty library")
        XCTAssertEqual(OriginalMatcher.match(asset(taken: t), in: FakeLibrary(all: [lp("late", 2.5, "IMG_4127.JPG")])), .notFound)
        XCTAssertEqual(OriginalMatcher.match(asset(cloud: "C9", taken: nil), in: FakeLibrary(all: [lp("a", 0, "IMG_4127.JPG")])),
                       .notFound, "no time and the cloud id is not here")
        XCTAssertEqual(OriginalMatcher.match(nil, in: FakeLibrary(all: [lp("a", 0, "IMG_4127.JPG")])), .notFound)
    }

    // MARK: The viewer's words

    func testViewerPhotoAndTakenLine() {
        let (snap, _) = Fixtures.snapshot("default")
        XCTAssertEqual(DaisyViewerLogic.photo("fixa", in: snap.state.daisy)?.asset?.filename, "IMG_4127.JPG")
        XCTAssertNil(DaisyViewerLogic.photo("nope", in: snap.state.daisy))
        let a = DaisyViewerLogic.photo("fixa", in: snap.state.daisy)!.asset!
        XCTAssertEqual(DaisyViewerLogic.takenLine(exact: a.takenAt, day: "2026-10-22", timeZone: a.takenAtZone!),
                       "Taken Oct 22, 2026 at 4:41 PM")
        XCTAssertEqual(DaisyViewerLogic.takenLine(exact: nil, day: "2025-07-04", timeZone: newYork), "Taken Jul 4, 2025")
        XCTAssertNil(DaisyViewerLogic.takenLine(exact: nil, day: nil, timeZone: newYork))
    }

    func testNotesAreShortAndPlain() {
        for n in [OriginalNote.noAccess, .limited, .notOnPhone, .loadFailed, .noCopy] {
            XCTAssertFalse(n.text.contains("\u{2014}"), n.text)
            XCTAssertFalse(n.text.contains("\u{2013}"), n.text)
            XCTAssertLessThanOrEqual(n.text.count, 60, n.text)
        }
    }
}
