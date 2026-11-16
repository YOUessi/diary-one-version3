import XCTest

@MainActor
final class APP118TabIconBUITests: XCTestCase {
    func testChosenFamilyOnEveryTabInLightAndDark() {
        continueAfterFailure = false
        for dark in [false, true] {
            let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
            app.launchEnvironment["APP118_STATUS_UI_SESSION"] = UUID().uuidString
            app.launchEnvironment["APP118_STATUS"] = "saved"
            app.launchEnvironment["APP118_LANGUAGE"] = "en"
            app.launchEnvironment["APP118_APPEARANCE"] = dark ? "dark" : "light"
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
            app.launch()
            XCTAssertTrue(app.buttons["tab.diary"].waitForExistence(timeout: 10))
            for tab in ["diary", "memory", "device", "account"] {
                let button = app.buttons["tab.\(tab)"]
                XCTAssertTrue(button.isHittable, app.debugDescription)
                button.tap()
                expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: button)
                waitForExpectations(timeout: 3)
                for other in ["diary", "memory", "device", "account"] where other != tab {
                    XCTAssertFalse(app.buttons["tab.\(other)"].isSelected)
                }
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "APP118-B-\(tab)-\(dark ? "Dark" : "Light")"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            app.terminate()
        }
    }
}
