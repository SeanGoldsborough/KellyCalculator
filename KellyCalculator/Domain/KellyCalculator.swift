//
//  KellyCalculator.swift
//  KellyCalculator
//
//  What: Pure, stateless Kelly Criterion math plus deterministic bankroll
//  Monte Carlo simulation.
//  Why: This is the domain "crown jewel" — every function is a static, pure
//  transform with no side effects and no dependencies beyond Swift stdlib
//  and `SeededRandomGenerator`, so it is trivially unit-testable and safe to
//  call from any layer (ViewModel, previews, tests) without setup.
//

import Foundation

/// Namespace for Kelly Criterion sizing math and bankroll simulation.
///
/// All functions are pure and static. Guard conditions on invalid input
/// (e.g. non-positive odds) return `0` rather than trapping, since this
/// code runs live against user-entered text-field values.
enum KellyCalculator {

    /// Computes the raw Kelly fraction f* = (b·p − q) / b, where
    /// `b = decimalOdds - 1` (net odds) and `q = 1 - p`.
    ///
    /// This is the *unclamped* Kelly fraction: it returns a negative value
    /// when the bettor's edge is negative (b·p < q), which is intentional —
    /// callers that only want a "how much to bet" answer should use
    /// `recommendedFraction`, which floors this at zero.
    ///
    /// - Parameters:
    ///   - probability: Estimated win probability. Defensively clamped to
    ///     `[0, 1]` before use.
    ///   - decimalOdds: Decimal odds (must be `> 1` to represent a payout).
    /// - Returns: The raw Kelly fraction, or `0` if `decimalOdds <= 1`
    ///   (which would make `b <= 0` and the formula undefined/degenerate).
    static func kellyFraction(probability: Double, decimalOdds: Double) -> Double {
        guard decimalOdds > 1 else { return 0 }
        let p = min(max(probability, 0), 1)
        let b = decimalOdds - 1
        let q = 1 - p
        return (b * p - q) / b
    }

    /// The Kelly fraction a user should actually stake: `max(0, kellyFraction(...))`.
    ///
    /// Floors the raw Kelly fraction at zero, since a negative-edge bet
    /// should never be recommended a positive-or-negative stake — it should
    /// simply not be recommended at all.
    ///
    /// - Parameters:
    ///   - probability: Estimated win probability.
    ///   - decimalOdds: Decimal odds.
    /// - Returns: The non-negative recommended stake fraction of bankroll.
    static func recommendedFraction(probability: Double, decimalOdds: Double) -> Double {
        max(0, kellyFraction(probability: probability, decimalOdds: decimalOdds))
    }

    /// Scales the raw Kelly fraction by a risk-control multiplier (e.g.
    /// 0.25 for Quarter Kelly, 0.5 for Half Kelly, 1.0 for Full Kelly).
    ///
    /// Uses the *raw* `kellyFraction` (not the floored `recommendedFraction`),
    /// so a negative-edge input still scales to a negative result — callers
    /// that want a UI-safe non-negative stake should combine this with their
    /// own zero-floor/edge gate.
    ///
    /// - Parameters:
    ///   - probability: Estimated win probability.
    ///   - decimalOdds: Decimal odds.
    ///   - multiplier: Fractional-Kelly risk-control multiplier.
    /// - Returns: `kellyFraction(...) * multiplier`.
    static func fractionalKelly(probability: Double, decimalOdds: Double, multiplier: Double) -> Double {
        kellyFraction(probability: probability, decimalOdds: decimalOdds) * multiplier
    }

    /// Computes the expected value per dollar staked: `p·(decimalOdds − 1) − (1 − p)`.
    ///
    /// - Parameters:
    ///   - probability: Estimated win probability.
    ///   - decimalOdds: Decimal odds.
    /// - Returns: Expected profit per dollar staked (positive is +EV).
    static func expectedValue(probability: Double, decimalOdds: Double) -> Double {
        probability * (decimalOdds - 1) - (1 - probability)
    }

    /// Converts American odds to decimal odds.
    ///
    /// - Parameter american: American odds, e.g. `+150` or `-200`. `0` is
    ///   treated as a degenerate/unset value.
    /// - Returns: `american/100 + 1` when positive; `100/|american| + 1`
    ///   when negative; `1.0` when `american == 0`.
    static func americanToDecimal(_ american: Int) -> Double {
        if american > 0 {
            return Double(american) / 100 + 1
        } else if american < 0 {
            return 100 / Double(abs(american)) + 1
        } else {
            return 1.0
        }
    }

