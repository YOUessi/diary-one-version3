import XCTest

@MainActor
final class Nexleap1029SettingsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP117_DEVICE_PREVIEW_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP117_PREVIEW_LANGUAGE"] = "en"
        app.launchEnvironment["APP117_PREVIEW_APPEARANCE"] = "light"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 15))
        let splash = app.descendants(matching: .any).matching(identifier: "launch.splash").firstMatch
        let ready = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: splash)
        wait(for: [ready], timeout: 10)
        return app
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 { if element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testDeviceHasCompactStorageAndFourSlotDialWithoutSettingsGear() {
        let app = launch(); app.buttons["tab.device"].tap()
        XCTAssertFalse(app.buttons["device.settings.icon"].exists)
        XCTAssertFalse(app.buttons["device.settings.row"].exists)
        let dial = app.buttons["device.leftDial"]; reveal(dial, in: app)
        capture("1029-Device", app: app); dial.tap()
        XCTAssertTrue(app.buttons["device.dial.save"].waitForExistence(timeout: 4))
        for title in ["Photo", "15-second video", "30-second video", "Long video"] {
            XCTAssertTrue(app.staticTexts[title].exists)
        }
        XCTAssertTrue(app.segmentedControls["device.dial.duration"].exists)
        XCTAssertFalse(app.buttons["device.dial.save"].isEnabled, "An unchanged dial mapping must not be saved again.")
        capture("1029-Left-Dial", app: app)
        app.buttons["device.dial.close"].tap()
        XCTAssertTrue(app.buttons["device.leftDial"].waitForExistence(timeout: 4))
    }

    func testPreferencesChooseExistingInterestBeforeCustomText() {
        let app = launch(); app.buttons["tab.account"].tap()
        app.buttons["account.preferences"].tap()
        XCTAssertTrue(app.buttons["account.interest.fishing"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["account.preference.add"].exists)
        app.buttons["account.interest.fishing"].tap()
        XCTAssertTrue(app.buttons["account.interests.save"].isEnabled)
        capture("1029-Interest-Selection", app: app)
        app.buttons["account.interests.save"].tap()
        XCTAssertTrue(app.buttons["account.preferences"].waitForExistence(timeout: 4))
        app.buttons["account.preferences"].tap()
        XCTAssertTrue(app.buttons["account.interest.fishing"].isSelected)
        let search = app.textFields["account.interests.search"]
        search.tap(); search.typeText("Astrophotography")
        XCTAssertTrue(app.buttons["account.preference.add"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tab.account"].exists)
        app.buttons["account.preference.add"].tap()
        XCTAssertTrue(app.textFields["account.preference.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["account.preference.title"].value as? String, "Astrophotography")
        app.buttons["account.preference.cancel"].tap()
    }

    func testPaidPlanShowsPreviewWithoutChangingEntitlement() {
        let app = launch(); app.buttons["tab.account"].tap()
        let storage = app.buttons["account.storage"]; reveal(storage, in: app); storage.tap()
        XCTAssertTrue(app.buttons["account.storage.plan.monthly_500gb"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["US$5 / month"].exists)
        XCTAssertTrue(app.staticTexts["US$8 / month"].exists)
        capture("1029-Storage-Plans", app: app)
        app.buttons["account.storage.plan.monthly_500gb"].tap()
        XCTAssertTrue(app.staticTexts["This is a plan preview. No payment has been made and your storage plan has not changed."].waitForExistence(timeout: 3))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["account.storage.plan.free_60gb"].waitForExistence(timeout: 3))
    }
}
