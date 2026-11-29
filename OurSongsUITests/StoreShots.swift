import XCTest

/// Clean frames for App Store screenshots. Saves to $SCREENSHOT_DIR/store_*.png
final class StoreShots: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? "/tmp/shots"

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 240
        XCUIDevice.shared.orientation = .portrait
    }

    func shot(_ app: XCUIApplication, _ name: String, wait: Double = 2.5) {
        Thread.sleep(forTimeInterval: wait) // let artwork load and springs settle
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/store_\(name).png"))
    }

    func tap(_ e: XCUIElement) {
        XCTAssert(e.waitForExistence(timeout: 8), "missing \(e)")
        e.tap()
    }

    var lang: [String] {
        let l = ProcessInfo.processInfo.environment["STORE_LANG"] ?? "en"
        return ["-AppleLanguages", "(\(l))", "-AppleLocale", l == "ko" ? "ko_KR" : "en_US"]
    }

    func testStore() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-reset", "-onboarded"] + lang
        app.launch()
        shot(app, "7_home", wait: 4)
        tap(app.buttons["space-s1"])
        tap(app.buttons["playlist-p1"])
        shot(app, "1_playlist", wait: 4)
        tap(app.scrollViews.buttons.containing(.staticText, identifier: "Last Train Home").firstMatch)
        shot(app, "2_song", wait: 3)
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 0.8)
        tap(app.buttons["back"])
        shot(app, "3_space")
        tap(app.buttons["inviteButton"])
        shot(app, "4_invite", wait: 2)
        app.swipeDown(velocity: .fast)

        let welcome = XCUIApplication()
        welcome.launchArguments = ["-demo", "-reset"] + lang
        welcome.launch()
        shot(welcome, "0_welcome", wait: 2)
        tap(welcome.buttons["onboardingNext"])
        tap(welcome.buttons["app-apple"])
        shot(welcome, "5_apps", wait: 1.2)
    }
}
