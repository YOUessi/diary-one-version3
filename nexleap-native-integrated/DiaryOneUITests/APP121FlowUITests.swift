import XCTest
@MainActor final class APP121FlowUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    private func launch(identity: Bool = false, zh: Bool = false) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchEnvironment["APP120_DEMO_SESSION"] = UUID().uuidString
        app.launchEnvironment["APP121_IDENTITY"] = identity ? "1" : "0"
        app.launchEnvironment["APP120_LANGUAGE"] = zh ? "zh" : "en"
        app.launchEnvironment["APP120_APPEARANCE"] = zh ? "dark" : "light"
        app.launchArguments = ["-AppleLanguages", zh ? "(zh-Hans)" : "(en)", "-AppleLocale", zh ? "zh_CN" : "en_US"]
        app.launch()
        XCTAssertTrue((identity ? app.buttons["auth.apple"] : app.buttons["tab.memory"]).waitForExistence(timeout: 15))
        let splash = app.descendants(matching: .any).matching(identifier: "launch.splash").firstMatch
        let ready = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: splash)
        wait(for: [ready], timeout: 10)
        return app
    }
    private func reveal(_ item: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<10 {
            if item.isHittable { return }
            if app.keyboards.firstMatch.exists {
                // A whole-app swipe starts inside the keyboard on a small phone.
                // Drag only in the observed, unobscured content area instead.
                let startY = min(app.frame.midY, app.keyboards.firstMatch.frame.minY - 24)
                let origin = app.coordinate(withNormalizedOffset: .zero)
                let start = origin.withOffset(CGVector(dx: app.frame.width - 24, dy: startY))
                let end = origin.withOffset(CGVector(dx: app.frame.width - 24, dy: max(60, startY - 190)))
                start.press(forDuration: 0.05, thenDragTo: end)
            } else { app.swipeUp() }
        }
        XCTAssertTrue(item.isHittable, app.debugDescription)
    }
    private func shot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testFirstUseGuideLogoutCancelConfirmAndRelaunch() {
        let app = launch(identity: true); shot("APP121-SignIn", app)
        app.buttons["auth.apple"].tap()
        let basics = app.buttons["onboarding.basics"]; XCTAssertTrue(basics.waitForExistence(timeout: 5)); reveal(basics, app); basics.tap()
        XCTAssertTrue(app.staticTexts["basics.progress"].waitForExistence(timeout: 4))
        for index in 1...7 {
            XCTAssertTrue(app.staticTexts["basics.progress"].label.contains("\(index) / 7"))
            shot("APP121-Basics-\(index)", app)
            let next = app.buttons["basics.next"]; reveal(next, app); next.tap()
        }
        let start = app.buttons["onboarding.continue"]; reveal(start, app); start.tap()
        XCTAssertTrue(app.buttons["tab.account"].waitForExistence(timeout: 5))
        app.buttons["tab.account"].tap(); let logout = app.buttons["account.logout"]; reveal(logout, app); logout.tap()
        XCTAssertTrue(app.buttons["logout.cancel"].waitForExistence(timeout: 4)); shot("APP121-Logout-Confirmation", app)
        app.buttons["logout.cancel"].tap(); XCTAssertTrue(app.buttons["account.logout"].waitForExistence(timeout: 4))
        app.buttons["account.logout"].tap(); app.buttons["logout.confirm"].tap()
        XCTAssertTrue(app.buttons["auth.google"].waitForExistence(timeout: 5)); XCTAssertFalse(app.buttons["tab.memory"].exists)
        app.buttons["auth.google"].tap(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["onboarding.continue"].exists)
        app.terminate(); app.launch(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 15))
    }
    func testEmailErrorsBackAndChineseDarkFirstUse() {
        let app = launch(identity: true, zh: true)
        let email = app.textFields["auth.email"]; email.tap(); email.typeText("demo@example.com")
        let next = app.buttons["auth.email.continue"]; reveal(next, app); next.tap()
        XCTAssertTrue(app.textFields["auth.code"].waitForExistence(timeout: 5)); shot("APP121-Code-Dark-ZH", app)
        app.textFields["auth.code"].tap(); app.textFields["auth.code"].typeText("000000")
        let verify = app.buttons["auth.code.verify"]; reveal(verify, app); verify.tap()
        XCTAssertTrue(app.staticTexts["auth.error"].waitForExistence(timeout: 5)); shot("APP121-Code-Error", app)
        app.buttons["auth.code.back"].tap(); XCTAssertTrue(email.waitForExistence(timeout: 5))
        let apple = app.buttons["auth.apple"]; if !apple.isHittable { app.swipeDown() }; apple.tap()
        let start = app.buttons["onboarding.continue"]; reveal(start, app); shot("APP121-Setup-Dark-ZH", app); start.tap()
        XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 5))
    }
    func testLifeSearchReturnsToLifeAndMemorySearchToMemory() {
        let app = launch()
        app.buttons["diary.search"].tap()
        XCTAssertTrue(app.textFields["memory.search"].waitForExistence(timeout: 5))
        app.buttons["search.back"].tap(); XCTAssertTrue(app.buttons["diary.search"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab.diary"].isSelected)
        app.buttons["tab.memory"].tap(); app.buttons["memory.search.open"].tap()
        app.buttons["search.back"].tap(); XCTAssertTrue(app.buttons["memory.search.open"].waitForExistence(timeout: 5))
        shot("APP121-Search-Returned", app)
    }
    func testFeedbackGuardAndGuideReplay() {
        let app = launch(); app.buttons["tab.account"].tap()
        XCTAssertTrue(app.staticTexts["screen.account.title"].waitForExistence(timeout: 5))
        let help = app.buttons["account.help"]; reveal(help, app); help.tap()
        let report = app.buttons["account.help.report"]; reveal(report, app); report.tap()
        let input = app.textViews["account.feedback.text"]; XCTAssertTrue(input.waitForExistence(timeout: 5)); input.tap(); input.typeText("Keep this feedback until I decide.")
        app.buttons["account.feedback.back"].tap()
        XCTAssertTrue(app.buttons["Keep Editing"].waitForExistence(timeout: 3)); shot("APP121-Feedback-Discard-Guard", app)
        app.buttons["Keep Editing"].tap(); XCTAssertEqual(input.value as? String, "Keep this feedback until I decide.")
        app.buttons["account.feedback.back"].tap(); app.buttons["Discard Changes"].tap()
        let basics = app.buttons["account.help.basics"]; reveal(basics, app); basics.tap()
        XCTAssertTrue(app.buttons["basics.next"].waitForExistence(timeout: 4)); app.buttons["basics.next"].tap()
        app.buttons["basics.previous"].tap(); XCTAssertTrue(app.staticTexts["basics.progress"].label.contains("1 / 7"))
        app.buttons["basics.close"].tap(); XCTAssertTrue(app.buttons["account.help.basics"].waitForExistence(timeout: 4))
    }
    func testChapterFeedbackPersistsAndDoesNotChangeStory() {
        let app = launch()
        app.buttons["diary.chapter.canal"].tap()
        let feedback = app.buttons["chapter.feedback"]; reveal(feedback, app)
        let story = app.staticTexts["detail.aiStory"].label
        feedback.tap()
        let reason = app.buttons["chapter.feedback.reason.wrongTimeOrPlace"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5)); reason.tap()
        let note = app.textViews["chapter.feedback.note"]; note.tap(); note.typeText("It was evening.")
        let save = app.buttons["chapter.feedback.save"]; reveal(save, app); save.tap()
        XCTAssertTrue(app.staticTexts["chapter.feedback.saved"].waitForExistence(timeout: 5)); shot("APP121-Chapter-Feedback-Saved", app)
        app.buttons["chapter.feedback.close"].tap()
        XCTAssertEqual(app.staticTexts["detail.aiStory"].label, story)
        app.terminate(); app.launch(); XCTAssertTrue(app.buttons["diary.chapter.canal"].waitForExistence(timeout: 15))
        app.buttons["diary.chapter.canal"].tap(); reveal(feedback, app); feedback.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5)); XCTAssertEqual(note.value as? String, "It was evening.")
        XCTAssertEqual(reason.value as? String, "Selected")
        app.buttons["chapter.feedback.reason.other"].tap(); app.buttons["chapter.feedback.close"].tap()
        XCTAssertTrue(app.buttons["Keep Editing"].waitForExistence(timeout: 4)); app.buttons["Keep Editing"].tap()
        XCTAssertEqual(note.value as? String, "It was evening.")
    }
    func testLongStoryExpandsButIsNotAutomaticallyShared() {
        let app = launch(); app.buttons["diary.chapter.canal"].tap()
        let add = app.buttons["note.add"]; reveal(add, app); add.tap()
        let input = app.textViews["note.input"]; XCTAssertTrue(input.waitForExistence(timeout: 4)); input.tap()
        input.typeText(String(repeating: "PRIVATE_MARKER A detail I want to keep only for myself. ", count: 7))
        let save = app.buttons["note.save"]; reveal(save, app); save.tap()
        let expand = app.buttons["note.expand"]; reveal(expand, app); XCTAssertTrue(expand.waitForExistence(timeout: 5)); expand.tap()
        XCTAssertEqual(expand.label, "Show less"); expand.tap(); XCTAssertEqual(expand.label, "Read more")
        let share = app.buttons["demo.detail.share"]
        for _ in 0..<12 { if share.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(share.isHittable); share.tap()
        let sharedText = app.staticTexts["demo.share.text"]; reveal(sharedText, app)
        XCTAssertFalse(sharedText.label.contains("PRIVATE_MARKER"))
        XCTAssertFalse(sharedText.label.isEmpty); shot("APP121-Share-Excludes-My-Story", app)
    }
}
