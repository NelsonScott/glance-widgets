import XCTest

/// Real WidgetKit, on the simulator's Home Screen: the seven widgets are added through the system's own widget
/// picker, photographed as the system draws them (container background, margins, corner mask), switched to the
/// tinted look, and a scene button is pressed, which must reach the hub. The hub is the fake one (ios/qa/fake_hub.py):
/// nothing real is switched. Run by `ios/scripts/ios-sim.sh widgets`.
final class WidgetHomeScreenTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shots = URL(fileURLWithPath: "/tmp/glance-sim-qa/widgets")
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private let appName = "Glance"

    override func setUp() {
        continueAfterFailure = false
        if let dir = env["LEFTY_SHOTS"] { shots = URL(fileURLWithPath: dir) }
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
    }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: shots.appendingPathComponent(name + ".png"))
    }

    private func dump(_ name: String) {
        try? springboard.debugDescription.write(to: shots.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
    }

    private func pause(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }

    /// Point the app at the fake hub and let it fetch once, so the widgets have a state to draw.
    private func setUpApp(scenario: String) {
        let app = XCUIApplication()
        app.launchEnvironment = [
            "LEFTY_SETUP_SERVER": env["LEFTY_SETUP_SERVER"] ?? "http://127.0.0.1:18493",
            "LEFTY_SETUP_TOKEN": env["LEFTY_SETUP_TOKEN"] ?? "mock-token-not-secret",
            "LEFTY_SCENARIO": scenario,
            "LEFTY_QA_CLOCK": "1",
            "LEFTY_RESET": "1",
        ]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["status-today"].waitForExistence(timeout: 15), "the app reached the hub")
        pause(1)
        shot("00-app")
    }

    private func goHome() {
        XCUIDevice.shared.press(.home)
        pause(1)
        XCUIDevice.shared.press(.home)
        pause(1)
    }

    /// Hold the Home Screen until the icons jiggle; returns the Edit button. On a page with no empty spot the hold
    /// lands on a widget and opens its menu instead: Edit Home Screen there does the same.
    private func startEditing() -> XCUIElement {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78)).press(forDuration: 1.6)
        let edit = springboard.buttons["Edit"]
        if edit.waitForExistence(timeout: 4) { return edit }
        let viaMenu = springboard.buttons["Edit Home Screen"]
        if viaMenu.waitForExistence(timeout: 2) { viaMenu.tap() }
        _ = edit.waitForExistence(timeout: 5)
        return edit
    }

    /// Edit > Add Widget.
    private func openWidgetPicker() {
        let edit = startEditing()
        if !edit.exists { dump("fail-no-edit"); shot("fail-no-edit") }
        XCTAssertTrue(edit.exists, "the Home Screen is in edit mode")
        edit.tap()
        let add = springboard.buttons["Add Widget"]
        if !add.waitForExistence(timeout: 5) { dump("fail-no-add-widget"); shot("fail-no-add-widget") }
        add.tap()
        pause(1.5)
        dump("picker-open"); shot("picker-open")
    }

    /// Add the app's widget on page `page` of its picker (bundle order: Today, Home scenes, TV, Reading, Out this
    /// week, Daisy, Use it or lose it).
    private func addWidget(page: Int, name: String) {
        openWidgetPicker()
        // The picker lists every app that has widgets. Glance is found by its row; if the list is long, by search.
        let row = springboard.cells[appName].firstMatch
        if !(row.waitForExistence(timeout: 8) && row.isHittable) {
            let search = springboard.searchFields["Search Widgets"].firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5), "the widget picker is open")
            search.tap()
            search.typeText(appName)
            pause(1.5)
        }
        if !row.waitForExistence(timeout: 5) { dump("fail-no-app-row"); shot("fail-no-app-row") }
        XCTAssertTrue(row.exists, "\(appName) is in the widget picker")
        row.tap()
        pause(1.5)
        for _ in 0..<page {
            springboard.swipeLeft()
            pause(0.8)
        }
        shot("picker-\(page)-\(name)")
        if page == 0 { dump("picker-app") }
        // The sheet's button is labelled " Add Widget" (its plus glyph is the space).
        let add = springboard.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "Add Widget")).firstMatch
        if !add.waitForExistence(timeout: 5) { dump("fail-no-add-button"); shot("fail-no-add-button") }
        add.tap()
        pause(1.5)
        // A phone with a Home button has no Done button: the Home button ends the edit.
        let done = springboard.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) { done.tap() } else { XCUIDevice.shared.press(.home) }
        pause(2.5)
    }

    /// The fake hub's request log: one JSON object per line.
    private func hubRequests() -> [String] {
        let path = env["LEFTY_HUB_LOG"] ?? "/tmp/glance-sim-qa/hub.log"
        return ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// Press a widget button and wait until the hub has been asked for `path`.
    private func press(_ label: String, reaches path: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = springboard.buttons[label].firstMatch
        if !button.waitForExistence(timeout: 8) { dump("fail-no-button-\(label)"); shot("fail-no-button-\(label)") }
        XCTAssertTrue(button.exists, "the widget has a \(label) button", file: file, line: line)
        button.tap()
        let asked = "\"POST\", \"path\": \"\(path)\""
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline, !hubRequests().contains(where: { $0.contains(asked) }) { pause(0.5) }
        XCTAssertTrue(hubRequests().contains { $0.contains(asked) }, "pressing \(label) sent POST \(path) to the hub", file: file, line: line)
    }

    /// Edit > Customize > Tinted: the system's one-color mode, where a widget draws with opacity only.
    private func setIconStyle(_ style: String) {
        let edit = startEditing()
        XCTAssertTrue(edit.exists, "the Home Screen is in edit mode")
        edit.tap()
        let customize = springboard.buttons["Customize"]
        if !customize.waitForExistence(timeout: 5) { dump("fail-no-customize"); shot("fail-no-customize") }
        customize.tap()
        pause(1.5)
        let pick = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", style)).firstMatch
        if !pick.waitForExistence(timeout: 5) { dump("fail-no-style-\(style)"); shot("fail-no-style-\(style)") }
        XCTAssertTrue(pick.exists, "the Customize sheet offers \(style)")
        pick.tap()
        pause(1.5)
        // Out of the sheet: a tap on the wallpaper above it.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        pause(2)
    }

    /// Demo mode with no hub: the app copies the demo data into the App Group, the widget extension draws it and its
    /// buttons change only the demo. Nothing may reach any hub. Run by `ios-sim.sh widgets` with this test named and
    /// the fake hub stopped or watched: `scripts/ios-sim.sh widgets LeftyUITests/WidgetHomeScreenTests/testDemoWithNoHub`.
    func testDemoWithNoHub() {
        let before = hubRequests().count
        let app = XCUIApplication()
        app.launchEnvironment = ["LEFTY_DEMO": "1", "LEFTY_RESET": "1"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["status-today"].waitForExistence(timeout: 15), "demo data in the app")
        pause(1)
        shot("demo-00-app")
        goHome()
        addWidget(page: 0, name: "today")
        XCTAssertTrue(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Book Club Social")).firstMatch
                        .waitForExistence(timeout: 12), "the Today widget draws the demo event")
        shot("demo-10-today")
        addWidget(page: 1, name: "scenes")
        let movie = springboard.buttons["Movie Night"].firstMatch
        XCTAssertTrue(movie.waitForExistence(timeout: 8), "the scenes widget has its buttons")
        movie.tap()
        XCTAssertTrue(springboard.buttons["Movie Night, on"].waitForExistence(timeout: 12), "a demo press redraws the widget")
        pause(1)
        shot("demo-20-pressed")
        dump("demo-20-home")
        XCTAssertEqual(hubRequests().count, before, "demo mode never asks a hub")
    }

    func testWidgetsOnTheHomeScreen() {
        setUpApp(scenario: env["LEFTY_SCENARIO"] ?? "default")
        goHome()

        addWidget(page: 0, name: "today")
        shot("10-added-today")

        addWidget(page: 1, name: "scenes")
        shot("11-added-scenes")
        // A scene button must reach the hub through its App Intent, and the widget must redraw from the answer.
        press("Movie Night", reaches: "/v1/scenes/movie_night/run")
        XCTAssertTrue(springboard.buttons["Movie Night, on"].waitForExistence(timeout: 12), "the widget shows Movie Night as on")
        pause(1)
        shot("21-pressed-movie-night")
        press("All lights off", reaches: "/v1/lights/off")
        pause(3)
        shot("22-pressed-all-off")

        addWidget(page: 2, name: "tv")
        shot("12-added-tv")
        press("Volume up", reaches: "/v1/tv/vol_up")
        pause(3)
        shot("23-pressed-volume-up")
        press("Turn the TV off", reaches: "/v1/tv/power_off")
        XCTAssertTrue(springboard.buttons["Turn the TV on"].waitForExistence(timeout: 12), "with the TV off, only Turn on is offered")
        pause(1)
        shot("24-pressed-tv-off")

        addWidget(page: 3, name: "reading")
        shot("13-added-reading")

        addWidget(page: 4, name: "out")
        shot("14-added-out")
        addWidget(page: 5, name: "daisy")
        shot("15-added-daisy")
        addWidget(page: 6, name: "expiring")
        shot("16-added-expiring")
        dump("20-home")
        // Daisy's photos came from the hub through HubSync into the App Group (the widget only reads files).
        let photoGets = hubRequests().filter { $0.contains("\"GET\", \"path\": \"/v1/daisy/photo/") }
        XCTAssertFalse(photoGets.isEmpty, "the photos were fetched from the hub")
        XCTAssertTrue(photoGets.allSatisfy { $0.contains("\"status\": 200") }, "every photo GET was answered")

        // Tinted: every page that holds one of the widgets.
        setIconStyle("Tinted")
        shot("30-tinted-page1")
        dump("30-tinted")
        springboard.swipeLeft(); pause(1.5); shot("31-tinted-page2")
        springboard.swipeLeft(); pause(1.5); shot("32-tinted-page3")
        springboard.swipeLeft(); pause(1.5); shot("33-tinted-page4")
        springboard.swipeLeft(); pause(1.5); shot("34-tinted-page5")
        for _ in 0..<4 { springboard.swipeRight(); pause(1) }
        setIconStyle("Light")
        shot("40-light-again")
    }
}
