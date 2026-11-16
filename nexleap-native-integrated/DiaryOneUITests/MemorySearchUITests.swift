import XCTest

@MainActor
final class MemorySearchUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing", "-build2b-test-session", UUID().uuidString] + extra
        if !extra.contains("-UIPreferredContentSizeCategoryName") {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        }
        app.launch()
        XCTAssertTrue(app.buttons["diary.search"].waitForExistence(timeout: 30), app.debugDescription)
        return app
    }
    private func search(_ query: String, in app: XCUIApplication) {
        let field = app.textFields["memory.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(query + "\n")
    }
    private func result(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.result.'")).firstMatch
    }
    private func screenshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
    }

    func testBothEntryPointsResultDetailReturnAndTabsPreserveQuery() {
        let app = launch()
        app.buttons["diary.search"].tap()
        XCTAssertTrue(app.staticTexts["Try: coffee"].waitForExistence(timeout: 5))
        screenshot("Search-Entry-Keyboard", app)
        search("morning", in: app)
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["search.count"].label, "1 memory")
        screenshot("Search-Results", app)
        result(app).tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.memory"].exists)
        XCTAssertEqual(app.staticTexts["detail.title"].label, "A test morning")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["memory.search"].value as? String, "morning")
        app.buttons["tab.device"].tap()
        XCTAssertTrue(app.staticTexts["Not connected"].waitForExistence(timeout: 3))
        app.buttons["tab.memory"].tap()
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        app.buttons["search.back"].tap()
        XCTAssertTrue(app.buttons["memory.search.open"].waitForExistence(timeout: 5))
        app.buttons["memory.search.open"].tap()
        XCTAssertTrue(app.textFields["memory.search"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["memory.search"].value as? String, "morning")
    }

    func testMemoryHomeShowsNoInventedOriginalsOrTopics() {
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
            let app = launch(extra: ["-UIPreferredContentSizeCategoryName", size])
            app.buttons["tab.memory"].tap()
            let count = app.staticTexts["memory.captured.count"]
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            XCTAssertEqual(count.label, "0 photos · 0 videos")
            XCTAssertFalse(app.staticTexts["12 photos · 3 videos"].exists)
            XCTAssertFalse(app.staticTexts["Your Topics"].exists)
            XCTAssertFalse(app.staticTexts["Themes Diary One noticed in your memories."].exists)
            screenshot("Memory-Home-Truth-\(size)", app)
            app.buttons["memory.search.open"].tap()
            XCTAssertTrue(app.textFields["memory.search"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    func testSavedNoteBecomesSearchableAndRemovalInvalidatesOldHit() {
        let app = launch()
        app.buttons["diary.search"].tap(); search("morning", in: app)
        XCTAssertTrue(result(app).waitForExistence(timeout: 5)); result(app).tap()
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        let input = app.textViews["note.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 3)); input.tap(); input.typeText("sapphire")
        reveal(app.buttons["note.save"], in: app); app.buttons["note.save"].tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["search.failed"].waitForExistence(timeout: 5))
        XCTAssertFalse(result(app).exists)
        let field = app.textFields["memory.search"]
        field.tap(); field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        search("sapphire", in: app)
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
        screenshot("Search-Saved-Note-Hit", app)
        result(app).tap(); reveal(app.buttons["note.edit"], in: app); app.buttons["note.edit"].tap()
        reveal(app.buttons["note.remove"], in: app); app.buttons["note.remove"].tap()
        app.buttons["note.confirm"].tap()
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["search.failed"].waitForExistence(timeout: 5))
        XCTAssertFalse(result(app).exists)
        app.buttons["search.retry"].tap()
        XCTAssertTrue(app.staticTexts["search.noResults"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["memory.search"].value as? String, "sapphire")
        screenshot("Search-Removed-Note-No-Results", app)
    }

    func testFailureKeepsInputAndExplicitRetryRecovers() {
        let app = launch(extra: ["-search-fail-first"])
        app.buttons["diary.search"].tap(); search("morning", in: app)
        XCTAssertTrue(app.staticTexts["search.failed"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["search.noResults"].exists)
        XCTAssertEqual(app.textFields["memory.search"].value as? String, "morning")
        screenshot("Search-Failed", app)
        app.buttons["search.retry"].tap()
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
    }

    func testLoadingCanBeCancelledByEditingAndBlankQueryReturnsGuidance() {
        let app = launch(extra: ["-search-delayed"])
        app.buttons["diary.search"].tap(); search("morning", in: app)
        XCTAssertTrue(app.otherElements["search.loading"].waitForExistence(timeout: 3))
        screenshot("Search-Loading", app)
        let field = app.textFields["memory.search"]
        field.tap(); field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        XCTAssertTrue(app.staticTexts["Try: coffee"].waitForExistence(timeout: 3))
        XCTAssertFalse(result(app).exists)
        search("zzzznomatch", in: app)
        XCTAssertTrue(app.staticTexts["search.noResults"].waitForExistence(timeout: 8))
        screenshot("Search-No-Results", app)
    }

    func testEmptyLibraryCanBeSearchedWithoutInventingFixtureContent() {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["diary.search"].waitForExistence(timeout: 10))
        app.buttons["diary.search"].tap(); search("morning", in: app)
        XCTAssertTrue(app.staticTexts["search.noResults"].waitForExistence(timeout: 5))
        XCTAssertFalse(result(app).exists)
    }

    func testLargeTextSearchAndDetailRemainReachable() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.buttons["diary.search"].tap(); search("morning", in: app)
        XCTAssertTrue(result(app).waitForExistence(timeout: 5))
        screenshot("Search-Large-Text", app)
        result(app).tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["search.back"].waitForExistence(timeout: 5))
    }
}
