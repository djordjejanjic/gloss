import XCTest

/// Drags a finger over a picture of a page. Set the pictures and the service with the environment of the test run.
final class PictureTests: XCTestCase {
    @MainActor
    private func open(_ picture: String, _ more: [String] = []) throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        let path = try XCTUnwrap(environment[picture], "Set TEST_RUNNER_\(picture) to the path of a picture.")
        let app = XCUIApplication()
        app.launchArguments = ["-picture", path, "-language", "sr-Latn", "-engine", "openAI",
                               "-openAIAddress", environment["SERVICE"] ?? "http://127.0.0.1:11434/v1",
                               "-openAIModel", environment["MODEL"] ?? "hy-mt3-7b"] + more
        app.launch()
        return app
    }

    @MainActor
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testDragShowsATranslationAboveTheWords() throws {
        let app = try open("LIGHT", ["-theme", "blue"])
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.445))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.475)))
        let bubble = app.staticTexts["translation"]
        XCTAssertTrue(bubble.waitForExistence(timeout: 30))
        sleep(4)
        keep("drag")
        XCTAssertLessThan(bubble.frame.maxY, app.frame.height * 0.45)
        // A tap on empty paper puts the bubble away.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        let isGone = bubble.waitForNonExistence(timeout: 3)
        keep("after the tap")
        XCTAssertTrue(isGone, "The bubble is still there: \(isGone ? "" : bubble.label)")
    }

    @MainActor
    func testATapPutsAnUnfinishedTranslationAway() throws {
        let app = try open("LIGHT")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.108))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.7)))
        let bubble = app.staticTexts["translation"]
        XCTAssertTrue(bubble.waitForExistence(timeout: 30))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        XCTAssertTrue(bubble.waitForNonExistence(timeout: 3))
        // Late pieces of the translation must not bring it back.
        XCTAssertFalse(bubble.waitForExistence(timeout: 3))
    }

    @MainActor
    func testTapTranslatesOneWord() throws {
        let app = try open("DARK", ["-theme", "yellow"])
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.201)).tap()
        XCTAssertTrue(app.staticTexts["translation"].waitForExistence(timeout: 30))
        sleep(2)
        keep("tap")
    }

    @MainActor
    func testSettingsShowWithoutAPicture() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Open Shortcuts"].waitForExistence(timeout: 10))
        keep("settings")
        app.swipeUp()
        keep("settings below")
    }
}
