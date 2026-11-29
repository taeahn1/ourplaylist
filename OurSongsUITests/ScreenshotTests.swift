import XCTest

/// Walks through the main screens and saves PNGs to $SCREENSHOT_DIR (default /tmp/shots).
final class ScreenshotTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? "/tmp/shots"

    func shot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 0.8) // let springs settle
        let png = app.screenshot().pngRepresentation
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset"]
        app.launch()
        shot(app, "01_onboarding_who")
        app.buttons["emoji-🐻"].tap()
        app.buttons["다음"].tap()
        let f = app.textFields["codeField"]
        _ = f.waitForExistence(timeout: 3)
        f.typeText("0214")
        shot(app, "02_onboarding_code")
        app.buttons["시작하기"].tap()
        shot(app, "03_playlist")
    }

    func testAddAndDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset"]
        app.launch()
        app.buttons["다음"].tap()
        app.textFields["codeField"].typeText("0214")
        app.buttons["시작하기"].tap()

        app.buttons["addButton"].tap()
        let s = app.textFields["searchField"]
        _ = s.waitForExistence(timeout: 3)
        s.typeText("아이유")
        Thread.sleep(forTimeInterval: 2.5)
        shot(app, "04_search")
        let first = app.scrollViews.buttons.firstMatch
        if first.waitForExistence(timeout: 5) {
            first.tap()
            shot(app, "05_note")
            app.buttons["confirmAdd"].tap()
            shot(app, "06_added")
        }
        app.scrollViews.buttons.element(boundBy: 0).tap()
        shot(app, "07_detail")
        app.swipeDown(velocity: .fast)
        app.buttons["syncButton"].tap()
        shot(app, "08_sync")
    }
}
