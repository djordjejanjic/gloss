import XCTest

/// Downloads a small file in place of the model. Start `Tools/file-server.py <file>` first, with a file of 120000000 bytes,
/// and give its SHA-256 in TEST_RUNNER_DIGEST.
final class DownloadTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["DIGEST"] == nil, "Set TEST_RUNNER_DIGEST.")
    }

    @MainActor
    func testDownload() throws {
        let app = XCUIApplication()
        let e = ProcessInfo.processInfo.environment
        app.launchArguments = ["-engine", "local", "-modelSource", "http://127.0.0.1:8766/model", "-modelBytes", "120000000", "-modelDigest", e["DIGEST"]!]
        app.launch()
        func show(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
        for _ in 0..<4 where !app.buttons["Download"].isHittable { app.swipeUp() }
        show("missing")
        app.buttons["Download"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        sleep(8); show("downloading")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Continue the download"].waitForExistence(timeout: 10)); show("paused")
        app.buttons["Continue the download"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        // The download must go on while Gloss is closed.
        sleep(5); XCUIDevice.shared.press(.home); sleep(4); app.terminate(); sleep(2); app.launch()
        for _ in 0..<4 where !(app.buttons["Pause"].isHittable || app.buttons["Continue the download"].isHittable) { app.swipeUp() }
        sleep(4); show("after a new start")
        if app.buttons["Continue the download"].exists { app.buttons["Continue the download"].tap() }
        XCTAssertTrue(app.buttons["Remove"].waitForExistence(timeout: 60)); show("ready")
        app.buttons["Remove"].tap(); sleep(2); show("remove")
        app.buttons.matching(identifier: "Remove").allElementsBoundByIndex.last!.tap()
        XCTAssertTrue(app.buttons["Download"].waitForExistence(timeout: 10)); show("removed")
    }

    /// A file with other contents must not be used.
    @MainActor
    func testDamagedDownload() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-engine", "local", "-modelSource", "http://127.0.0.1:8766/model", "-modelBytes", "120000000", "-modelDigest", "wrong"]
        app.launch()
        for _ in 0..<4 where !app.buttons["Download"].isHittable { app.swipeUp() }
        app.buttons["Download"].tap()
        XCTAssertTrue(app.staticTexts["The download was damaged. Download the model again."].waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["Download"].exists)
    }
}
