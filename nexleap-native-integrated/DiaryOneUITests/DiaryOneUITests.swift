//
//  DiaryOneUITests.swift
//  DiaryOneUITests
//
//  Created by Gordon Hsing on 2026/8/31.
//

import XCTest

final class DiaryOneUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func keepScreenshot(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testFourRootTabsAndDisconnectedDeviceTruth() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        // APP116 replaces the scrolling Diary title with the approved fixed
        // brand/date/search header; keep checking the actual header controls.
        XCTAssertTrue(app.images["screen.diary.title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.images["screen.diary.title"].label, "Nexleap")
        XCTAssertTrue(app.buttons["diary.calendar.open"].exists)
        XCTAssertTrue(app.buttons["diary.search"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "Use only the Figma navigation bar.")
        keepScreenshot("Build1-Diary", app: app)

        app.buttons["tab.memory"].tap()
        XCTAssertTrue(app.staticTexts["screen.memory.title"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Captured by You"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists, "Do not reveal a second bar after changing tabs.")
        keepScreenshot("Build1-Memory", app: app)

        app.buttons["tab.device"].tap()
        XCTAssertTrue(app.staticTexts["screen.device.title"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Not connected"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        // APP116 supersedes inert availability rows with real local settings.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label == 'Unavailable'")).count > 0)
        XCTAssertFalse(app.buttons["device.sync"].exists)
        XCTAssertTrue(app.buttons["device.settings.icon"].exists)
        XCTAssertFalse(app.buttons["device.import.test"].exists, "Consumer must not expose the internal importer.")
        keepScreenshot("Build1-Device-Disconnected", app: app)

        app.buttons["tab.account"].tap()
        XCTAssertTrue(app.staticTexts["screen.account.title"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Local test profile"].exists)
        XCTAssertFalse(app.staticTexts["gordon@example.com"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        keepScreenshot("Build1-Account", app: app)
    }

    @MainActor
    func testDiarySearchEntersMemorySearch() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()

        XCTAssertTrue(app.buttons["diary.search"].waitForExistence(timeout: 5))
        app.buttons["diary.search"].tap()

        XCTAssertTrue(app.staticTexts["screen.memory.title"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.textFields["memory.search"].exists)
    }

    @MainActor
    func testEmptyArchiveCalendarJumpDoesNotInventOrDuplicateContent() throws {
        let app = XCUIApplication()
        app.launchArguments.append("-ui-testing")
        app.launch()
        XCTAssertTrue(app.staticTexts["No recordings today."].waitForExistence(timeout: 5))
        let calendar = app.buttons["diary.calendar.open"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.tap()
        XCTAssertTrue(app.buttons["diary.calendar.close"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tab.device"].isHittable,
                       "The calendar must block underlying tab controls while modal.")
        XCTAssertFalse(app.buttons["Next month"].isEnabled)
        app.buttons["Previous month"].tap()
        XCTAssertTrue(app.buttons["Next month"].isEnabled)
        app.buttons["Day 1"].tap()

        XCTAssertTrue(app.staticTexts["No memories for this day."].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "No memories for this day.").count, 1)
        let calendarClosed = expectation(for: NSPredicate(format: "exists == false"),
                                         evaluatedWith: app.buttons["diary.calendar.close"])
        wait(for: [calendarClosed], timeout: 3)
        XCTAssertTrue((app.buttons["diary.calendar.open"].value as? String)?.hasSuffix("-01") == true,
                      "The fixed reading date must follow the selected civil day.")
        XCTAssertTrue(app.buttons["tab.device"].isHittable, "Dismissing the calendar restores tab interaction.")
        keepScreenshot("Build2A-Empty-Past-Day", app: app)

        app.buttons["tab.device"].tap()
        XCTAssertTrue(app.staticTexts["Not connected"].waitForExistence(timeout: 2))
        app.buttons["tab.diary"].tap()
        XCTAssertTrue(app.staticTexts["No memories for this day."].waitForExistence(timeout: 2))
    }
}
