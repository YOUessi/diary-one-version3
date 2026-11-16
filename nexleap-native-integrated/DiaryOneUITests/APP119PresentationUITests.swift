import XCTest
@MainActor final class APP119PresentationUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(zh: Bool = false, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP117_DEVICE_PREVIEW_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP117_PREVIEW_LANGUAGE"] = zh ? "zh-Hans" : "en"
        app.launchEnvironment["APP117_PREVIEW_APPEARANCE"] = zh ? "dark" : "light"
        app.launchArguments = ["-AppleLanguages", zh ? "(zh-Hans)" : "(en)", "-AppleLocale", zh ? "zh_CN" : "en_US", "-UIPreferredContentSizeCategoryName", large ? "UICTContentSizeCategoryAccessibilityXXXL" : "UICTContentSizeCategoryL"]
        app.launch(); XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 15)); return app
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let e = expectation(description: "settled"); DispatchQueue.main.asyncAfter(deadline: .now()+0.5) { e.fulfill() }; wait(for: [e], timeout: 2)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func openPreference(_ app: XCUIApplication) {
        app.buttons["tab.account"].tap(); let entry = app.buttons["account.preferences"]
        for _ in 0..<5 { if entry.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(entry.isHittable); entry.tap()
        let add = app.buttons["account.preference.add"]; XCTAssertTrue(add.waitForExistence(timeout: 4)); add.tap()
        XCTAssertTrue(app.textFields["account.preference.title"].waitForExistence(timeout: 4))
    }
    func testHalfSheetKeyboardDraftAndSave() {
        let app = launch(); openPreference(app); let title = app.textFields["account.preference.title"]
        XCTAssertGreaterThan(title.frame.minY, app.frame.height*0.48); XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.buttons["account.preference.save"].isEnabled); capture("APP119-Half-EN",app)
        title.tap(); title.typeText("Fishing"); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        let body = app.textViews["account.preference.statement"]; body.tap(); body.typeText("Keep days by the water.")
        let save = app.buttons["account.preference.save"]; XCTAssertTrue(save.isHittable)
        XCTAssertLessThanOrEqual(save.frame.maxY, app.keyboards.firstMatch.frame.minY+1); capture("APP119-Editor-Keyboard",app)
        app.buttons["account.preference.cancel"].tap(); XCTAssertTrue(app.buttons["Keep Editing"].waitForExistence(timeout: 3))
        app.buttons["Keep Editing"].tap(); XCTAssertEqual(title.value as? String,"Fishing"); save.tap()
        XCTAssertTrue(app.buttons["account.preference.add"].waitForExistence(timeout: 4)); XCTAssertTrue(app.staticTexts["Fishing"].exists)
    }
    func testChineseDarkHalfSheet() {
        let app=launch(zh:true); openPreference(app)
        XCTAssertGreaterThan(app.textFields["account.preference.title"].frame.minY,app.frame.height*0.48)
        capture("APP119-Half-ZH-Dark",app); app.buttons["account.preference.cancel"].tap()
        XCTAssertTrue(app.buttons["account.preference.add"].waitForExistence(timeout: 3))
    }
    func testLargeTypeActionsReachable() {
        let app=launch(large:true); openPreference(app); XCTAssertTrue(app.buttons["account.preference.cancel"].isHittable)
        capture("APP119-Large-Type",app); app.buttons["account.preference.cancel"].tap()
    }
    private func search(zh: Bool) {
        let app=launch(zh:zh); app.buttons["tab.memory"].tap(); app.buttons["memory.search.open"].tap()
        let field=app.textFields["memory.search"]; XCTAssertTrue(field.waitForExistence(timeout:3)); field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:4)); XCTAssertFalse(app.buttons["tab.memory"].exists)
        field.typeText("coffee"); capture("APP119-Search-Keyboard-\(zh)",app); field.typeText("\n")
        XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout:4)); XCTAssertGreaterThan(app.buttons["tab.memory"].frame.minY,app.frame.height*0.8)
        capture("APP119-Search-Restored-\(zh)",app); field.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:3))
        app.buttons["search.back"].tap(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout:4))
    }
    func testSearchEnglish() { search(zh:false) }
    func testSearchChineseDark() { search(zh:true) }
}
