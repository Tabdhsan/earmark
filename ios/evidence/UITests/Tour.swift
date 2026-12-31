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
        openPlayer(); Thread.sleep(forTimeInterval: 1.5)
        shot("player")
        frame("chapters button", app.buttons["Chapters"])
        app.buttons["Chapters"].firstMatch.tap(); shot("chapters")
    }

    private func chapterRow(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'Starts at'", title)).firstMatch
    }

    private func openPlayer() {
        // The mini player's title shows the book; the last match is the one in the mini player.
        let titles = app.staticTexts.matching(identifier: "Saltwater Road").allElementsBoundByIndex + app.staticTexts.matching(identifier: "No Chapters Here").allElementsBoundByIndex
        titles.filter { $0.isHittable }.max { $0.frame.minY < $1.frame.minY }?.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 5), "player opened")
        Thread.sleep(forTimeInterval: 1)
    }

    private func expectChapter(_ title: String, _ n: Int, _ why: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "\(why): title should be \(title)")
        XCTAssertTrue(app.staticTexts["Chapter \(n) of 12"].exists, "\(why): should be chapter \(n)")
    }

    /// Book page -> tap a chapter -> player -> chapter view -> next -> both scrubbers.
    func test2ChapterFlow() {
        signIn()
        openBook("Saltwater Road")
        XCTAssertTrue(app.staticTexts["12 chapters"].waitForExistence(timeout: 10))
        app.swipeUp()
        chapterRow("Salt and Rope").tap()
        Thread.sleep(forTimeInterval: 4)
        shot("detail-playing")
        openPlayer()
        expectChapter("Salt and Rope", 6, "chapter tapped on the book page")
        shot("player")
        for b in ["Chapters", "Previous chapter", "Next chapter"] { frame(b, app.buttons[b]); XCTAssertTrue(app.buttons[b].isHittable) }
        app.buttons["Next chapter"].tap()
        expectChapter("Northbound", 7, "next chapter")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Northbound'")).firstMatch.tap()
        // The book page behind the sheet has the same rows; the chapter view is the List.
        let fog = app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Fog, Starts at'")).firstMatch
        XCTAssertTrue(fog.waitForExistence(timeout: 5)); shot("chapters")
        fog.tap()
        Thread.sleep(forTimeInterval: 1)
        expectChapter("Fog", 9, "chapter picked in the chapter view")

        let bar = app.descendants(matching: .any).matching(identifier: "Book position").firstMatch
        XCTAssertTrue(bar.exists); frame("book bar", bar)
        print("NOTE book value before \(bar.value ?? "-")")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        expectChapter("Fog", 9, "a stray tap on the book bar does nothing")
        // A vertical swipe that starts on the bar must not move the book.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: -3)))
        Thread.sleep(forTimeInterval: 1)
        expectChapter("Fog", 9, "a vertical swipe on the book bar does nothing")
        // Fog starts at 1780 s of 2700; 50% of the bar back is about 430 s: A Letter Arrives.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1)
        print("NOTE book value after \(bar.value ?? "-")")
        expectChapter("A Letter Arrives", 3, "dragging the book bar back")

        let slider = app.sliders["Chapter position"]
        XCTAssertTrue(slider.exists); frame("chapter slider", slider)
        slider.adjust(toNormalizedSliderPosition: 0.8)
        Thread.sleep(forTimeInterval: 1)
        print("NOTE chapter value after 80% \(slider.value ?? "-"); book \(bar.value ?? "-")")
        expectChapter("A Letter Arrives", 3, "chapter slider stays in its chapter")
        shot("player-scrubbed")
    }

    /// No chapters, a very long title, landscape.
    func test3Edges() {
        signIn()
        openBook("No Chapters Here")
        XCTAssertFalse(app.staticTexts["0 chapters"].exists)
        app.buttons["Play"].firstMatch.tap(); Thread.sleep(forTimeInterval: 4)
        openPlayer(); shot("no-chapters")
        XCTAssertTrue(app.sliders["Book position"].exists)
        XCTAssertFalse(app.buttons["Chapters"].isEnabled)
        // Close the player, go back, and open a second book straight at a chapter in the same file number.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.12)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.95)))
        Thread.sleep(forTimeInterval: 1)
        app.navigationBars.buttons.firstMatch.tap(); Thread.sleep(forTimeInterval: 1)
        openBook("Saltwater Road"); app.swipeUp()
        chapterRow("Lighthouse Keeper").tap(); Thread.sleep(forTimeInterval: 4)
        openPlayer(); shot("long-title")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2); shot("landscape")
        frame("landscape chapters", app.buttons["Chapters"]); frame("landscape next", app.buttons["Next chapter"])
        XCUIDevice.shared.orientation = .portrait
    }
}
