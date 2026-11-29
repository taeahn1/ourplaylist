import XCTest

/// Walks through the main screens and saves PNGs to $SCREENSHOT_DIR (default /tmp/shots).
final class ScreenshotTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? "/tmp/shots"

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 180
    }

    func shot(_ app: XCUIApplication, _ name: String, wait: Double = 0.9) {
        Thread.sleep(forTimeInterval: wait)
        let png = app.screenshot().pngRepresentation
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    func tap(_ e: XCUIElement, _ file: StaticString = #filePath, _ line: UInt = #line) {
        XCTAssert(e.waitForExistence(timeout: 6), "missing \(e)", file: file, line: line)
        e.tap()
    }

    func testOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset"]
        app.launch()
        shot(app, "01_welcome", wait: 1.5)
        tap(app.buttons["onboardingNext"])
        tap(app.buttons["app-youtube"])
        shot(app, "02_app")
        tap(app.buttons["onboardingNext"])
        tap(app.buttons["emoji-🐻"])
        shot(app, "03_emoji")
        tap(app.buttons["onboardingNext"])
        shot(app, "04_kind")
        tap(app.buttons["onboardingNext"])
        shot(app, "05_first_playlist", wait: 1.5)
    }

    func testBrowse() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset", "-onboarded"]
        app.launch()
        shot(app, "10_home", wait: 3)
        app.swipeUp()
        shot(app, "10b_home_scrolled", wait: 1)
        app.swipeDown()
        tap(app.buttons["space-s1"])
        shot(app, "11_space")
        tap(app.buttons["inviteButton"])
        shot(app, "12_invite", wait: 1.2)
        app.swipeDown(velocity: .fast)
        tap(app.buttons["newPlaylist"])
        shot(app, "13_new_playlist")
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 0.4)
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 0.6)
        tap(app.buttons["playlist-p1"])
        shot(app, "14_playlist")
        tap(app.buttons["playlistMenu"])
        shot(app, "14b_menu", wait: 0.8)
        tap(app.buttons["Edit playlist"])
        shot(app, "14c_edit", wait: 1.2)
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 0.8)
        app.swipeUp()
        shot(app, "15_playlist_scrolled", wait: 0.6)
        app.swipeDown()
        tap(app.scrollViews.buttons.containing(.staticText, identifier: "Last Train Home").firstMatch)
        shot(app, "16_song", wait: 1.2)
        app.swipeDown(velocity: .fast)
        tap(app.buttons["addButton"])
        let s = app.textFields["searchField"]
        XCTAssert(s.waitForExistence(timeout: 4))
        s.typeText("IU")
        Thread.sleep(forTimeInterval: 3)
        shot(app, "17_search")
        tap(app.scrollViews.buttons.element(boundBy: 2))
        shot(app, "18_note")
        tap(app.buttons["confirmAdd"])
        shot(app, "19_added", wait: 1.2)
    }
}
