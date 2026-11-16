import XCTest

@MainActor
final class LocalProfileUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing", "-profile-test-session", UUID().uuidString] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.account.title"].waitForExistence(timeout: 10))
        return app
    }
    private func edit(_ app: XCUIApplication) {
        let button = app.buttons["account.profile.edit"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isEnabled)
        button.tap()
        XCTAssertTrue(app.textFields["profile.name"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.diary"].exists)
    }
    private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
    private func appendName(_ text: String, _ app: XCUIApplication) {
        let field = app.textFields["profile.name"]
        reveal(field, app)
        field.tap(); field.typeText(text + "\n")
    }
    private func screenshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testSaveDiscardKeepEditingAndRelaunch() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Local test profile"].exists)
        XCTAssertFalse(app.staticTexts["gordon@example.com"].exists)
        edit(app)
        XCTAssertFalse(app.buttons["profile.save"].isEnabled)
        screenshot("APP095-Profile-Initial", app)
        appendName(" Test", app)
        let savedName = app.textFields["profile.name"].value as! String
        reveal(app.buttons["profile.save"], app); app.buttons["profile.save"].tap()
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["account.profile.name"].label, savedName)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["account.profile.name"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["account.profile.name"].label, savedName)
        edit(app); appendName(" Unsaved", app)
        let draft = app.textFields["profile.name"].value as! String
        app.buttons["profile.back"].tap()
        XCTAssertTrue(app.buttons["profile.keep"].waitForExistence(timeout: 3))
        screenshot("APP095-Profile-Discard", app)
        app.buttons["profile.keep"].tap()
        XCTAssertTrue(app.textFields["profile.name"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["profile.name"].value as? String, draft)
        app.buttons["profile.back"].tap()
        XCTAssertTrue(app.buttons["profile.discard"].waitForExistence(timeout: 3))
        app.buttons["profile.discard"].tap()
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["account.profile.name"].label, savedName)
        edit(app); appendName(" Not persisted", app)
        app.terminate(); app.launch(); edit(app)
        XCTAssertEqual(app.textFields["profile.name"].value as? String, savedName)
    }

    func testSaveFailureKeepsDraftAndRetryWorks() {
        let app = launch(extra: ["-profile-fail-save"])
        edit(app); appendName(" Retry", app)
        let draft = app.textFields["profile.name"].value as! String
        reveal(app.buttons["profile.save"], app); app.buttons["profile.save"].tap()
        XCTAssertTrue(app.staticTexts["profile.save.failed"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["profile.name"].value as? String, draft)
        screenshot("APP095-Profile-Save-Failed", app)
        app.buttons["profile.save"].tap()
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["account.profile.name"].label, draft)
    }

    func testLoadFailureDoesNotPermitOverwriteAndRetryRecovers() {
        let app = launch(extra: ["-profile-fail-load"])
        XCTAssertTrue(app.buttons["account.profile.retry"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["account.profile.edit"].isEnabled)
        screenshot("APP095-Profile-Load-Failed", app)
        app.buttons["account.profile.retry"].tap()
        let enabled = NSPredicate(format: "enabled == true")
        expectation(for: enabled, evaluatedWith: app.buttons["account.profile.edit"])
        waitForExpectations(timeout: 5)
        edit(app)
        XCTAssertEqual(app.textFields["profile.name"].value as? String, "Gordon")
        app.buttons["profile.back"].tap()
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["profile.discard"].exists)
    }

    func testAvatarLongPressEntryStillWorks() {
        let app = launch()
        let avatar = app.descendants(matching: .any).matching(identifier: "account.profile.avatar").firstMatch
        XCTAssertTrue(avatar.waitForExistence(timeout: 3))
        avatar.press(forDuration: 1.5)
        XCTAssertTrue(app.staticTexts["profile.test.internal"].waitForExistence(timeout: 4))
    }

    func testSystemPhotoPickerCancelKeepsEditorUsable() {
        let app = launch()
        edit(app)
        app.buttons["profile.avatar.choose"].tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), app.debugDescription)
        cancel.tap()
        XCTAssertTrue(app.textFields["profile.name"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.save"].isEnabled)
        appendName(" After picker", app)
        reveal(app.buttons["profile.save"], app)
        XCTAssertTrue(app.buttons["profile.save"].isEnabled)
        app.buttons["profile.save"].tap()
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 5))
    }
}
