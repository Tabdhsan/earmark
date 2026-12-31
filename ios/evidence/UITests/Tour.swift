import XCTest

/// Temporary evidence harness: photographs every screen in each pose.
final class Tour: XCTestCase {
    let app = XCUIApplication()
    var pose = ""

    override func setUp() async throws {
        continueAfterFailure = true
        _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:13999/reset")!)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        let dir = ProcessInfo.processInfo.environment["SHOTS"] ?? "/tmp/earmark-shots"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(pose)-\(name).png"))
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(pose)-\(name)-app.png"))
        print("NOTE \(pose) \(name) window=\(app.windows.firstMatch.frame) orientation=\(XCUIDevice.shared.orientation.rawValue)")
    }

    private func frame(_ label: String, _ e: XCUIElement) {
        if e.exists { print("NOTE \(pose) \(label) frame=\(e.frame) hittable=\(e.isHittable)") } else { print("NOTE \(pose) \(label) missing") }
    }

    private func setHinge(_ angle: Double) {
        guard let hinge = XCUIDevice.shared.hinge else { print("NOTE no hinge"); return }
        hinge.angle = .init(angle)
        Thread.sleep(forTimeInterval: 3)
        print("NOTE hinge now \(hinge.angle)")
    }

    private func launch() {
        app.launchArguments = ["-earmark.server", "http://127.0.0.1:13999"]
        app.launch()
        let user = app.textFields["Username"]
        if user.waitForExistence(timeout: 15) {
            shot("1-login")
            user.tap(); user.typeText("tester\n")
            app.buttons["Sign in"].tap()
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
        frame("play", app.buttons["Pause"]); frame("next", app.buttons["Next chapter"]); frame("bar", app.sliders.firstMatch)
        let chapters = app.buttons["Chapters"].firstMatch
        if chapters.exists && chapters.isHittable { chapters.tap(); shot("7-chapters") }
    }

    func testFolded() { pose = "folded"; setHinge(0); everyScreen() }
    func testOpen() { pose = "open"; setHinge(.pi); everyScreen() }
    func testUpright() {
        pose = "upright"; setHinge(.pi)
        XCUIDevice.shared.orientation = .landscapeLeft; Thread.sleep(forTimeInterval: 2)
        everyScreen()
    }
}
