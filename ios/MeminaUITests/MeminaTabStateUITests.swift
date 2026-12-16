import XCTest

/// The product container mounts each tab root once and keeps it, so leaving a tab and coming back
/// keeps the search text, the scroll position and the result list.
@MainActor final class MeminaTabStateUITests: MeminaUITestCase {
    func testHomeShortcutsOpenUnfilteredTalksAndParticipantsForThePeriod() {
        let app = launchApp(["-memina-home-fixture"], reducedMotion: true, ready: { $0.buttons["home-talks"] })
        app.buttons["new-tab-conversations"].tap()
        app.buttons["Favorites"].tap()
        XCTAssertTrue(app.buttons["Favorites"].isSelected)
        app.buttons["new-tab-home"].tap()
        XCTAssertEqual(app.buttons["home-talks"].label, "5 talks")
        app.buttons["home-talks"].tap()
        XCTAssertTrue(app.buttons["talks-new-toggle"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["All talks"].isSelected)
        app.buttons["new-tab-people"].tap()
        app.buttons["Likes"].tap()
        XCTAssertTrue(app.buttons["Likes"].isSelected)
        app.buttons["new-tab-home"].tap()
        app.buttons["talk-date-previous"].tap()
        XCTAssertTrue(waitUntil { app.buttons["home-people"].label == "2 identified people" })
        app.buttons["home-people"].tap()
        let showAll = app.buttons["people-show-all"]
        XCTAssertTrue(showAll.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Participants"].isSelected)
        let people = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "person-card-"))
        XCTAssertEqual(people.count, 2)
        showAll.tap()
        XCTAssertTrue(app.buttons["people-toggle-known"].waitForExistence(timeout: 4))
        XCTAssertGreaterThan(people.count, 2)
        app.buttons["Likes"].tap()
        app.buttons["new-tab-home"].tap()
        app.buttons["new-tab-people"].tap()
        XCTAssertTrue(app.buttons["Likes"].isSelected)
        XCTAssertFalse(showAll.exists)
        app.buttons["new-tab-home"].tap()
        app.buttons["home-people"].tap()
        XCTAssertTrue(showAll.waitForExistence(timeout: 4))
        XCTAssertEqual(people.count, 2)
    }

    func testPeopleMatchesTalksHeaderAndFirstSection() {
        let app = launchApp(["-memina-home-fixture"], ready: { $0.buttons["new-tab-conversations"] })
        app.buttons["new-tab-conversations"].tap()
        let firstGroup = app.buttons["talks-new-toggle"]
        XCTAssertTrue(firstGroup.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForStableFrame(firstGroup))
        let date = app.buttons["talk-date-picker"].frame
        let search = app.buttons["selected-search-open"].frame
        let firstGroupY = firstGroup.frame.minY

        app.buttons["new-tab-people"].tap()
        let known = app.buttons["people-toggle-known"]
        XCTAssertTrue(known.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForStableFrame(known))
        XCTAssertEqual(app.buttons["talk-date-picker"].frame, date)
        XCTAssertEqual(app.buttons["selected-search-open"].frame, search)
        XCTAssertEqual(known.frame.minY, firstGroupY, accuracy: 0.5)
    }

    func testAddVoiceKeepsSearchAlignedWithTalks() {
        let app = launchApp(["-memina-floating-navigation", "-memina-own-library"],
                            ready: { $0.buttons["new-tab-conversations"] })
        app.buttons["new-tab-conversations"].tap()
        let search = app.buttons["selected-search-open"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForStableFrame(search))
        let talksFrame = search.frame

        app.buttons["new-tab-people"].tap()
        let addVoice = app.buttons["people-voice-setup"]
        XCTAssertTrue(addVoice.waitForExistence(timeout: 4))
        XCTAssertTrue(waitForStableFrame(addVoice))
        XCTAssertEqual(search.frame, talksFrame)
        XCTAssertEqual(addVoice.frame.minY, talksFrame.minY, accuracy: 0.5)
        XCTAssertEqual(addVoice.frame.height, talksFrame.height, accuracy: 0.5)
    }

    func testEmptyLibraryTabsKeepResponding() {
        let app = launchApp(["-memina-floating-navigation", "-memina-own-library"],
                            ready: { $0.buttons["new-tab-home"] })
        let destinations = [
            ("conversations", "talks-empty"),
            ("people", "people-empty-title"),
            ("home", "home-t3-canvas"),
        ]
        for _ in 0..<2 {
            for (tab, page) in destinations {
                app.buttons["new-tab-\(tab)"].tap()
                XCTAssertTrue(app.descendants(matching: .any)[page].firstMatch.waitForExistence(timeout: 3), tab)
            }
        }
    }

