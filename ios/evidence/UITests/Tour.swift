import XCTest

/// Temporary evidence harness: walks the chapter features like a user would.
final class Tour: XCTestCase {
    let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = true
        _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:13999/reset")!)
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let dir = ProcessInfo.processInfo.environment["SHOTS"] ?? "/tmp/earmark-shots"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func frame(_ label: String, _ e: XCUIElement) { if e.exists { print("NOTE \(label) frame=\(e.frame) hittable=\(e.isHittable) screen=\(app.frame.size)") } }

    private func signIn() {
        app.launchArguments = ["-earmark.server", "http://127.0.0.1:13999"]
        app.launch()
        let user = app.textFields["Username"]
        if user.waitForExistence(timeout: 15) {
            user.tap(); user.typeText("tester\n")
            app.buttons["Sign in"].tap()
        }
        XCTAssertTrue(app.staticTexts["All books"].waitForExistence(timeout: 20))
    }

    private func openBook(_ title: String) { app.staticTexts[title].firstMatch.tap(); Thread.sleep(forTimeInterval: 2) }

    /// Runs on the old and new UI: same views, for before/after pairs.
    func test1Compare() {
        signIn()
        openBook("Saltwater Road"); shot("detail")
        app.swipeUp(); shot("detail-scrolled")
        app.swipeDown()
        app.buttons["Resume"].firstMatch.tap(); Thread.sleep(forTimeInterval: 3)
        app.staticTexts["A Letter Arrives"].firstMatch.tap(); Thread.sleep(forTimeInterval: 1.5)
        shot("player")
        frame("chapters button", app.buttons["Chapters"])
        app.buttons["Chapters"].firstMatch.tap(); shot("chapters")
    }
}
