import XCTest

/// Temporary evidence harness: photographs every screen in each pose.
final class Tour: XCTestCase {
    let app = XCUIApplication()
    var pose = ""

    override func setUp() async throws {
        continueAfterFailure = true
        _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:13999/reset")!)
    }

    /// Asks the mock server on the host, which can reach simctl.
    private func host(_ path: String) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:13999" + path)!) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 60)
    }

    private var panel = 1398 // pixel width of the lit panel

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        host("/shot/\(panel)/\(pose)-\(name)")
        print("NOTE \(pose) \(name) app=\(app.frame)")
    }

    private func frame(_ label: String, _ e: XCUIElement) {
        if e.exists { print("NOTE \(pose) \(label) frame=\(e.frame) hittable=\(e.isHittable)") } else { print("NOTE \(pose) \(label) missing") }
    }

    private func fold(_ degrees: Int) {
        host("/sim/set/\(degrees)"); panel = degrees > 20 ? 2007 : 1398
        Thread.sleep(forTimeInterval: 4)
    }

    private func turn(_ name: String) {
        for _ in 0..<2 { host("/sim/orient/\(name)"); Thread.sleep(forTimeInterval: 2) }
    }

    private func launch() {
        app.launchArguments = ["-earmark.server", "http://127.0.0.1:13999"]
        app.launch()
        let user = app.textFields["Username"]
        if user.waitForExistence(timeout: 15) {
            shot("1-login")
            user.tap(); user.typeText("tester\n")
            app.buttons["Sign in"].tap()
            if !app.staticTexts["All books"].waitForExistence(timeout: 20), app.buttons["Sign in"].exists { print("NOTE sign-in tapped again"); app.buttons["Sign in"].tap() }
        }
        XCTAssertTrue(app.staticTexts["All books"].waitForExistence(timeout: 20))
    }

    private func openPlayer() {
        app.staticTexts.matching(identifier: "Saltwater Road").allElementsBoundByIndex
            .filter { $0.isHittable }.max { $0.frame.minY < $1.frame.minY }?.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 5), "player opened")
    }

    private func everyScreen() {
        launch()
        shot("2-library")
        app.buttons["Feedback"].firstMatch.tap(); shot("3-feedback")
        app.buttons["Cancel"].firstMatch.tap(); Thread.sleep(forTimeInterval: 1)
        app.staticTexts["Saltwater Road"].firstMatch.tap(); Thread.sleep(forTimeInterval: 2)
        shot("4-book")
        app.buttons["Resume"].firstMatch.tap(); Thread.sleep(forTimeInterval: 3)
        app.swipeUp(); shot("5-book-scrolled")
        openPlayer(); shot("6-player")
        frame("play", app.buttons.matching(identifier: "Pause").allElementsBoundByIndex.last ?? app.buttons["Pause"].firstMatch); frame("next", app.buttons["Next chapter"].firstMatch); frame("bar", app.sliders.firstMatch)
        let chapters = app.buttons["Chapters"].firstMatch
        if chapters.exists && chapters.isHittable { chapters.tap(); shot("7-chapters") }
    }

    func testFolded() { pose = "folded"; everyScreen() }
    func testRegular() { pose = "regular"; panel = 0; everyScreen() }
    func testOpen() { pose = "open"; fold(180); everyScreen() }
    func testUpright() { pose = "upright"; fold(180); turn("landscape-left"); everyScreen() }

    /// After only: the list stays open on a pick, and folding with the player open keeps the player.
    func testFlow() {
        pose = "flow"; fold(180); launch()
        app.staticTexts["Saltwater Road"].firstMatch.tap(); Thread.sleep(forTimeInterval: 2)
        app.buttons["Resume"].firstMatch.tap(); Thread.sleep(forTimeInterval: 3)
        openPlayer()
        XCTAssertFalse(app.buttons["Chapters"].exists, "no Chapters button next to the list")
        let fog = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Fog, Starts at'")).firstMatch
        XCTAssertTrue(fog.waitForExistence(timeout: 5)); fog.tap(); shot("1-picked")
        XCTAssertTrue(app.staticTexts["Chapter 9 of 12"].exists); XCTAssertTrue(fog.exists, "list stays open")
        frame("play", app.buttons.matching(identifier: "Pause").allElementsBoundByIndex.last ?? app.buttons["Pause"].firstMatch); frame("fog row", fog)
        app.buttons["Close player"].tap(); Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.staticTexts["Chapter 9 of 12"].exists, "closes with the button"); shot("1b-closed")
        openPlayer()
        fold(110); shot("2-half-folded")
        fold(0); shot("3-folded")
        XCTAssertTrue(app.staticTexts["Chapter 9 of 12"].exists, "player survives folding")
        app.buttons["Chapters"].firstMatch.tap(); shot("4-folded-chapters")
        fold(180); shot("5-unfolded-again")
        XCTAssertFalse(app.buttons["Done"].exists, "chapter sheet closes when the panel shows")
        XCTAssertTrue(app.staticTexts["Chapter 9 of 12"].exists, "player still open after unfolding")
        turn("landscape-left"); shot("6-turned-upright")
        app.buttons["gearshape"].firstMatch.exists ? app.buttons["gearshape"].firstMatch.tap() : app.buttons["Settings"].firstMatch.tap()
        shot("7-settings"); fold(0); shot("8-folded-from-settings")
        XCTAssertTrue(app.staticTexts["Chapter 9 of 12"].exists, "player still open after turning")
    }

    /// Signs in and out five times and counts how often the first tap on Sign in is lost.
    func testLogin() {
        app.launchArguments = ["-earmark.server", "http://127.0.0.1:13999"]
        app.launch()
        for round in 1...5 {
            let user = app.textFields["Username"]
            guard user.waitForExistence(timeout: 20) else { return XCTFail("no login screen in round \(round)") }
            user.tap(); user.typeText("tester\n")
            print("NOTE round \(round) keyboard=\(app.keyboards.count) button=\(app.buttons["Sign in"].frame)")
            app.buttons["Sign in"].tap()
            var ok = app.staticTexts["All books"].waitForExistence(timeout: 12)
            print("NOTE round \(round) first tap \(ok ? "worked" : "LOST")")
            if !ok { app.buttons["Sign in"].tap(); ok = app.staticTexts["All books"].waitForExistence(timeout: 20) }
            XCTAssertTrue(ok)
            let menu = app.navigationBars.buttons.allElementsBoundByIndex.last ?? app.buttons.firstMatch
            menu.tap(); app.buttons["Sign out"].firstMatch.tap()
        }
    }
}
