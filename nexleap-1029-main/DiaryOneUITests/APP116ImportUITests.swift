import XCTest

final class APP116ImportUITests: XCTestCase {
    @MainActor
    func testSystemPickersCanOpenAndCancelWithoutImporting() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP116_IMPORT_UI_SESSION"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.device.title"].waitForExistence(timeout: 8))
        let entry = app.buttons["device.import.test"]
        for _ in 0..<5 where !entry.isHittable { app.swipeUp() }
        XCTAssertLessThanOrEqual(entry.frame.maxY, app.buttons["tab.device"].frame.minY)
        entry.tap()
        XCTAssertTrue(app.buttons["internal.import.photos"].waitForExistence(timeout: 3))
        for source in ["photos", "files"] {
            app.buttons["internal.import.\(source)"].tap()
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 8), app.debugDescription)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "APP116-System-\(source)-Picker"; shot.lifetime = .keepAlways; add(shot)
            cancel.tap()
            XCTAssertTrue(app.buttons["internal.import.files"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.staticTexts["internal.import.receipt"].exists,
                           "Cancelling a picker must not claim a successful import.")
            XCTAssertFalse(app.progressIndicators.firstMatch.exists)
        }
    }

    @MainActor
    func testBottomDeviceImportOpensLocalOnlySourceChoices() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP116_IMPORT_UI_SESSION"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.device.title"].waitForExistence(timeout: 8))
        let entry = app.buttons["device.import.test"]
        for _ in 0..<5 where !entry.isHittable { app.swipeUp() }
        XCTAssertTrue(entry.isHittable)
        XCTAssertLessThanOrEqual(entry.frame.maxY, app.buttons["tab.device"].frame.minY,
                                 "The import action must not be hidden underneath navigation.")
        entry.tap()
        XCTAssertTrue(app.buttons["internal.import.files"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.buttons["internal.import.photos"].exists)
        XCTAssertTrue(app.navigationBars["导入素材（测试）"].exists)
        XCTAssertFalse(app.buttons["Generate Memory"].exists)
        XCTAssertFalse(app.buttons["Upload"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "APP116-Local-Import-Choices-ZH"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["关闭"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["device.connection.status"].exists)
    }
}
