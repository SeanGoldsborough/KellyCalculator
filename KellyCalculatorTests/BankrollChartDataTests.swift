//
//  BankrollChartDataTests.swift
//  KellyCalculatorTests
//
//  What: Tests the pure simulation/statistics functions on
//  `BankrollChartView` (`simulate`, `medianSeries`, `finalBankrolls`,
//  `percentile`, `expectedFinalBankroll`) — no UI, no `Chart` rendering.
//  Why: These are the only parts of the chart track with meaningful logic
//  to pin (median averaging, type-7 percentile interpolation, deterministic
//  simulation shape). The `body`/`Chart` layer is intentionally untested
//  here per the assignment scope.
//

import XCTest
@testable import KellyCalculator

final class BankrollChartDataTests: XCTestCase {

    // MARK: - medianSeries

    /// Odd trial count (3): median at each step is the sorted middle value.
    func testMedianSeriesThreeRowsOddCount() {
        let trials: [[Double]] = [
            [1, 2, 3],
            [4, 5, 6],
            [7, 8, 9]
        ]
        let result = BankrollChartView.medianSeries(trials)
        XCTAssertEqual(result, [4, 5, 6])
    }

    /// Even trial count (2): median at each step averages the two values.
    func testMedianSeriesTwoRowsEvenCountAverages() {
        let trials: [[Double]] = [
            [1, 3],
            [2, 4]
        ]
        let result = BankrollChartView.medianSeries(trials)
        XCTAssertEqual(result, [1.5, 3.5])
    }

    /// Even trial count (4): median at each step averages the two middle
    /// values of the sorted set.
    func testMedianSeriesFourRowsEvenCountAverages() {
        let trials: [[Double]] = [
            [1, 10],
            [2, 20],
            [3, 30],
            [4, 40]
        ]
        let result = BankrollChartView.medianSeries(trials)
        XCTAssertEqual(result, [2.5, 25])
    }

    /// Empty input produces an empty series (documented behavior).
    func testMedianSeriesEmptyInputReturnsEmpty() {
        XCTAssertEqual(BankrollChartView.medianSeries([]), [])
    }

    // MARK: - finalBankrolls

    /// Extracts the last element of each non-empty trial.
    func testFinalBankrollsExtractsLastElementOfEachTrial() {
        let trials: [[Double]] = [
            [1000, 1100, 1210],
            [1000, 900, 950],
            [1000, 1050, 1000]
        ]
        XCTAssertEqual(BankrollChartView.finalBankrolls(trials), [1210, 950, 1000])
    }

    /// Empty trials (no steps at all) are skipped, not represented as 0.
    func testFinalBankrollsSkipsEmptyTrials() {
        let trials: [[Double]] = [[1000, 1100], [], [1000, 900]]
        XCTAssertEqual(BankrollChartView.finalBankrolls(trials), [1100, 900])
    }

    // MARK: - percentile

    /// Known 10-sample set (shuffled 1...10): type-7 interpolation at
    /// p=0.1, p=0.5, and p=0.9, pinned against hand-computed values.
    ///
    /// rank = (n - 1) * p = 9 * p:
    /// - p=0.1 -> rank=0.9 -> sorted[0] + 0.9*(sorted[1]-sorted[0]) = 1.9
    /// - p=0.5 -> rank=4.5 -> sorted[4] + 0.5*(sorted[5]-sorted[4]) = 5.5
    /// - p=0.9 -> rank=8.1 -> sorted[8] + 0.1*(sorted[9]-sorted[8]) = 9.1
    func testPercentileKnownTenSampleSet() {
        let shuffled: [Double] = [5, 3, 8, 1, 9, 2, 7, 4, 10, 6]

        XCTAssertEqual(BankrollChartView.percentile(shuffled, 0.10), 1.9, accuracy: 1e-9)
        XCTAssertEqual(BankrollChartView.percentile(shuffled, 0.50), 5.5, accuracy: 1e-9)
        XCTAssertEqual(BankrollChartView.percentile(shuffled, 0.90), 9.1, accuracy: 1e-9)
    }

    /// A single-element sample returns that value regardless of `p`.
    func testPercentileSingleElementReturnsThatValue() {
        XCTAssertEqual(BankrollChartView.percentile([42], 0.10), 42, accuracy: 1e-9)
        XCTAssertEqual(BankrollChartView.percentile([42], 0.90), 42, accuracy: 1e-9)
    }

    /// An empty sample returns 0 rather than trapping or dividing by zero.
    func testPercentileEmptySampleReturnsZero() {
        XCTAssertEqual(BankrollChartView.percentile([], 0.50), 0, accuracy: 1e-9)
    }

    // MARK: - simulate (structural shape)

    /// `simulate` always returns exactly `chartTrials` (10) trajectories,
    /// each of length `chartBets + 1` (101), each starting at
    /// `startingBankroll`.
    func testSimulateShapeIsTenTrialsOfOneHundredOneSteps() throws {
        let trials = BankrollChartView.simulate(
            startingBankroll: 1000,
            betFraction: 0.1,
            probability: 0.55,
            decimalOdds: 2.0
        )

        XCTAssertEqual(trials.count, 10)
        for trajectory in trials {
            XCTAssertEqual(trajectory.count, 101)
            let first = try XCTUnwrap(trajectory.first)
            XCTAssertEqual(first, 1000, accuracy: 1e-9)
        }
    }

    // MARK: - simulate (determinism)

    /// Two `simulate` calls with identical inputs must be element-wise
    /// equal — the chart is fully reproducible (HANDOFF §10.7).
    func testSimulateIsDeterministicAcrossCalls() {
        let trialsA = BankrollChartView.simulate(
            startingBankroll: 2500,
            betFraction: 0.05,
            probability: 0.6,
            decimalOdds: 1.9
        )
        let trialsB = BankrollChartView.simulate(
            startingBankroll: 2500,
            betFraction: 0.05,
            probability: 0.6,
            decimalOdds: 1.9
        )

        XCTAssertEqual(trialsA, trialsB)
    }

    // MARK: - expectedFinalBankroll

    /// Closed-form check: `startingBankroll * pow(1 + betFraction * EV, bets)`.
    func testExpectedFinalBankrollMatchesClosedForm() {
        let startingBankroll = 1000.0
        let betFraction = 0.1
        let probability = 0.6
        let decimalOdds = 2.0
        let bets = 50

        let ev = KellyCalculator.expectedValue(probability: probability, decimalOdds: decimalOdds)
        let expected = startingBankroll * pow(1 + betFraction * ev, Double(bets))

        let actual = BankrollChartView.expectedFinalBankroll(
            startingBankroll: startingBankroll,
            betFraction: betFraction,
            probability: probability,
            decimalOdds: decimalOdds,
            bets: bets
        )

        XCTAssertEqual(actual, expected, accuracy: 1e-6)
    }

    /// A zero-EV (fair) bet leaves the expected final bankroll unchanged
    /// from the starting bankroll, regardless of bet count.
    func testExpectedFinalBankrollFairBetIsUnchanged() {
        let actual = BankrollChartView.expectedFinalBankroll(
            startingBankroll: 1000,
            betFraction: 0.1,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 100
        )
        XCTAssertEqual(actual, 1000, accuracy: 1e-6)
    }
}
