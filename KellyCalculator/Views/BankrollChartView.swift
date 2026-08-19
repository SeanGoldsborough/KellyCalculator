//
//  BankrollChartView.swift
//  KellyCalculator
//
//  What: Monte Carlo bankroll simulation chart (HANDOFF §7.2) — runs
//  `KellyCalculator.simulateBankrollTrials` for 10 trials of 100 bets each
//  from a fixed deterministic seed, and renders every trial trajectory at
//  low opacity plus one bold median trajectory with Swift Charts. A stats
//  header above the chart shows starting bankroll, bet size, the
//  theoretical expected final bankroll, and the 10th/90th percentile of
//  the 10 simulated final outcomes.
//  Why: Self-contained, stateless view — no ViewModel, no persistence,
//  every input supplied by the caller (Track E's `CalculatorView`). The
//  simulation/statistics math is factored into pure `static` functions with
//  no SwiftUI or Charts dependency so it is directly unit-testable.
//

import Charts
import Foundation
import SwiftUI

/// Displays a Monte Carlo simulation of bankroll trajectories for a given
/// stake fraction, alongside summary statistics.
///
/// Deterministic by design (HANDOFF §10.7): the same inputs always produce
/// the same chart, since simulation uses a fixed base seed rather than true
/// randomness. Stores all inputs as `let` — this view has no state of its
/// own and performs no persistence.
struct BankrollChartView: View {

    /// Starting bankroll in dollars.
    let startingBankroll: Double

    /// Fraction of current bankroll staked per bet, already chosen by the
    /// caller (e.g. the result of Quarter Kelly sizing upstream).
    let betFraction: Double

    /// Estimated win probability used to decide each simulated bet.
    let probability: Double

    /// Decimal odds applied on a win.
    let decimalOdds: Double

    /// Number of bets simulated per trial.
    ///
    /// `nonisolated`: an immutable `Sendable` constant needs no `@MainActor`
    /// isolation, and `simulate(...)` (itself `nonisolated` so tests can
    /// call it synchronously) reads this value.
    nonisolated private static let chartBets = 100

    /// Number of independent trial trajectories simulated. See `chartBets`
    /// for why this is `nonisolated`.
    nonisolated private static let chartTrials = 10

    /// Fixed base seed so the chart is reproducible across renders and does
    /// not jump around when an unrelated input changes (HANDOFF §10.7). See
    /// `chartBets` for why this is `nonisolated`.
    nonisolated private static let chartBaseSeed: UInt64 = 0xA55A_1234_DEAD_BEEF

    /// Local currency formatter (no shared `Utilities/NumberFormatting.swift`
    /// exists in this tree yet, so this view owns its own formatter rather
    /// than introducing a new shared file).
    private static let currencyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    /// The 10 simulated bankroll trajectories for the view's current inputs.
    private var trials: [[Double]] {
        Self.simulate(
            startingBankroll: startingBankroll,
            betFraction: betFraction,
            probability: probability,
            decimalOdds: decimalOdds
        )
    }

    /// The bold median trajectory across `trials`.
    private var median: [Double] {
        Self.medianSeries(trials)
    }

    /// The 10 final bankroll values, one per trial.
    private var finals: [Double] {
        Self.finalBankrolls(trials)
    }

    /// The theoretical expected final bankroll (average, not median) after
    /// `chartBets` bets at `betFraction` stake.
    private var expectedFinal: Double {
        Self.expectedFinalBankroll(
            startingBankroll: startingBankroll,
            betFraction: betFraction,
            probability: probability,
            decimalOdds: decimalOdds,
            bets: Self.chartBets
        )
    }

