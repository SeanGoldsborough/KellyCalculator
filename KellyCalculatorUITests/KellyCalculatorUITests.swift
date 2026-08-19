//
//  KellyCalculatorUITests.swift
//  KellyCalculatorUITests
//
//  What: Placeholder for the single happy-path UI smoke test (HANDOFF §9.1 #6).
//  Why: Track 0 ships a minimal launch test so the UI-test target builds and
//  runs. The UI track replaces it with the place-a-bet flow.
//

import XCTest

final class KellyCalculatorUITests: XCTestCase {
    @MainActor
    func testAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }
}