    func testRootScrollViewsContinueBehindTheDock() {
        let app = launch()
        for tab in ["home", "conversations", "people", "more"] {
            let button = app.buttons["new-tab-\(tab)"]
            button.tap()
            XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 3))
            let scroll = app.scrollViews.firstMatch
            XCTAssertTrue(scroll.waitForExistence(timeout: 3))
            waitForStableFrame(scroll)
            XCTAssertGreaterThan(scroll.frame.maxY, button.frame.minY, tab)
            scroll.swipeUp()
            XCTAssertGreaterThan(scroll.frame.maxY, button.frame.minY, tab)
            XCTAssertTrue(button.isHittable, tab)
            if tab == "more" {
                let lastRow = app.links["more-about"]
                waitForStableFrame(lastRow)
                XCTAssertLessThan(lastRow.frame.maxY, button.frame.minY)
            }
        }
    }

    func testTabsKeepSearchAndScrollAcrossSwitches() throws {
        let app = launch()
        app.buttons["new-tab-people"].tap()
        let open = app.buttons["selected-search-open"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        forceTap(open)
        let field = app.textFields["selected-search-input"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("Maya\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Maya Chen"].waitForExistence(timeout: 4))

        app.buttons["new-tab-conversations"].tap()
        let scroll = app.scrollViews["talks-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 4))
        scroll.swipeUp()
        let card = try firstVisibleCard(in: app)
        let cardID = card.identifier
        let cardY = card.frame.minY
        capture(app, "talks-scrolled")

        for tab in ["home", "more"] {
            app.buttons["new-tab-\(tab)"].tap()
            XCTAssertTrue(app.buttons["new-tab-\(tab)"].wait(for: \.isSelected, toEqual: true, timeout: 3))
            // Only the visible root is reachable; hidden roots leave the accessibility tree.
            XCTAssertTrue(app.scrollViews["talks-scroll"].waitForNonExistence(timeout: 2), tab)
            capture(app, "root-\(tab)")
        }

        app.buttons["new-tab-people"].tap()
        XCTAssertTrue(app.staticTexts["Maya Chen"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Alex Morgan"].exists, "the People search survived the tab switch")
        capture(app, "people-search-kept")

        app.buttons["new-tab-conversations"].tap()
        let returned = app.descendants(matching: .any)[cardID]
        XCTAssertTrue(returned.waitForExistence(timeout: 4))
        waitForStableFrame(returned)
        XCTAssertEqual(returned.frame.minY, cardY, accuracy: 2, "the Talks scroll position survived the tab switch")
        capture(app, "talks-scroll-kept")
    }

    /// Home and the libraries now present the same compact profile header.
    func testCompactProfileHeaderStaysReachableWhileScrolling() {
        verifyProfileHeader(extra: [], screenshot: "profile")
    }

    func testProfileHeaderAtAccessibilityTextSize() {
        verifyProfileHeader(extra: ["-memina-navigation-large"], screenshot: "profile-large")
    }

    private func verifyProfileHeader(extra: [String], screenshot: String) {
        let app = launch(extra)
        let talks = app.buttons["new-tab-conversations"]
        talks.tap()
        let account = app.buttons["memina-account"]
        XCTAssertTrue(account.waitForExistence(timeout: 4))
        account.tap()
        let back = app.buttons["profile-back"]
        let title = app.staticTexts["profile-page-title"]
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        XCTAssertTrue(title.exists)
        waitForStableFrame(back)
        XCTAssertEqual(title.label, "Your profile")
        // Accessibility frames can land a floating-point ULP below the rendered size.
        XCTAssertGreaterThanOrEqual(back.frame.width.nextUp, 44)
        XCTAssertGreaterThanOrEqual(back.frame.height.nextUp, 44)
        XCTAssertEqual(back.frame.minX, app.frame.minX + 12, accuracy: 1)
        XCTAssertEqual(title.frame.minX, back.frame.maxX, accuracy: 1)
        XCTAssertLessThanOrEqual(title.frame.maxX, app.frame.maxX)
        let headerY = title.frame.minY
        capture(app, "\(screenshot)-top")
        app.scrollViews["profile-scroll"].swipeUp()
        waitForStableFrame(title)
        XCTAssertEqual(title.frame.minY, headerY, accuracy: 1)
        XCTAssertTrue(back.isHittable)
        capture(app, "\(screenshot)-scrolled")
        back.tap()
        XCTAssertTrue(talks.wait(for: \.isSelected, toEqual: true, timeout: 4))
    }

    func testAssistantSheetOpensAndClosesOverTheKeptRoots() {
        let app = launch()
        app.buttons["new-tab-people"].tap()
        let mi = app.buttons["new-open-memina"]
        XCTAssertTrue(mi.waitForExistence(timeout: 4))
        mi.tap()
        let close = app.buttons["chat-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        capture(app, "assistant-sheet")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["new-tab-people"].wait(for: \.isSelected, toEqual: true, timeout: 3))
    }

    /// The first talk card fully on screen once the list has stopped scrolling.
    private func firstVisibleCard(in app: XCUIApplication) throws -> XCUIElement {
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND NOT identifier BEGINSWITH %@",
                                  "talk-card-", "talk-card-metadata-"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 4))
        waitForStableFrame(cards.firstMatch)
        let visible = (0..<min(cards.count, 8)).map { cards.element(boundBy: $0) }.first { $0.isHittable }
        return try XCTUnwrap(visible, "No talk card is on screen after scrolling Talks")
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        launchApp(["-memina-talk-cards"] + extra, ready: { $0.buttons["new-tab-people"] })
    }
}
