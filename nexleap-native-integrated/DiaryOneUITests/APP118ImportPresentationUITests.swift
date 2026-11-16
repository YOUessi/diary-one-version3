import XCTest

final class APP118ImportPresentationUITests: XCTestCase {
    @MainActor
    func testImportProgressIsAnExplainedInlineBar() {
        let app = launch(status: "importing")
        let banner = app.buttons["life.import.status"]
        XCTAssertTrue(banner.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(banner.label.contains("Importing media"), banner.label)
        XCTAssertTrue(banner.label.contains("2 of 5 items"), banner.label)
        XCTAssertTrue(app.progressIndicators["Local import progress"].exists)
        attach(app, name: "APP118-Importing-EN-Light")
    }

    @MainActor
    func testLocalImportStatesHaveNoUnexplainedSpinnerAndOpenDetails() {
        continueAfterFailure = false
        let cases = [
            ("saved", "Saved to this iPhone"),
            ("stored", "Media on this iPhone"),
            ("failed", "Import didn’t finish"),
            ("cancelled", "Import cancelled"),
            ("duplicates", "Already on this iPhone")
        ]
        for (state, title) in cases {
            let app = launch(status: state)
            let banner = app.buttons["life.import.status"]
            XCTAssertTrue(banner.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(banner.label.contains(title), banner.label)
            XCTAssertFalse(app.progressIndicators.firstMatch.exists)
            XCTAssertLessThan(banner.frame.maxY, app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH %@", "diary.day.")).firstMatch.frame.minY)
            attach(app, name: "APP118-\(state)-EN-Light")
            banner.tap()
            XCTAssertTrue(app.staticTexts["app118.import.details"].waitForExistence(timeout: 3))
            app.terminate()
        }
    }

    @MainActor
    func testChineseDarkStatusAndEmptyLibrary() {
        continueAfterFailure = false
        let app = launch(status: "stored", chinese: true, dark: true)
        let banner = app.buttons["life.import.status"]
        XCTAssertTrue(banner.waitForExistence(timeout: 8))
        XCTAssertTrue(banner.label.contains("本机已有素材"), banner.label)
        XCTAssertTrue(banner.label.contains("记忆生成服务尚未接入"), banner.label)
        XCTAssertTrue(app.staticTexts["今天"].exists)
        XCTAssertTrue(app.staticTexts["今天还没有生成记忆。"].exists)
        attach(app, name: "APP118-Stored-ZH-Dark")
        app.terminate()
        let empty = launch(status: "empty")
        XCTAssertTrue(empty.buttons["tab.diary"].waitForExistence(timeout: 8))
        XCTAssertFalse(empty.buttons["life.import.status"].exists)
        XCTAssertFalse(empty.progressIndicators.firstMatch.exists)
        attach(empty, name: "APP118-Empty-NoSpinner")
    }

    @MainActor
    func testSplashDoesNotReturnAfterBackgrounding() {
        let app = launch(status: "saved")
        XCTAssertTrue(app.buttons["life.import.status"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.otherElements["launch.splash"].exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["life.import.status"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.otherElements["launch.splash"].exists)
    }

    @MainActor private func launch(status: String, chinese: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP118_STATUS_UI_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP118_STATUS"] = status
        app.launchEnvironment["APP118_LANGUAGE"] = chinese ? "zh" : "en"
        app.launchEnvironment["APP118_APPEARANCE"] = dark ? "dark" : "light"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.diary"].waitForExistence(timeout: 15))
        let splash = app.descendants(matching: .any).matching(identifier: "launch.splash").firstMatch
        let ready = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: splash)
        wait(for: [ready], timeout: 10)
        return app
    }

    @MainActor private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
