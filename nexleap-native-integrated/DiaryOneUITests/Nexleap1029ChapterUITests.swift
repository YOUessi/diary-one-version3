import XCTest

@MainActor final class Nexleap1029ChapterUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(zh: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP120_DEMO_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP120_LANGUAGE"] = zh ? "zh" : "en"
        app.launchEnvironment["APP120_APPEARANCE"] = zh ? "dark" : "light"
        app.launchArguments = ["-AppleLanguages", zh ? "(zh-Hans)" : "(en)", "-AppleLocale", zh ? "zh_CN" : "en_US"]
        app.launch(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 15))
        let splash = app.descendants(matching: .any).matching(identifier: "launch.splash").firstMatch
        let ready = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: splash)
        wait(for: [ready], timeout: 10)
        return app
    }
    private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 { if element.exists && element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
    private func capture(_ name: String, _ app: XCUIApplication) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func testHomeLiveCoverStillOpensChapterAndReturns() {
        let app = launch()
        let chapter = app.buttons["diary.chapter.sea-fishing"]
        reveal(chapter, app)
        // The older chapters now precede sea fishing. Offscreen heroes remain in
        // the accessibility tree, so select the active preview rather than the first.
        let live = app.descendants(matching: .any).matching(identifier: "demo.loop.hero")
            .matching(NSPredicate(format: "value == %@", "Playing silently")).firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "value == %@", "Playing silently"), evaluatedWith: live)
        wait(for: [playing], timeout: 8)
        capture("063-Life-Live-cover", app)
        chapter.tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Aug 15, 2026 · 19:40"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Aug 19, 2026 · 19:40"].exists)
        capture("063-Sea-Chapter", app)
        app.buttons["demo.detail.back"].tap()
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        capture("063-Life-return", app)
    }
    func testChapterVideoStaysInlineAndMomentActionsRemainCompact() {
        let app = launch()
        let chapter = app.buttons["diary.chapter.citywalk"]; reveal(chapter, app); chapter.tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout: 5))
        capture("1029-Chapter-Hero", app)
        let play = app.buttons["video.play.citywalk-video-01"]; reveal(play, app)
        capture("1029-Chapter-Video-Poster", app); play.tap()
        XCTAssertTrue(app.buttons["video.pause.citywalk-video-01"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["demo.viewer.close"].exists)
        XCTAssertTrue(app.buttons["demo.detail.back"].exists)
        capture("1029-Chapter-Video-Inline", app)
        app.buttons["video.pause.citywalk-video-01"].tap()
        // Same single corner action opens Share + Save, without a second media viewer.
        let action = app.buttons.matching(identifier: "demo.media.share.citywalk-video-01").firstMatch
        if action.exists { action.tap() }
        else { XCTAssertTrue(action.waitForExistence(timeout: 3)); action.tap() }
        XCTAssertTrue(app.buttons["demo.share.system"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["demo.share.save"].exists)
        capture("1029-Chapter-Moment-Actions", app)
        app.buttons["demo.share.close"].tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout: 4))
        app.buttons["demo.detail.back"].tap()
        XCTAssertTrue(app.buttons["diary.calendar.open"].waitForExistence(timeout: 4))
        capture("1029-Life-After-Chapter", app)
        app.buttons["tab.account"].tap()
        XCTAssertTrue(app.buttons["account.preferences"].waitForExistence(timeout: 4))
        capture("1029-Account-After-Chapter", app)
    }
    func testChapterStoryCanBeEditedAndPhotoActionsStayCompactInChinese() {
        let app = launch(zh: true)
        let chapter = app.buttons["diary.chapter.citywalk"]; reveal(chapter, app); chapter.tap()
        // The same title also exists on Life. Prove navigation completed first.
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["走进街道的日常"].waitForExistence(timeout: 5))
        let add = app.buttons["note.add"]; reveal(add, app); add.tap()
        let input = app.textViews["note.input"]; XCTAssertTrue(input.waitForExistence(timeout: 4))
        input.tap(); input.typeText("A street worth remembering.")
        let save = app.buttons["note.save"]; reveal(save, app); save.tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 4))
        capture("1029-Chapter-Chinese-Story", app)
        let photoShare = app.buttons["demo.media.share.citywalk-photo-01"]; reveal(photoShare, app); photoShare.tap()
        XCTAssertTrue(app.buttons["demo.share.save"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.sliders["demo.video.seek"].exists)
        capture("1029-Chapter-Chinese-Photo-Actions", app)
    }
}
