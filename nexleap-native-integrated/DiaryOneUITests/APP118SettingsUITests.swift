import XCTest

@MainActor
final class APP118SettingsUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(chinese: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP117_DEVICE_PREVIEW_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP117_PREVIEW_LANGUAGE"] = chinese ? "zh-Hans" : "en"
        app.launchEnvironment["APP117_PREVIEW_APPEARANCE"] = dark ? "dark" : "light"
        app.launchArguments = ["-AppleLanguages", chinese ? "(zh-Hans)" : "(en)",
                               "-AppleLocale", chinese ? "zh_CN" : "en_US",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 15))
        app.buttons["tab.account"].tap()
        XCTAssertTrue(app.buttons["account.privacy"].waitForExistence(timeout: 5))
        return app
    }

    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<7 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let settled = expectation(description: "Navigation settles")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func inspectInteriors(chinese: Bool, dark: Bool) {
        let app = launch(chinese: chinese, dark: dark)
        let suffix = "\(chinese ? "ZH" : "EN")-\(dark ? "Dark" : "Light")"
        for destination in ["privacy", "notifications", "language", "help"] {
            let entry = app.buttons["account.\(destination)"]
            reveal(entry, app: app)
            entry.tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["tab.account"].isHittable)
            switch destination {
            case "privacy":
                // The test runner launches Internal by bundle identifier. Assert
                // the latest approved copy so a stale installed Internal build
                // cannot silently pass a newer UI-test binary.
                let currentTitle = chinese ? "我的记忆与素材" : "My memories & captures"
                XCTAssertTrue(app.staticTexts[currentTitle].exists, app.debugDescription)
                XCTAssertFalse(app.staticTexts["Stored memories & Captured by me"].exists)
            case "notifications":
                XCTAssertTrue(app.switches["account.notifications.memoriesReady"].waitForExistence(timeout: 3))
                XCTAssertTrue(app.switches["account.notifications.deviceAlerts"].exists)
                XCTAssertTrue(app.staticTexts["account.notifications.localOnly"].exists)
            case "language":
                XCTAssertTrue(app.buttons["account.language.en"].exists)
                XCTAssertTrue(app.buttons["account.language.zh-Hans"].exists)
            case "help":
                XCTAssertTrue(app.searchFields.firstMatch.exists)
            default: break
            }
            capture("APP118-\(destination)-\(suffix)", app: app)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 3))
        }
    }

    func testSettingsInteriorsEnglishLight() { inspectInteriors(chinese: false, dark: false) }
    func testSettingsInteriorsChineseDark() { inspectInteriors(chinese: true, dark: true) }

    func testNotificationChoicesPersistWithoutPermissionPrompt() {
        let app = launch()
        reveal(app.buttons["account.notifications"], app: app)
        app.buttons["account.notifications"].tap()
        let memories = app.switches["account.notifications.memoriesReady"]
        XCTAssertTrue(memories.waitForExistence(timeout: 3))
        XCTAssertEqual(memories.value as? String, "0")
        // SwiftUI exposes both the whole Form row and the native UISwitch as
        // Switch elements. The identified row's center is over its multiline
        // label, not the control. Hit the actual visible switch within that row;
        // do not infer that tapping any point of the row is a product contract.
        let nativeControl = app.switches.allElementsBoundByIndex.first {
            $0.frame.width <= 80 && memories.frame.contains($0.frame)
        }
        XCTAssertNotNil(nativeControl, memories.debugDescription)
        nativeControl?.tap()
        capture("APP118-Notifications-After-Tap", app: app)
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: memories)
        waitForExpectations(timeout: 3)
        XCTAssertEqual(memories.value as? String, "1", app.debugDescription)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["account.notifications"].tap()
        XCTAssertEqual(app.switches["account.notifications.memoriesReady"].value as? String, "1")
        XCTAssertEqual(app.switches["account.notifications.deviceAlerts"].value as? String, "0")
    }

    func testMemorySearchUsesUpdatedPromptAtEntryAndDestination() {
        let app = launch()
        app.buttons["tab.memory"].tap()
        let search = app.buttons["memory.search.open"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        XCTAssertTrue(search.label.contains("Find your memories"))
        XCTAssertGreaterThanOrEqual(search.frame.height, 44)
        capture("APP118-Memory-Search-EN-Light", app: app)
        search.tap()
        let field = app.textFields["memory.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertEqual(field.placeholderValue, "Find your memories")
        XCTAssertFalse(app.staticTexts["Search your memories..."].exists)
    }

    func testHelpSearchHasEmptyStateAndRecovery() {
        let app = launch()
        reveal(app.buttons["account.help"], app: app)
        app.buttons["account.help"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("zzznomatchingarticle")
        XCTAssertTrue(app.staticTexts["account.help.noResults"].waitForExistence(timeout: 3))
        let clear = app.buttons["account.help.clearSearch"]
        XCTAssertTrue(clear.exists)
        clear.tap()
        XCTAssertFalse(app.staticTexts["account.help.noResults"].exists)
    }
}
