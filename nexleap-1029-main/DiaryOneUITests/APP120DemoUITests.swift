import XCTest
@MainActor final class APP120DemoUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure=false }
    private func launch(zh:Bool=false) -> XCUIApplication {
        let app=XCUIApplication(bundleIdentifier:"com.nexleap.diaryone.internal")
        app.launchEnvironment["APP120_DEMO_SESSION"]=UUID().uuidString
        app.launchEnvironment["APP120_LANGUAGE"]=zh ? "zh" : "en"
        app.launchEnvironment["APP120_APPEARANCE"]=zh ? "dark" : "light"
        app.launchArguments=["-AppleLanguages",zh ? "(zh-Hans)":"(en)","-AppleLocale",zh ? "zh_CN":"en_US","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryL"]
        app.launch(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout:15)); return app
    }
    private func capture(_ name:String,_ app:XCUIApplication) {
        let a=XCTAttachment(screenshot:app.screenshot()); a.name=name; a.lifetime = .keepAlways; add(a)
    }
    private func reveal(_ element:XCUIElement,_ app:XCUIApplication) {
        for _ in 0..<8 { if element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.isHittable,app.debugDescription)
    }
    func testChapterNotesSurviveRelaunchAndCanBeFound() {
        let app=launch(); capture("APP120-Life-Light",app)
        app.buttons["diary.chapter.canal"].tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout:5)); capture("APP120-Chapter-Hero",app)
        let add=app.buttons["note.add"]; reveal(add,app); add.tap()
        let input=app.textViews["note.input"]; XCTAssertTrue(input.waitForExistence(timeout:5)); input.tap(); input.typeText("Marmalade afternoon, worth keeping.")
        let save=app.buttons["note.save"]; reveal(save,app); save.tap()
        XCTAssertTrue(app.staticTexts["note.savedText"].waitForExistence(timeout:5)); capture("APP120-Note-Saved",app)
        app.terminate(); app.launch(); XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout:15))
        app.buttons["tab.memory"].tap(); app.buttons["memory.search.open"].tap()
        let search=app.textFields["memory.search"]; XCTAssertTrue(search.waitForExistence(timeout:4)); search.tap(); search.typeText("Marmalade"); search.typeText("\n")
        XCTAssertTrue(app.staticTexts["Following the water"].waitForExistence(timeout:8)); capture("APP120-Search-My-Note",app)
    }
    func testAhaOriginPopupAndShareFileSheet() {
        let app=launch(); app.buttons["demo.aha.water-pause"].tap()
        XCTAssertTrue(app.buttons["demo.aha.close"].waitForExistence(timeout:4)); capture("APP120-Aha-Popup",app)
        app.buttons["demo.aha.share"].tap(); let share=app.buttons["demo.share.system"]
        reveal(share,app); capture("APP120-Share-Preview",app); share.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout:10) || app.buttons["Copy"].waitForExistence(timeout:3),app.debugDescription)
        capture("APP120-System-Share",app)
    }
    func testGalleryOpensActualVideoAndDarkChineseChapter() {
        let app=launch(zh:true); capture("APP120-Life-Dark-ZH",app)
        app.buttons["tab.memory"].tap(); capture("APP120-Memory-Dark-ZH",app)
        app.buttons["demo.gallery.open"].tap()
        let original=app.buttons["demo.original.m87f2c79660b8"]; XCTAssertTrue(original.waitForExistence(timeout:4)); capture("APP120-Gallery-20-Videos",app); original.tap()
        XCTAssertTrue(app.buttons["demo.viewer.close"].waitForExistence(timeout:4)); capture("APP120-Original-Video",app)
        app.buttons["demo.viewer.close"].tap(); app.buttons["demo.gallery.close"].tap()
        let chapter=app.buttons["demo.collection.coffee"]; reveal(chapter,app); chapter.tap()
        XCTAssertTrue(app.buttons["demo.detail.back"].waitForExistence(timeout:4)); capture("APP120-Coffee-Dark-ZH",app)
        let note=app.buttons["note.add"]; reveal(note,app); capture("APP120-Coffee-Body-Dark-ZH",app)
    }
    func testAllSixChaptersAndStarsAreReachable() {
        let app=launch(); app.buttons["tab.memory"].tap()
        for id in ["canal","old-town","fishing","quieter-path","coffee","citywalk"] {
            let entry=app.buttons["demo.collection."+id]; reveal(entry,app); entry.tap()
            let back=app.buttons["demo.detail.back"]; XCTAssertTrue(back.waitForExistence(timeout:4))
            let star=app.buttons["demo.star."+id]; XCTAssertTrue(star.isHittable); star.tap(); XCTAssertEqual(star.value as? String,"Starred")
            capture("APP120-Detail-"+id,app); back.tap()
        }
    }
    func testOriginalPlaybackAndGeneratedPortraitViewer() {
        let app=launch(); app.buttons["tab.memory"].tap(); app.buttons["demo.gallery.open"].tap()
        app.buttons["demo.original.m87f2c79660b8"].tap()
        XCTAssertTrue(app.buttons["demo.viewer.close"].waitForExistence(timeout:4))
        let play=app.buttons["demo.video.play"]
        XCTAssertTrue(play.waitForExistence(timeout:5),app.debugDescription); play.tap()
        XCTAssertTrue(app.buttons["demo.video.pause"].waitForExistence(timeout:5),app.debugDescription)
        let advanced=XCTNSPredicateExpectation(predicate:NSPredicate(format:"NOT label BEGINSWITH '0:00'"),object:app.staticTexts["demo.video.time"])
        XCTAssertEqual(XCTWaiter.wait(for:[advanced],timeout:5),.completed)
        capture("APP120-Original-Playing",app)
        app.buttons["demo.viewer.close"].tap()
        let image=app.buttons["demo.generated.fish-01.png"]; reveal(image,app); image.tap()
        XCTAssertTrue(app.buttons["demo.viewer.close"].waitForExistence(timeout:4)); capture("APP120-Generated-Portrait",app)
        app.buttons["demo.viewer.close"].tap(); app.buttons["demo.gallery.close"].tap()
    }
    func testAhaStarAppearsInMemory() {
        let app=launch()
        let star=app.buttons["demo.star.water-pause"]; star.tap(); XCTAssertEqual(star.value as? String,"Starred")
        XCTAssertFalse(app.buttons["demo.aha.close"].exists)
        app.buttons["tab.memory"].tap()
        let saved=app.buttons["demo.starred.aha.water-pause"]; reveal(saved,app); capture("APP120-Starred-Aha",app); saved.tap()
        XCTAssertTrue(app.buttons["demo.viewer.close"].waitForExistence(timeout:4))
    }
}
