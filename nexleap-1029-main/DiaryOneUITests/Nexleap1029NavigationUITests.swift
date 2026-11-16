import XCTest

@MainActor final class Nexleap1029NavigationUITests: XCTestCase {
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
    private func capture(_ name: String, _ app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = name; image.lifetime = .keepAlways; add(image)
    }
    func testCalendarEmptyDayAndReturnToLatestPreserveReadingContext() {
        let app = launch()
        XCTAssertFalse(app.buttons["diary.search"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'demo.aha.'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["diary.reading.date"].label.contains("16"))
        capture("1029-Life-Ready-Light", app)
        app.buttons["diary.calendar.open"].tap()
        let day = app.buttons["calendar.day.2026-08-11"]
        XCTAssertTrue(day.waitForExistence(timeout: 4)); capture("1029-Calendar", app); day.tap()
        let latest = app.buttons["life.backToLatest"]
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["diary.reading.date"].label.contains("11"))
        capture("1029-Life-Empty-Date", app)
        latest.tap()
        XCTAssertTrue(app.buttons["life.recap.demo1029-recap"].waitForExistence(timeout: 4) || app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'life.recap.'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["diary.reading.date"].label.contains("16"))
    }
    func testMemorySearchKeyboardDoesNotLiftTabsAndReturnsToMemory() {
        let app = launch(); app.buttons["tab.memory"].tap()
        capture("1029-Memory-Light", app)
        app.buttons["memory.search.open"].tap()
        let search = app.textFields["memory.search"]; XCTAssertTrue(search.waitForExistence(timeout: 4)); search.tap(); search.typeText("city")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["tab.device"].isHittable)
        capture("1029-Search-Keyboard", app)
        search.typeText("\n")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'search.result.'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Submitting a known demo term must return its indexed memory.")
        XCTAssertTrue(result.label.localizedCaseInsensitiveContains("city"), result.label)
        XCTAssertTrue(result.label.contains("Citywalk") && result.label.contains("Street life"), result.label)
        XCTAssertFalse(result.label.contains("城市漫步"), "Search aliases must not become duplicate visible tags.")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        capture("1029-Search-Results", app)
        let back = app.buttons["search.back"]
        if back.exists { back.tap() } else { app.buttons["Back"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["memory.search.open"].exists)
    }
    func testCapturedVideoExpandsOverContextAndClosesToSameGallery() {
        let app = launch(); app.buttons["tab.memory"].tap(); app.buttons["demo.gallery.open"].tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'demo.original.'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 4)); item.tap()
        XCTAssertTrue(app.buttons["media.overlay.close"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["media.overlay.share"].exists)
        XCTAssertTrue(app.buttons["media.overlay.save"].exists)
        let canvas = app.otherElements["media.overlay.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 4))
        XCTAssertEqual(canvas.frame.width / canvas.frame.height, 9.0 / 16.0, accuracy: 0.005)
        app.buttons["demo.video.play"].tap()
        XCTAssertTrue(app.buttons["demo.video.pause"].waitForExistence(timeout: 8), app.debugDescription)
        capture("1029-Captured-Overlay", app)
        app.buttons["media.overlay.close"].tap()
        XCTAssertTrue(app.segmentedControls["captured.filter"].waitForExistence(timeout: 4))
        app.buttons["section.back"].tap()
        XCTAssertTrue(app.buttons["memory.search.open"].waitForExistence(timeout: 4))
    }
    func testRecapPlaybackKeepsPortraitCanvasAndReturnsToLife() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Old town"].exists)
        let recap = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'life.recap.'")).firstMatch
        XCTAssertTrue(recap.waitForExistence(timeout: 5)); recap.tap()
        XCTAssertTrue(app.buttons["media.overlay.close"].waitForExistence(timeout: 4))
        let canvas = app.otherElements["media.overlay.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 4))
        XCTAssertEqual(canvas.frame.width / canvas.frame.height, 9.0 / 16.0, accuracy: 0.005)
        let before = canvas.frame
        app.buttons["demo.video.play"].tap()
        XCTAssertTrue(app.buttons["demo.video.pause"].waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertEqual(canvas.frame.width, before.width, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, before.height, accuracy: 1)
        capture("1029-2-Recap-No-Pillars", app)
        app.buttons["media.overlay.close"].tap()
        XCTAssertTrue(app.buttons["diary.calendar.open"].waitForExistence(timeout: 4))
    }
    func testLifestyleReturnsThroughAtlasRatherThanLosingItsOrigin() {
        let app = launch(zh: true); app.buttons["tab.memory"].tap()
        let atlas = app.buttons["lifestyle.atlas.sample-citywalk"]
        for _ in 0..<4 { if atlas.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(atlas.isHittable); capture("1029-Memory-Dark-ZH", app); atlas.tap()
        XCTAssertTrue(app.staticTexts["lifestyle.demo.notice"].waitForExistence(timeout: 4))
        capture("1029-Lifestyle-Atlas-Dark-ZH", app)
        let chapter = app.buttons["lifestyle.evidence.citywalk"]
        for _ in 0..<5 { if chapter.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(chapter.isHittable); chapter.tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout: 5)); app.buttons["demo.detail.back"].tap()
        XCTAssertTrue(app.buttons["lifestyle.evidence.citywalk"].waitForExistence(timeout: 4))
        app.buttons["section.back"].tap()
        XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 4))
    }
}
