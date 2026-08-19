//
//  BetTests.swift
//  KellyCalculatorTests
//
//  What: Unit tests for `Bet`'s computed properties (`edge`, `profitLoss`).
//  Why: These derive user-facing numbers (edge indicator, result card,
//  history ROI) directly from stored bet fields, so their formulas must be
//  pinned exactly against fixed fixtures.
//

import XCTest
@testable import KellyCalculator

final class BetTests: XCTestCase {

    /// `edge` must equal `estimatedWinProbability - 1 / decimalOdds` exactly.
    func testEdgeMatchesFormula() throws {
        let bet = TestFixtures.wonBet
        let expectedEdge = bet.estimatedWinProbability - 1 / bet.decimalOdds
        XCTAssertEqual(bet.edge, expectedEdge, accuracy: 1e-9)
        XCTAssertEqual(bet.edge, 0.1, accuracy: 1e-9)
    }

    /// A `.won` bet's profit/loss is `stake * (decimalOdds - 1)`.
    func testProfitLossWon() {
        let bet = TestFixtures.wonBet
        XCTAssertEqual(bet.profitLoss, bet.stake * (bet.decimalOdds - 1), accuracy: 1e-9)
        XCTAssertEqual(bet.profitLoss, 100, accuracy: 1e-9)
    }

    /// A `.lost` bet's profit/loss is `-stake`.
    func testProfitLossLost() {
        let bet = TestFixtures.lostBet
        XCTAssertEqual(bet.profitLoss, -bet.stake, accuracy: 1e-9)
        XCTAssertEqual(bet.profitLoss, -50, accuracy: 1e-9)
    }

    /// A `.push` bet's profit/loss is `0`.
    func testProfitLossPush() {
        let bet = TestFixtures.pushBet
        XCTAssertEqual(bet.profitLoss, 0, accuracy: 1e-9)
    }

    /// A `.pending` bet's profit/loss is `0`, and it has no `settledAt`.
    func testProfitLossPending() {
        let bet = TestFixtures.pendingBet
        XCTAssertEqual(bet.profitLoss, 0, accuracy: 1e-9)
        XCTAssertNil(bet.settledAt)
    }

    /// `impliedProbability` matches `1 / decimalOdds` for a bet with valid odds.
    func testImpliedProbability() throws {
        let bet = TestFixtures.wonBet
        XCTAssertEqual(bet.impliedProbability, 0.5, accuracy: 1e-9)
    }

    // MARK: - Adversarial: formulas away from the "nice" 2.0 odds fixtures

    /// `edge` and `.won` `profitLoss` at 1.5 decimal odds. No `TestFixtures`
    /// bet has this shape (the only odds=1.5 fixture, `pendingBet`, is
    /// `.pending`), so this pins both formulas away from the round 2.0 odds
    /// used by most fixtures -- guards against a refactor that special-cases
    /// `decimalOdds == 2.0` (e.g. an American-odds shortcut of `b = 1`).
    func testEdgeAndProfitLossWonAtOneAndHalfDecimalOdds() throws {
        let bet = Bet(
            id: try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000099")),
            event: "Lakers @ Celtics",
            selection: "Celtics -4.5",
            decimalOdds: 1.5,
            estimatedWinProbability: 0.7,
            stake: 100,
            placedAt: TestFixtures.placedAt,
            result: .won,
            settledAt: TestFixtures.settledAt
        )
        let expectedEdge = 0.7 - 1 / 1.5
        XCTAssertEqual(bet.edge, expectedEdge, accuracy: 1e-9)
        XCTAssertEqual(bet.profitLoss, bet.stake * (bet.decimalOdds - 1), accuracy: 1e-9)
        XCTAssertEqual(bet.profitLoss, 50, accuracy: 1e-9)
    }
}
