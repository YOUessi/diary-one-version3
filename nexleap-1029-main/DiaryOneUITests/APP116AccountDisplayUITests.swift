import XCTest

@MainActor
final class APP116AccountDisplayUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing", "-profile-test-session", UUID().uuidString,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.account.title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["account.profile.edit"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["account.profile.edit"])
        waitForExpectations(timeout: 5)
        return app
    }

    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }

    func testAppearanceLanguagePersistAndDoNotChangeLocalProfile() {
        let app = launch()
        let originalName = app.staticTexts["account.profile.name"].label
        let appearance = app.buttons["account.appearance"]
        reveal(appearance, app: app)
        appearance.tap()
        let dark = app.buttons["account.appearance.dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 3))
        dark.tap()
        XCTAssertTrue(dark.isSelected)
        // iOS exposes the explicit .isModal AX container as an Alert.
        XCTAssertTrue(app.alerts["account.appearance.screen"].exists)
        XCTAssertTrue(app.buttons["account.appearance.close"].exists)
        // XCTest may enumerate underlying UIKit cells even when SwiftUI marks
        // them accessibilityHidden. Verify actual interaction exclusion here;
        // VoiceOver focus traversal remains a separate manual acceptance gate.
        XCTAssertFalse(app.buttons["account.profile.edit"].isHittable)
        XCTAssertFalse(app.buttons["tab.account"].isHittable)
        let darkShot = XCTAttachment(screenshot: app.screenshot())
        darkShot.name = "APP116-Appearance-Dark-EN"; darkShot.lifetime = .keepAlways; add(darkShot)
        app.buttons["account.appearance.close"].tap()
        let language = app.buttons["account.language"]
        reveal(language, app: app)
        language.tap()
        let chinese = app.buttons["account.language.zh-Hans"]
        XCTAssertTrue(chinese.waitForExistence(timeout: 3))
        chinese.tap()
        XCTAssertTrue(chinese.isSelected)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.account.title"].waitForExistence(timeout: 8))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["account.profile.edit"])
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.staticTexts["screen.account.title"].label, "我的")
        XCTAssertEqual(app.staticTexts["account.profile.name"].label, originalName)
        reveal(app.buttons["account.appearance"], app: app)
        app.buttons["account.appearance"].tap()
        XCTAssertTrue(app.buttons["account.appearance.dark"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["account.appearance.dark"].isSelected)
        let reopened = XCTAttachment(screenshot: app.screenshot())
        reopened.name = "APP116-Appearance-Dark-ZH-Relaunch"; reopened.lifetime = .keepAlways; add(reopened)
        app.buttons["account.appearance.light"].tap()
        XCTAssertTrue(app.buttons["account.appearance.light"].isSelected)
        app.buttons["account.appearance.close"].tap()
        reveal(app.buttons["account.language"], app: app)
        app.buttons["account.language"].tap()
        app.buttons["account.language.en"].tap()
        XCTAssertTrue(app.buttons["account.language.en"].isSelected)
    }
}
