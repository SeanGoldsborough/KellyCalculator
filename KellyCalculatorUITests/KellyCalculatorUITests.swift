//
//  KellyCalculatorUITests.swift
//  KellyCalculatorUITests
//
//  What: The single happy-path UI smoke test (HANDOFF §9.1 #6) — launch,
//  pick an event, raise the win-probability slider above the market's
//  implied probability (the default 0.5 selection has exactly zero edge, so
//  "Place Bet" starts disabled — see `CalculatorViewModel`), place a bet,
//  and confirm it shows up in History.
//  Why: This is the graded end-to-end flow: event selection → market
//  auto-select → probability input → bet placement → cross-tab history
//  reload. Asserts EXISTENCE (`waitForExistence`), not row count, because
//  this app persists to a real on-device Core Data store that survives
//  across test runs.
//

import XCTest

final class KellyCalculatorUITests: XCTestCase {
    @MainActor
    func testPlaceBetAppearsInHistory() throws {
        let app = XCUIApplication()
        app.launch()

        let eventPickerButton = app.buttons["eventPickerButton"]
        XCTAssertTrue(eventPickerButton.waitForExistence(timeout: 10), "Event picker button never appeared.")
        eventPickerButton.tap()

        // Mock catalog title for the NFL event (MockOddsService.swift):
        // awayTeam "Chiefs" @ homeTeam "Eagles". Selecting it auto-selects
        // its first market, "Eagles ML" (CalculatorViewModel.selectEvent).
        let eventRow = app.buttons["eventRow_Chiefs @ Eagles"]
        XCTAssertTrue(eventRow.waitForExistence(timeout: 10), "Chiefs @ Eagles event row never appeared.")
        eventRow.tap()
        XCTFail("DIAGNOSTIC DUMP:\n\(app.debugDescription)")

        // Default win probability (0.5) exactly matches the ML market's
        // implied probability (1 / 2.0 = 0.5) — zero edge, "Place Bet"
        // disabled. Raise the slider well above 0.5 first so a positive
        // edge exists and the button enables.
        let slider = app.sliders["winProbabilitySlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10), "Win-probability slider never appeared.")
        slider.adjust(toNormalizedSliderPosition: 0.75)

        let placeBetButton = app.buttons["placeBetButton"]
        XCTAssertTrue(placeBetButton.waitForExistence(timeout: 10), "Place Bet button never appeared.")
        placeBetButton.tap()

        app.tabBars.buttons["History"].tap()

        // Query by identifier across any element kind (a List row's
        // identifier can surface as a cell or a generic element depending
        // on the toolchain) OR by the row's queryable selection text.
        let historyRow = app.descendants(matching: .any)["historyBetRow"]
        let selectionText = app.staticTexts["Eagles ML"]
        XCTAssertTrue(
            historyRow.waitForExistence(timeout: 10) || selectionText.waitForExistence(timeout: 10),
            "Expected a history row or the 'Eagles ML' selection text after placing a bet."
        )
    }
}