    /// Converts decimal odds to American odds.
    ///
    /// - Parameter decimal: Decimal odds.
    /// - Returns: `0` if `decimal <= 1` (degenerate); otherwise
    ///   `round((decimal - 1) * 100)` for `decimal >= 2.0`, or
    ///   `round(-100 / (decimal - 1))` for `decimal < 2.0`.
    static func decimalToAmerican(_ decimal: Double) -> Int {
        guard decimal > 1 else { return 0 }
        let american = decimal >= 2.0
            ? (decimal - 1) * 100
            : -100 / (decimal - 1)
        return Int(american.rounded())
    }

    /// The market-implied win probability represented by decimal odds.
    ///
    /// - Parameter decimalOdds: Decimal odds.
    /// - Returns: `1 / decimalOdds`, or `0` if `decimalOdds <= 0`.
    static func impliedProbability(decimalOdds: Double) -> Double {
        decimalOdds > 0 ? 1 / decimalOdds : 0
    }

    /// Runs a single deterministic bankroll trajectory simulation.
    ///
    /// Determinism is owned entirely by this function: it does **not** use
    /// `Double.random(in:using:)` (whose stdlib range-mapping behavior is an
    /// undocumented implementation detail that can shift across toolchains
    /// and silently invalidate reproducibility). Instead each bet draws one
    /// `UInt64` from `generator` and maps its top 53 bits to a `Double` in
    /// `[0, 1)` via the standard "divide by 2^53" technique, matching the
    /// precision of a `Double`'s mantissa. A bet wins iff `draw < probability`.
    ///
    /// - Parameters:
    ///   - startingBankroll: Initial bankroll in dollars.
    ///   - fraction: Fraction of current bankroll staked per bet. Clamped to
    ///     `[0, 1]` defensively.
    ///   - probability: True win probability used to decide each bet's
    ///     outcome via the generator draw.
    ///   - decimalOdds: Decimal odds applied on a win.
    ///   - bets: Number of bets to simulate. Negative values are treated as 0.
    ///   - generator: A `RandomNumberGenerator` (typically `SeededRandomGenerator`)
    ///     supplying the draws; passed `inout` so callers retain the
    ///     post-simulation generator state if needed.
    /// - Returns: An array of length `bets + 1`, where index `0` is
    ///   `startingBankroll` and each subsequent index is the bankroll after
    ///   that bet.
    static func simulateBankroll(
        startingBankroll: Double,
        fraction: Double,
        probability: Double,
        decimalOdds: Double,
        bets: Int,
        using generator: inout some RandomNumberGenerator
    ) -> [Double] {
        let clampedFraction = min(max(fraction, 0), 1)
        var trajectory: [Double] = [startingBankroll]
        trajectory.reserveCapacity(max(bets, 0) + 1)
        var bankroll = startingBankroll

        for _ in 0..<max(bets, 0) {
            let bits = generator.next()
            let draw = Double(bits >> 11) * (1.0 / 9_007_199_254_740_992.0)
            if draw < probability {
                bankroll *= (1 + clampedFraction * (decimalOdds - 1))
            } else {
                bankroll *= (1 - clampedFraction)
            }
            trajectory.append(bankroll)
        }

        return trajectory
    }

    /// Runs `trials` independent bankroll simulations, each with its own
    /// deterministic seed derived from `baseSeed`.
    ///
    /// Note (dependency direction): this function references the concrete
    /// `SeededRandomGenerator` type rather than being generic over
    /// `RandomNumberGenerator`. This is an intentional *downward* dependency
    /// on a stdlib-only Utilities type — Domain owns the determinism
    /// contract for simulation, so it pins the exact generator used here.
    ///
    /// - Parameters:
    ///   - startingBankroll: Initial bankroll in dollars, shared by every trial.
    ///   - fraction: Fraction of current bankroll staked per bet.
    ///   - probability: True win probability.
    ///   - decimalOdds: Decimal odds applied on a win.
    ///   - bets: Number of bets to simulate per trial.
    ///   - trials: Number of independent trials to run. Negative values are treated as 0.
    ///   - baseSeed: Seed for trial `0`; trial `i` uses `baseSeed &+ UInt64(i)`.
    /// - Returns: `trials` trajectories, each of length `bets + 1`.
    static func simulateBankrollTrials(
        startingBankroll: Double,
        fraction: Double,
        probability: Double,
        decimalOdds: Double,
        bets: Int,
        trials: Int,
        baseSeed: UInt64
    ) -> [[Double]] {
        var results: [[Double]] = []
        results.reserveCapacity(max(trials, 0))

        for trialIndex in 0..<max(trials, 0) {
            var generator = SeededRandomGenerator(seed: baseSeed &+ UInt64(trialIndex))
            let trajectory = simulateBankroll(
                startingBankroll: startingBankroll,
                fraction: fraction,
                probability: probability,
                decimalOdds: decimalOdds,
                bets: bets,
                using: &generator
            )
            results.append(trajectory)
        }

        return results
    }
}
