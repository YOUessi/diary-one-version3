import XCTest

final class Device1023UITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func openDevice() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.device"].waitForExistence(timeout: 5))
        app.buttons["tab.device"].tap()
        XCTAssertTrue(app.staticTexts["screen.device.title"].waitForExistence(timeout: 3))
        return app
    }

    @MainActor
    func testDisconnectedDeviceShowsRealSettingsAndNoFabricatedSync() {
        let app = openDevice()
        XCTAssertTrue(app.buttons["device.settings.icon"].exists)
        XCTAssertTrue(app.buttons["device.connect"].exists)
        XCTAssertFalse(app.buttons["device.sync"].exists)
        XCTAssertFalse(app.staticTexts["Unavailable"].exists)
        app.buttons["device.connect"].tap()
        // SwiftUI Form is a native CollectionView on this deployment target;
        // assert that actual surface, not an assumed generic Other container.
        XCTAssertTrue(app.collectionViews["device.connection.information"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Device pairing is not connected in this app build. Your device remains disconnected; no pairing or sync has started."].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["device.connection.status"].waitForExistence(timeout: 3))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "APP116-Device-Disconnected"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testDeviceLocalNameCanCancelWithoutSaving() {
        let app = openDevice()
        app.buttons["device.settings.icon"].tap()
        XCTAssertTrue(app.buttons["device.settings.name"].waitForExistence(timeout: 3))
        app.buttons["device.settings.name"].tap()
        let field = app.textFields["device.name.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(" test")
        XCTAssertTrue(app.buttons["device.name.save"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Discard changes"].waitForExistence(timeout: 3))
        app.buttons["Keep editing"].tap()
        XCTAssertTrue(field.exists)
        app.buttons["Cancel"].tap()
        app.buttons["Discard changes"].tap()
        XCTAssertTrue(app.buttons["device.settings.name"].waitForExistence(timeout: 3))
    }
}
