//
//  KellyCalculatorMathTests.swift
//  KellyCalculatorTests
//
//  What: The crown-jewel pure-math test suite for `KellyCalculator`
//  (HANDOFF §9.1/§9.2) — Kelly fraction, odds conversion, and deterministic
//  bankroll simulation.
//  Why: This is pure domain logic with no dependencies, so every edge case
//  is cheap to pin exactly. Doubles are asserted with accuracy 1e-9.
//  Simulation is asserted structurally (shape, determinism) — never against
//  hardcoded trajectory values, since the exact draw-to-outcome mapping is
//  an implementation detail that legitimately can be refactored.
//

import XCTest
@testable import KellyCalculator

final class KellyCalculatorMathTests: XCTestCase {

    // MARK: - kellyFraction

    /// Classic textbook example: positive edge produces a positive fraction.
    func testKellyFractionPositiveEdge() {
        let fraction = KellyCalculator.kellyFraction(probability: 0.6, decimalOdds: 2.0)
        XCTAssertEqual(fraction, 0.2, accuracy: 1e-9)
    }

    /// A fair bet (probability matches implied probability) has zero edge.
    func testKellyFractionFairBet() {
        let fraction = KellyCalculator.kellyFraction(probability: 0.5, decimalOdds: 2.0)
        XCTAssertEqual(fraction, 0, accuracy: 1e-9)
    }

    /// Negative edge produces a negative raw fraction (intentional — see
    /// `recommendedFraction` for the floored-at-zero variant).
    func testKellyFractionNegativeEdge() {
        let fraction = KellyCalculator.kellyFraction(probability: 0.4, decimalOdds: 2.0)
        XCTAssertEqual(fraction, -0.2, accuracy: 1e-9)
        XCTAssertLessThan(fraction, 0)
    }

    /// Certain win (p=1) recommends staking the full bankroll.
    func testKellyFractionCertainWin() {
        let fraction = KellyCalculator.kellyFraction(probability: 1.0, decimalOdds: 2.0)
        XCTAssertEqual(fraction, 1.0, accuracy: 1e-9)
    }

    /// Invalid odds (<= 1) guard returns 0 rather than dividing by zero.
    func testKellyFractionInvalidOdds() {
        XCTAssertEqual(KellyCalculator.kellyFraction(probability: 0.6, decimalOdds: 1.0), 0, accuracy: 1e-9)
        XCTAssertEqual(KellyCalculator.kellyFraction(probability: 0.6, decimalOdds: 0.5), 0, accuracy: 1e-9)
    }

    // MARK: - recommendedFraction

    /// Zero probability floors at 0 (raw kellyFraction would be negative).
    func testRecommendedFractionZeroProbability() {
        let fraction = KellyCalculator.recommendedFraction(probability: 0, decimalOdds: 2.0)
        XCTAssertEqual(fraction, 0, accuracy: 1e-9)
    }

    /// A negative-edge input is floored at 0, not left negative.
    func testRecommendedFractionFloorsNegativeEdge() {
        let fraction = KellyCalculator.recommendedFraction(probability: 0.4, decimalOdds: 2.0)
        XCTAssertEqual(fraction, 0, accuracy: 1e-9)
    }

    // MARK: - fractionalKelly

    /// Quarter Kelly scales the raw fraction by the multiplier.
    func testFractionalKellyQuarter() {
        let fraction = KellyCalculator.fractionalKelly(probability: 0.6, decimalOdds: 2.0, multiplier: 0.25)
        XCTAssertEqual(fraction, 0.05, accuracy: 1e-9)
    }

    // MARK: - expectedValue

    func testExpectedValuePositiveEdge() {
        let ev = KellyCalculator.expectedValue(probability: 0.6, decimalOdds: 2.0)
        XCTAssertEqual(ev, 0.2, accuracy: 1e-9)
    }

    // MARK: - American <-> decimal odds