    /// Dollar stake per bet at the current bankroll and fraction.
    private var betSize: Double {
        startingBankroll * betFraction
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statsHeader
                chart
            }
            .padding()
        }
        .navigationTitle("Bankroll Simulation")
    }

    /// The 4-stat header shown above the chart.
    private var statsHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            statRow(label: "Starting bankroll", value: Self.currencyString(startingBankroll))
            // Display-only floor at 0: a negative-edge fraction should never
            // render as a negative dollar bet size, but the unclamped
            // `betFraction` is still what gets passed into `simulate`.
            statRow(label: "Bet size", value: Self.currencyString(max(betSize, 0)))
            statRow(label: "Expected (average) final", value: Self.currencyString(expectedFinal))
            statRow(
                label: "10th / 90th percentile",
                value: "\(Self.currencyString(Self.percentile(finals, 0.10))) / \(Self.currencyString(Self.percentile(finals, 0.90)))"
            )
        }
    }

    private func statRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
        .font(.subheadline)
    }

    /// The Swift Charts view: all trial trajectories at low opacity plus one
    /// bold median trajectory. Guards against empty simulation data.
    private var chart: some View {
        let data = trials
        let medianData = median
        let allValues = data.flatMap { $0 }
        let minValue = allValues.min() ?? 0
        let maxValue = allValues.max() ?? 0

        return Group {
            if !data.isEmpty {
                Chart {
                    ForEach(Array(data.enumerated()), id: \.offset) { trialIndex, trajectory in
                        ForEach(Array(trajectory.enumerated()), id: \.offset) { step, value in
                            LineMark(
                                x: .value("Bet", step),
                                y: .value("Bankroll", value),
                                series: .value("Trial", trialIndex)
                            )
                        }
                        .foregroundStyle(.blue.opacity(0.25))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                    }

                    ForEach(Array(medianData.enumerated()), id: \.offset) { step, value in
                        LineMark(
                            x: .value("Bet", step),
                            y: .value("Median bankroll", value),
                            series: .value("Trial", -1)
                        )
                    }
                    .foregroundStyle(.blue)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                }
                .chartXScale(domain: 0...Self.chartBets)
                .chartYScale(domain: minValue...maxValue)
                .frame(height: 300)
            } else {
                ContentUnavailableView(
                    "No simulation data",
                    systemImage: "chart.line.uptrend.xyaxis"
                )
                .frame(height: 300)
            }
        }
    }

    /// Formats a dollar amount using the local currency formatter.
    ///
    /// - Parameter value: The amount in dollars.
    /// - Returns: A currency-formatted string, or a plain `"$0"` fallback if
    ///   formatting unexpectedly fails.
    private static func currencyString(_ value: Double) -> String {
        currencyFormatter.string(from: NSNumber(value: value)) ?? "$0"
    }

    // MARK: - Pure simulation/statistics math (unit-tested directly)

    /// Runs the fixed-shape Monte Carlo bankroll simulation used by this
    /// view: `chartTrials` independent trials of `chartBets` bets each,
    /// seeded deterministically from `chartBaseSeed`.
    ///
    /// - Parameters:
    ///   - startingBankroll: Initial bankroll in dollars, shared by every trial.
    ///   - betFraction: Fraction of current bankroll staked per bet.
    ///   - probability: Estimated win probability used to decide each bet.
    ///   - decimalOdds: Decimal odds applied on a win.
    /// - Returns: `chartTrials` trajectories, each of length `chartBets + 1`.
    ///
    /// Marked `nonisolated`: `BankrollChartView` infers `@MainActor`
    /// isolation from `View` conformance, but this function touches no
    /// actor-isolated state, so it must stay callable synchronously from
    /// plain (non-`@MainActor`) contexts such as XCTest methods.
    nonisolated static func simulate(
        startingBankroll: Double,
        betFraction: Double,
        probability: Double,
        decimalOdds: Double
    ) -> [[Double]] {
        KellyCalculator.simulateBankrollTrials(
            startingBankroll: startingBankroll,
            fraction: betFraction,
            probability: probability,
            decimalOdds: decimalOdds,
            bets: chartBets,
            trials: chartTrials,
            baseSeed: chartBaseSeed
        )
    }

    /// Computes the median bankroll across `trials` at each step index.
    ///
    /// - Parameter trials: A collection of equal-length bankroll
    ///   trajectories (as returned by `simulate`).
    /// - Returns: A single series the same length as each input trajectory,
    ///   where index `i` is the median of `trials[*][i]`. An even trial
    ///   count averages the two middle values at each step. Returns `[]`
    ///   when `trials` is empty.
    nonisolated static func medianSeries(_ trials: [[Double]]) -> [Double] {
        guard let stepCount = trials.first?.count, !trials.isEmpty else { return [] }

        var result: [Double] = []
        result.reserveCapacity(stepCount)

        for step in 0..<stepCount {
            let valuesAtStep = trials.map { $0[step] }.sorted()
            result.append(medianOfSorted(valuesAtStep))
        }

        return result
    }

    /// The median of an already-sorted-ascending array, averaging the two
    /// middle values for an even count. Returns `0` for an empty array.
    nonisolated private static func medianOfSorted(_ sorted: [Double]) -> Double {
        let count = sorted.count
        guard count > 0 else { return 0 }
        if count % 2 == 1 {
            return sorted[count / 2]
        } else {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        }
    }

    /// Extracts the final (last-step) bankroll value from each non-empty
    /// trial.
    ///
    /// - Parameter trials: A collection of bankroll trajectories.
    /// - Returns: One value per non-empty trial; empty trials are skipped.
    nonisolated static func finalBankrolls(_ trials: [[Double]]) -> [Double] {
        trials.compactMap { $0.last }
    }

    /// Computes the `p`-th percentile of `finals` using type-7 (Excel/NumPy
    /// default) linear interpolation between order statistics.
    ///
    /// - Parameters:
    ///   - finals: Sample values (need not be pre-sorted).
    ///   - p: Desired percentile expressed as a fraction in `[0, 1]`.
    /// - Returns: `0` if `finals` is empty; the single value if `finals` has
    ///   exactly one element; otherwise the type-7 interpolated result at
    ///   rank `(n - 1) * p` over the sorted-ascending sample.
    nonisolated static func percentile(_ finals: [Double], _ p: Double) -> Double {
        let sorted = finals.sorted()
        let count = sorted.count
        guard count > 0 else { return 0 }
        guard count > 1 else { return sorted[0] }

        let rank = Double(count - 1) * p
        let lowerIndex = Int(rank.rounded(.down))
        let upperIndex = Int(rank.rounded(.up))
        guard lowerIndex != upperIndex else { return sorted[lowerIndex] }

        let weight = rank - Double(lowerIndex)
        return sorted[lowerIndex] + weight * (sorted[upperIndex] - sorted[lowerIndex])
    }

    /// Closed-form theoretical expected final bankroll after `bets` bets at
    /// a constant `betFraction` stake, using per-bet expected value.
    ///
    /// This is the *average* across all possible outcomes, not the median —
    /// it sits above the simulated median trajectory by design, since
    /// compounding volatility drag pulls the median (and most individual
    /// paths) below the mean. That divergence is expected Kelly behavior,
    /// not a bug.
    ///
    /// - Parameters:
    ///   - startingBankroll: Initial bankroll in dollars.
    ///   - betFraction: Fraction of current bankroll staked per bet.
    ///   - probability: Estimated win probability.
    ///   - decimalOdds: Decimal odds applied on a win.
    ///   - bets: Number of bets compounded.
    /// - Returns: `startingBankroll * (1 + betFraction * expectedValue) ^ bets`.
    nonisolated static func expectedFinalBankroll(
        startingBankroll: Double,
        betFraction: Double,
        probability: Double,
        decimalOdds: Double,
        bets: Int
    ) -> Double {
        let ev = KellyCalculator.expectedValue(probability: probability, decimalOdds: decimalOdds)
        return startingBankroll * pow(1 + betFraction * ev, Double(bets))
    }
}

#Preview {
    NavigationStack {
        BankrollChartView(startingBankroll: 1000, betFraction: 0.05, probability: 0.55, decimalOdds: 2.0)
    }
}
