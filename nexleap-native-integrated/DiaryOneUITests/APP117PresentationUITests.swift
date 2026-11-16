import XCTest

@MainActor
final class APP117PresentationUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launchPreview(chinese: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP117_DEVICE_PREVIEW_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP117_PREVIEW_LANGUAGE"] = chinese ? "zh-Hans" : "en"
        app.launchEnvironment["APP117_PREVIEW_APPEARANCE"] = dark ? "dark" : "light"
        app.launch()
        XCTAssertTrue(app.buttons["device.preview.connection"].waitForExistence(timeout: 10))
        return app
    }

    private func capture(_ name: String, app: XCUIApplication) {
        // Wait for the tab/navigation presentation to settle before visual evidence.
        let settled = expectation(description: "Presentation settles")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testPreviewCyclesConnectionAndBatteryWithoutRealSyncControl() {
        let app = launchPreview()
        let connection = app.buttons["device.preview.connection"]
        let battery = app.buttons["device.preview.battery"]
        XCTAssertTrue(connection.label.contains("Connected"))
        XCTAssertEqual(battery.value as? String, "82%")
        XCTAssertLessThan(connection.frame.maxY, app.staticTexts["device.product.name"].frame.minY + 1)
        XCTAssertFalse(app.buttons["device.sync"].exists)
        capture("APP117-Device-Connected-EN-Light", app: app)
        battery.tap()
        XCTAssertEqual(battery.value as? String, "15%")
        capture("APP117-Device-LowBattery-EN-Light", app: app)
        battery.tap()
        XCTAssertTrue(battery.label.contains("charging"))
        XCTAssertEqual(battery.value as? String, "54%")
        capture("APP117-Device-Charging-EN-Light", app: app)
        connection.tap()
        XCTAssertTrue(connection.label.contains("Not connected"))
        XCTAssertFalse(battery.isEnabled)
        XCTAssertEqual(battery.value as? String, "Not provided")
        XCTAssertTrue(app.buttons["device.connect"].exists)
        capture("APP117-Device-Disconnected-EN-Light", app: app)
        connection.tap()
        XCTAssertTrue(connection.label.contains("Connecting"))
        XCTAssertEqual(battery.value as? String, "Not provided")
        connection.tap()
        XCTAssertTrue(connection.label.contains("Connected"))
        app.buttons["device.preview.sync"].tap()
        XCTAssertTrue(app.staticTexts["All recordings synced"].exists)
        XCTAssertFalse(app.buttons["device.preview.sync"].exists)
    }

    func testChineseDarkNamesAndLifestyleEmptyAreHonest() {
        let app = launchPreview(chinese: true, dark: true)
        XCTAssertTrue(app.buttons["device.preview.connection"].label.contains("已连接"))
        XCTAssertEqual(app.buttons["tab.diary"].label, "Life")
        capture("APP117-Device-Connected-ZH-Dark", app: app)
        app.buttons["tab.memory"].tap()
        XCTAssertTrue(app.staticTexts["memory.lifestyle.title"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["memory.lifestyle.title"].label, "我的生活方式")
        XCTAssertTrue(app.staticTexts["我拍摄的"].exists)
        XCTAssertTrue(app.staticTexts["memory.lifestyle.empty"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "memory.lifestyle.series.")).firstMatch.exists)
        capture("APP117-Memory-ZH-Dark", app: app)
    }

    func testNormalAppHasNoTappableSimulationState() {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.device"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["tab.diary"].label, "Life")
        app.buttons["tab.device"].tap()
        XCTAssertTrue(app.staticTexts["device.connection.status"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["device.preview.connection"].exists)
        XCTAssertFalse(app.buttons["device.preview.battery"].exists)
        XCTAssertFalse(app.buttons["device.preview.sync"].exists)
        XCTAssertTrue(app.buttons["device.connect"].exists)
        capture("APP117-Device-LiveDisconnected-EN-Light", app: app)
    }

    func testChineseStoryRemovalDialogLocalizesTitleMessageAndButtons() {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing", "-build2b-test-session", UUID().uuidString]
        app.launch()
        XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 30))
        app.buttons["tab.account"].tap()
        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 {
                if element.exists && element.isHittable { return }
                app.swipeUp()
            }
            XCTAssertTrue(element.isHittable, app.debugDescription)
        }
        reveal(app.buttons["account.language"])
        app.buttons["account.language"].tap()
        XCTAssertTrue(app.buttons["account.language.zh-Hans"].waitForExistence(timeout: 3))
        app.buttons["account.language.zh-Hans"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.diary"].waitForExistence(timeout: 3))
        app.buttons["tab.diary"].tap()
        let chapter = app.buttons["diary.chapter.test-result:test-chapter"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        chapter.tap()
        reveal(app.buttons["note.add"])
        app.buttons["note.add"].tap()
        let input = app.textViews["note.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap(); input.typeText("Synthetic local note for removal confirmation.")
        reveal(app.buttons["note.save"])
        app.buttons["note.save"].tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 5))
        reveal(app.buttons["note.edit"])
        app.buttons["note.edit"].tap()
        reveal(app.buttons["note.remove"])
        app.buttons["note.remove"].tap()
        XCTAssertTrue(app.staticTexts["移除补记？"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["仅移除补记，AI 摘要和素材保持不变；未保存的修改也将被放弃。"].exists)
        XCTAssertEqual(app.buttons["note.keep"].label, "保留补记")
        XCTAssertEqual(app.buttons["note.confirm"].label, "移除补记")
        capture("APP117-MyStory-RemoveConfirmation-ZH", app: app)
        app.buttons["note.keep"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "Synthetic local note for removal confirmation.")
    }
}