    func testAmericanToDecimalPositive() {
        XCTAssertEqual(KellyCalculator.americanToDecimal(150), 2.5, accuracy: 1e-9)
    }

    func testAmericanToDecimalNegative() {
        XCTAssertEqual(KellyCalculator.americanToDecimal(-200), 1.5, accuracy: 1e-9)
    }

    func testDecimalToAmericanFavoriteToUnderdog() {
        XCTAssertEqual(KellyCalculator.decimalToAmerican(2.5), 150)
    }

    func testDecimalToAmericanFavorite() {
        XCTAssertEqual(KellyCalculator.decimalToAmerican(1.5), -200)
    }

    // MARK: - simulateBankroll (structural)

    /// Trajectory length is always `bets + 1`.
    func testSimulateBankrollLength() {
        var generator = SeededRandomGenerator(seed: 42)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 0.6,
            decimalOdds: 2.0,
            bets: 50,
            using: &generator
        )
        XCTAssertEqual(trajectory.count, 51)
    }

    /// Index 0 is always the starting bankroll, untouched.
    func testSimulateBankrollFirstElementIsStartingBankroll() throws {
        var generator = SeededRandomGenerator(seed: 7)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 0.6,
            decimalOdds: 2.0,
            bets: 20,
            using: &generator
        )
        let first = try XCTUnwrap(trajectory.first)
        XCTAssertEqual(first, 1000, accuracy: 1e-9)
    }

    /// The same seed must produce an identical trajectory across independent runs.
    func testSimulateBankrollSameSeedProducesIdenticalTrajectory() {
        var generatorA = SeededRandomGenerator(seed: 99)
        var generatorB = SeededRandomGenerator(seed: 99)

        let trajectoryA = KellyCalculator.simulateBankroll(
            startingBankroll: 500,
            fraction: 0.25,
            probability: 0.55,
            decimalOdds: 2.0,
            bets: 100,
            using: &generatorA
        )
        let trajectoryB = KellyCalculator.simulateBankroll(
            startingBankroll: 500,
            fraction: 0.25,
            probability: 0.55,
            decimalOdds: 2.0,
            bets: 100,
            using: &generatorB
        )

        XCTAssertEqual(trajectoryA, trajectoryB)
    }

    /// Different seeds must (in general) diverge from each other.
    func testSimulateBankrollDifferentSeedsProduceDifferentTrajectories() {
        var generatorA = SeededRandomGenerator(seed: 1)
        var generatorB = SeededRandomGenerator(seed: 2)

        let trajectoryA = KellyCalculator.simulateBankroll(
            startingBankroll: 500,
            fraction: 0.25,
            probability: 0.55,
            decimalOdds: 2.0,
            bets: 100,
            using: &generatorA
        )
        let trajectoryB = KellyCalculator.simulateBankroll(
            startingBankroll: 500,
            fraction: 0.25,
            probability: 0.55,
            decimalOdds: 2.0,
            bets: 100,
            using: &generatorB
        )

        XCTAssertNotEqual(trajectoryA, trajectoryB)
    }

    // MARK: - simulateBankrollTrials (structural)

    /// Calling the trials API twice with the same base seed is fully
    /// deterministic and produces identical shape trials x (bets + 1).
    func testSimulateBankrollTrialsIsDeterministicAndCorrectlyShaped() {
        let trialsCount = 10
        let betsCount = 100

        let resultsA = KellyCalculator.simulateBankrollTrials(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 0.6,
            decimalOdds: 2.0,
            bets: betsCount,
            trials: trialsCount,
            baseSeed: 123
        )
        let resultsB = KellyCalculator.simulateBankrollTrials(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 0.6,
            decimalOdds: 2.0,
            bets: betsCount,
            trials: trialsCount,
            baseSeed: 123
        )

        XCTAssertEqual(resultsA.count, trialsCount)
        for trajectory in resultsA {
            XCTAssertEqual(trajectory.count, betsCount + 1)
        }
        XCTAssertEqual(resultsA, resultsB)
    }

    // MARK: - Adversarial: decimalToAmerican +100 boundary (QA MUST-ADD #1)

    /// Pins the `>=` (not `>`) boundary at exactly 2.0 decimal odds. A
    /// refactor that flips the comparison to `>` would silently return
    /// -100 here instead of +100.
    func testDecimalToAmericanExactlyTwoIsPlusOneHundred() {
        XCTAssertEqual(KellyCalculator.decimalToAmerican(2.0), 100)
    }

    // MARK: - Adversarial: fractionalKelly uses raw kellyFraction (QA MUST-ADD #2)

    /// `fractionalKelly` must scale the RAW (unfloored) `kellyFraction`, so
    /// a negative-edge input stays negative after scaling -- this is what
    /// distinguishes it from `recommendedFraction`, which floors at zero.
    func testFractionalKellyScalesRawNegativeEdgeStaysNegative() {
        let fraction = KellyCalculator.fractionalKelly(probability: 0.4, decimalOdds: 2.0, multiplier: 0.5)
        XCTAssertEqual(fraction, -0.1, accuracy: 1e-9)
        XCTAssertLessThan(fraction, 0)
    }

    // MARK: - Adversarial: decimal <-> American round trips

    /// Round trip decimal -> American -> decimal is lossless for "clean"
    /// decimal odds that map to whole-number American odds.
    func testDecimalToAmericanRoundTripCleanValues() {
        let decimals: [Double] = [2.5, 1.5, 3.0, 1.25]
        for decimal in decimals {
            let american = KellyCalculator.decimalToAmerican(decimal)
            let roundTripped = KellyCalculator.americanToDecimal(american)
            XCTAssertEqual(roundTripped, decimal, accuracy: 1e-9, "round trip failed for decimal \(decimal)")
        }
    }

    /// Round trip American -> decimal -> American is lossless for whole
    /// American odds values, including the +100 boundary.
    func testAmericanToDecimalRoundTripCleanValues() {
        let americans = [150, -200, 100]
        for american in americans {
            let decimal = KellyCalculator.americanToDecimal(american)
            let roundTripped = KellyCalculator.decimalToAmerican(decimal)
            XCTAssertEqual(roundTripped, american, "round trip failed for american \(american)")
        }
    }

    // MARK: - Adversarial: kellyFraction defensive probability clamps

    /// A probability above 1.0 is defensively clamped to 1.0 before the
    /// formula runs -- result must equal the p=1.0 endpoint exactly, not
    /// NaN or unclamped garbage.
    func testKellyFractionClampsProbabilityAboveOneToEndpoint() {
        let clamped = KellyCalculator.kellyFraction(probability: 1.5, decimalOdds: 2.0)
        let endpoint = KellyCalculator.kellyFraction(probability: 1.0, decimalOdds: 2.0)
        XCTAssertTrue(clamped.isFinite)
        XCTAssertEqual(clamped, endpoint, accuracy: 1e-9)
    }

    /// A probability below 0.0 is defensively clamped to 0.0 before the
    /// formula runs -- result must equal the p=0.0 endpoint exactly, not
    /// NaN or unclamped garbage.
    func testKellyFractionClampsProbabilityBelowZeroToEndpoint() {
        let clamped = KellyCalculator.kellyFraction(probability: -0.5, decimalOdds: 2.0)
        let endpoint = KellyCalculator.kellyFraction(probability: 0.0, decimalOdds: 2.0)
        XCTAssertTrue(clamped.isFinite)
        XCTAssertEqual(clamped, endpoint, accuracy: 1e-9)
    }

    // MARK: - Adversarial: invalid-odds guard across all three Kelly funcs

    /// The `decimalOdds <= 1` guard applies uniformly: `kellyFraction`,
    /// `recommendedFraction`, and `fractionalKelly` all return 0 rather than
    /// dividing by zero, at both the `== 1.0` boundary and `== 0.0`.
    func testInvalidOddsGuardAppliesToAllThreeKellyFunctions() {
        for invalidOdds: Double in [1.0, 0.0] {
            XCTAssertEqual(KellyCalculator.kellyFraction(probability: 0.6, decimalOdds: invalidOdds), 0, accuracy: 1e-9)
            XCTAssertEqual(KellyCalculator.recommendedFraction(probability: 0.6, decimalOdds: invalidOdds), 0, accuracy: 1e-9)
            XCTAssertEqual(KellyCalculator.fractionalKelly(probability: 0.6, decimalOdds: invalidOdds, multiplier: 0.5), 0, accuracy: 1e-9)
        }
    }

    /// `recommendedFraction` must never return a negative value, across
    /// negative-edge, out-of-range-probability, and invalid-odds inputs.
    func testRecommendedFractionNeverNegative() {
        let cases: [(probability: Double, decimalOdds: Double)] = [
            (0.4, 2.0),   // negative edge
            (-0.5, 2.0),  // clamps to p=0
            (1.5, 2.0),   // clamps to p=1
            (0.6, 0.5),   // invalid odds
            (0.6, 1.0)    // invalid odds boundary
        ]
        for testCase in cases {
            let fraction = KellyCalculator.recommendedFraction(probability: testCase.probability, decimalOdds: testCase.decimalOdds)
            XCTAssertGreaterThanOrEqual(fraction, 0, "recommendedFraction went negative for p=\(testCase.probability), odds=\(testCase.decimalOdds)")
        }
    }

    // MARK: - Adversarial: expectedValue sign

    /// Negative-edge input produces a negative expected value.
    func testExpectedValueNegativeEdgeIsNegative() {
        let ev = KellyCalculator.expectedValue(probability: 0.4, decimalOdds: 2.0)
        XCTAssertEqual(ev, -0.2, accuracy: 1e-9)
        XCTAssertLessThan(ev, 0)
    }

    /// A fair bet (no edge) has expected value exactly 0.
    func testExpectedValueZeroEdgeIsZero() {
        let ev = KellyCalculator.expectedValue(probability: 0.5, decimalOdds: 2.0)
        XCTAssertEqual(ev, 0, accuracy: 1e-9)
    }

    // MARK: - Adversarial: degenerate odds conversion boundaries

    /// American odds `0` is the documented degenerate/unset case and maps
    /// to decimal odds `1.0` (no payout multiplier).
    func testAmericanToDecimalZeroIsDegenerateOne() {
        XCTAssertEqual(KellyCalculator.americanToDecimal(0), 1.0, accuracy: 1e-9)
    }

    /// Decimal odds at or below 1.0 are degenerate (no payout above stake)
    /// and the guard returns American odds `0` rather than a nonsensical value.
    func testDecimalToAmericanGuardsSubOneOdds() {
        XCTAssertEqual(KellyCalculator.decimalToAmerican(1.0), 0)
        XCTAssertEqual(KellyCalculator.decimalToAmerican(0.9), 0)
    }

    // MARK: - Adversarial: simulateBankroll fraction clamp

    /// A negative `fraction` is clamped to 0 -- bankroll stays flat and
    /// every value remains finite and non-negative, matching the documented
    /// `[0, 1]` clamp.
    func testSimulateBankrollClampsNegativeFraction() {
        var generator = SeededRandomGenerator(seed: 55)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: -0.5,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 30,
            using: &generator
        )
        for value in trajectory {
            XCTAssertTrue(value.isFinite)
            XCTAssertGreaterThanOrEqual(value, 0)
        }
        XCTAssertTrue(trajectory.allSatisfy { $0 == 1000 })
    }

    /// A `fraction` above 1.0 is clamped to 1.0 -- bankroll may hit exactly
    /// 0 on a loss (all-in stake) but must never go negative or non-finite.
    func testSimulateBankrollClampsFractionAboveOne() {
        var generator = SeededRandomGenerator(seed: 66)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 1.5,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 30,
            using: &generator
        )
        for value in trajectory {
            XCTAssertTrue(value.isFinite)
            XCTAssertGreaterThanOrEqual(value, 0)
        }
    }

    /// `fraction == 0` means every bet stakes nothing -- the trajectory is
    /// perfectly flat at the starting bankroll regardless of win/loss draws.
    func testSimulateBankrollZeroFractionIsFlatTrajectory() {
        var generator = SeededRandomGenerator(seed: 77)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 40,
            using: &generator
        )
        XCTAssertTrue(trajectory.allSatisfy { $0 == 1000 })
    }

    // MARK: - Adversarial: simulateBankroll deterministic win/loss extremes

    /// `probability == 1.0` (certain win) with `decimalOdds > 1` means every
    /// draw is a win (a draw in `[0, 1)` is always `< 1.0`), so bankroll is
    /// strictly monotonically increasing.
    func testSimulateBankrollCertainWinIsStrictlyIncreasing() {
        var generator = SeededRandomGenerator(seed: 11)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 1.0,
            decimalOdds: 2.0,
            bets: 25,
            using: &generator
        )
        for index in 1..<trajectory.count {
            XCTAssertGreaterThan(trajectory[index], trajectory[index - 1], "bankroll did not strictly increase at index \(index)")
        }
    }

    /// `probability == 0.0` (certain loss) means every draw is a loss (no
    /// draw is `< 0.0`), so bankroll is strictly monotonically decreasing
    /// (each bet multiplies by `(1 - fraction)`).
    func testSimulateBankrollCertainLossIsStrictlyDecreasing() {
        var generator = SeededRandomGenerator(seed: 22)
        let trajectory = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0.1,
            probability: 0.0,
            decimalOdds: 2.0,
            bets: 25,
            using: &generator
        )
        for index in 1..<trajectory.count {
            XCTAssertLessThan(trajectory[index], trajectory[index - 1], "bankroll did not strictly decrease at index \(index)")
        }
    }

    // MARK: - Adversarial: simulateBankrollTrials seed derivation

    /// Distinct trials within a single call must use distinct effective
    /// seeds (`baseSeed &+ trialIndex`) -- their trajectories should not be
    /// identical.
    func testSimulateBankrollTrialsDifferentTrialsDiverge() throws {
        let results = KellyCalculator.simulateBankrollTrials(
            startingBankroll: 1000,
            fraction: 0.2,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 50,
            trials: 2,
            baseSeed: 500
        )
        let trial0 = try XCTUnwrap(results.first)
        let trial1 = try XCTUnwrap(results.last)
        XCTAssertNotEqual(trial0, trial1)
    }

    /// Pins the exact seed-derivation formula: trial 0 of
    /// `simulateBankrollTrials(baseSeed: S)` must equal `simulateBankroll`
    /// run standalone with a fresh `SeededRandomGenerator(seed: S)` -- i.e.
    /// trial 0 uses `baseSeed &+ 0`, not some other offset.
    func testSimulateBankrollTrialsTrialZeroMatchesFreshGeneratorAtBaseSeed() throws {
        let baseSeed: UInt64 = 900
        let trialsResult = KellyCalculator.simulateBankrollTrials(
            startingBankroll: 1000,
            fraction: 0.2,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 40,
            trials: 3,
            baseSeed: baseSeed
        )
        var freshGenerator = SeededRandomGenerator(seed: baseSeed)
        let standalone = KellyCalculator.simulateBankroll(
            startingBankroll: 1000,
            fraction: 0.2,
            probability: 0.5,
            decimalOdds: 2.0,
            bets: 40,
            using: &freshGenerator
        )
        let trialZero = try XCTUnwrap(trialsResult.first)
        XCTAssertEqual(trialZero, standalone)
    }
}
