import XCTest

@MainActor
final class Build2BUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.nexleap.diaryone.internal")
        app.launchArguments = ["-ui-testing", "-build2b-test-session", UUID().uuidString] + extra
        app.launch()
        return app
    }
    private func openDetail(_ app: XCUIApplication) {
        let chapter = app.buttons["diary.chapter.test-result:test-chapter"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 30), app.debugDescription)
        chapter.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["tab.diary"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = true) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            if upwards { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
    }
    private func screenshot(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

    func testNoteSaveEditDiscardRemovalAndRelaunch() {
        let app = launch()
        openDetail(app)
        screenshot("Build2B-Detail-Empty", app)
        let add = app.buttons["note.add"]
        reveal(add, in: app); add.tap()
        let input = app.textViews["note.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["note.save"].isEnabled)
        input.tap(); input.typeText("A saved memory.\nSecond line.")
        screenshot("Build2B-Note-Keyboard", app)
        reveal(app.buttons["note.save"], in: app)
        app.buttons["note.save"].tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["note.savedText"].label, "A saved memory.\nSecond line.")
        app.terminate(); app.launch()
        openDetail(app)
        reveal(app.buttons["note.edit"], in: app); app.buttons["note.edit"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "A saved memory.\nSecond line.")
        app.textViews["note.input"].tap(); app.textViews["note.input"].typeText(" Unsaved")
        let editedText = app.textViews["note.input"].value as? String
        XCTAssertNotEqual(editedText, "A saved memory.\nSecond line.")
        reveal(app.buttons["note.cancel"], in: app); app.buttons["note.cancel"].tap()
        XCTAssertTrue(app.buttons["note.keep"].waitForExistence(timeout: 3))
        screenshot("Build2B-Note-Discard-Confirmation", app)
        app.buttons["note.keep"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, editedText)
        app.buttons["note.cancel"].tap(); app.buttons["note.confirm"].tap()
        XCTAssertEqual(app.staticTexts["note.savedText"].label, "A saved memory.\nSecond line.")
        reveal(app.buttons["note.edit"], in: app); app.buttons["note.edit"].tap()
        reveal(app.buttons["note.remove"], in: app); app.buttons["note.remove"].tap()
        screenshot("Build2B-Note-Remove-Confirmation", app)
        app.buttons["note.keep"].tap()
        reveal(app.buttons["note.remove"], in: app); app.buttons["note.remove"].tap()
        app.buttons["note.confirm"].tap()
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["detail.aiStory"].exists)
        app.terminate(); app.launch(); openDetail(app)
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["tab.diary"].waitForExistence(timeout: 4))
    }

    func testSaveFailurePreservesTextAndLocalRetryWorks() {
        let app = launch(extra: ["-build2b-fail-note-save"])
        openDetail(app)
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        app.textViews["note.input"].tap(); app.textViews["note.input"].typeText("Keep exactly this input.")
        reveal(app.buttons["note.save"], in: app); app.buttons["note.save"].tap()
        XCTAssertTrue(app.staticTexts["Couldn’t save. Your text is still here."].waitForExistence(timeout: 4))
        XCTAssertEqual(app.textViews["note.input"].value as? String, "Keep exactly this input.")
        screenshot("Build2B-Note-Save-Failed", app)
        let sheet = app.scrollViews["note.editor"]
        XCTAssertTrue(sheet.exists, app.debugDescription)
        let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
        let end = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.buttons["note.keep"].waitForExistence(timeout: 3), app.debugDescription)
        app.buttons["note.keep"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "Keep exactly this input.")
        app.buttons["note.save"].tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 4))
    }

    func testLoadFailureDoesNotExposeEmptyEditor() {
        let app = launch(extra: ["-build2b-fail-note-load"])
        openDetail(app)
        reveal(app.buttons["note.loadRetry"], in: app)
        XCTAssertFalse(app.buttons["note.add"].exists)
        XCTAssertFalse(app.buttons["note.edit"].exists)
        screenshot("Build2B-Note-Load-Failed", app)
        app.buttons["note.loadRetry"].tap()
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 4))
    }

    func testOriginalVideoIsManualInlineSeekableAndPausesOnBackground() {
        let app = launch()
        openDetail(app)
        let id = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"
        let play = app.buttons["video.play.\(id)"]
        reveal(play, in: app)
        XCTAssertFalse(app.buttons["video.pause.\(id)"].exists)
        screenshot("Build2B-Video-Poster", app)
        play.tap()
        let pause = app.buttons["video.pause.\(id)"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        screenshot("Build2B-Video-Playing", app)
        let mute = app.buttons["video.mute.\(id)"]
        reveal(mute, in: app); mute.tap()
        XCTAssertEqual(mute.label, "Unmute")
        let seek = app.sliders["video.seek.\(id)"]
        reveal(seek, in: app)
        seek.adjust(toNormalizedSliderPosition: 0.5)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertFalse(pause.exists)
        play.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        reveal(app.buttons["note.add"], in: app, upwards: false)
        app.buttons["note.add"].tap()
        XCTAssertTrue(app.textViews["note.input"].waitForExistence(timeout: 3))
        app.buttons["note.cancel"].tap()
        reveal(play, in: app)
        XCTAssertFalse(pause.exists)
    }

    func testUnsavedInputDoesNotSurviveRelaunch() {
        let app = launch()
        openDetail(app)
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        app.textViews["note.input"].tap(); app.textViews["note.input"].typeText("Do not autosave this.")
        app.terminate(); app.launch(); openDetail(app)
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "")
        XCTAssertFalse(app.buttons["note.save"].isEnabled)
    }

    func testOriginalVideoEndsWithExplicitReplay() {
        let app = launch()
        openDetail(app)
        let id = "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC"
        let play = app.buttons["video.play.\(id)"]
        reveal(play, in: app); play.tap()
        let replay = app.buttons["video.replay.\(id)"]
        XCTAssertTrue(replay.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(app.buttons["video.pause.\(id)"].exists)
        screenshot("Build2B-Video-Ended-Portrait", app)
        replay.tap()
        XCTAssertTrue(app.buttons["video.pause.\(id)"].waitForExistence(timeout: 3))
    }

    func testPosterSeekDoesNotStartPlayback() {
        let app = launch()
        openDetail(app)
        let id = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"
        let seek = app.sliders["video.seek.\(id)"]
        reveal(seek, in: app)
        XCTAssertTrue(seek.isEnabled)
        seek.adjust(toNormalizedSliderPosition: 0.5)
        XCTAssertNotEqual(seek.value as? String, "0:00")
        XCTAssertFalse(app.buttons["video.pause.\(id)"].exists)
        screenshot("Build2B-Video-Poster-Seek", app)
        app.buttons["video.play.\(id)"].tap()
        XCTAssertTrue(app.buttons["video.pause.\(id)"].waitForExistence(timeout: 5))
    }

    func testBrokenAndMissingVideosKeepStoryUsable() {
        let app = launch(extra: ["-build2b-broken-media"])
        openDetail(app)
        let id = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB"
        let source = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Original video")).firstMatch
        reveal(source, in: app)
        let play = app.buttons["video.play.\(id)"]
        if play.exists { reveal(play, in: app); play.tap() }
        let retry = app.buttons["video.retry.\(id)"]
        let error = app.staticTexts["Couldn’t play this video."]
        XCTAssertTrue(error.waitForExistence(timeout: 5) || app.staticTexts["Video unavailable"].exists)
        if retry.exists { retry.tap(); XCTAssertTrue(error.waitForExistence(timeout: 5)) }
        XCTAssertFalse(app.sliders["video.seek.\(id)"].exists)
        reveal(app.staticTexts["Video unavailable"], in: app)
        XCTAssertFalse(app.buttons["video.play.CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC"].exists)
        XCTAssertFalse(app.sliders["video.seek.CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC"].exists)
        screenshot("Build2B-Video-Corrupt-And-Missing", app)
        reveal(app.buttons["note.add"], in: app, upwards: false)
        app.buttons["note.add"].tap()
        XCTAssertTrue(app.textViews["note.input"].waitForExistence(timeout: 3))
    }

    func testRemovalFailureKeepsSavedNoteAndCanRetry() {
        let app = launch(extra: ["-build2b-fail-note-remove"])
        openDetail(app)
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        app.textViews["note.input"].tap(); app.textViews["note.input"].typeText("Keep my saved note.")
        reveal(app.buttons["note.save"], in: app); app.buttons["note.save"].tap()
        XCTAssertTrue(app.buttons["note.edit"].waitForExistence(timeout: 5))
        app.buttons["note.edit"].tap()
        reveal(app.buttons["note.remove"], in: app); app.buttons["note.remove"].tap()
        app.buttons["note.confirm"].tap()
        XCTAssertTrue(app.staticTexts["Couldn’t remove note"].waitForExistence(timeout: 5))
        screenshot("Build2B-Note-Remove-Failed", app)
        app.buttons["note.keep"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "Keep my saved note.")
        app.buttons["note.cancel"].tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["note.savedText"].label, "Keep my saved note.")
        app.buttons["note.edit"].tap()
        reveal(app.buttons["note.remove"], in: app); app.buttons["note.remove"].tap()
        app.buttons["note.confirm"].tap()
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 4))
    }

    func testLongEditorInputSurvivesBackgroundButNotDiscard() {
        let app = launch()
        openDetail(app)
        reveal(app.buttons["note.add"], in: app); app.buttons["note.add"].tap()
        let text = String(repeating: "An extra detail to remember. ", count: 20) + "\nLast line."
        app.textViews["note.input"].tap(); app.textViews["note.input"].typeText(text)
        screenshot("Build2B-Note-Long-Input", app)
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.textViews["note.input"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.textViews["note.input"].value as? String, text)
        reveal(app.buttons["note.cancel"], in: app); app.buttons["note.cancel"].tap()
        XCTAssertTrue(app.buttons["note.keep"].waitForExistence(timeout: 3))
        app.buttons["note.confirm"].tap()
        XCTAssertTrue(app.buttons["note.add"].waitForExistence(timeout: 4))
        app.buttons["note.add"].tap()
        XCTAssertEqual(app.textViews["note.input"].value as? String, "")
    }
}
