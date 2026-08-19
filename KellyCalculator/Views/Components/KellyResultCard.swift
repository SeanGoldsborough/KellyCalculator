//
//  KellyResultCard.swift
//  KellyCalculator
//
//  What: Presentational result card for the Calculator tab (HANDOFF §7.1
//  step 6) — renders either the recommended stake ("Bet $X" + fraction% of
//  bankroll + expected value) or a red "No edge — do not bet" state.
//  Why: All formatting routed through `NumberFormatting` for consistency
//  with the rest of the app. Holds no Kelly math itself — every value is
//  computed upstream by `CalculatorViewModel` and passed in, so this view is
//  trivially previewable and testable in isolation.
//

import SwiftUI

/// Presentational Kelly-sizing result card.
struct KellyResultCard: View {
    /// Dollar amount recommended to stake.
    let recommendedStake: Double
    /// Fraction of bankroll staked, `0...1` (a fraction, not `0...100`).
    let fractionOfBankroll: Double
    /// Expected value PER DOLLAR staked — a rate, not a dollar figure.
    /// Rendered via `signedPercent`, not `currency`. `nil` renders "—".
    let expectedValuePerDollar: Double?
    /// `true` when there is no positive edge to bet — renders the red
    /// "No edge" state instead of a stake recommendation.
    let noEdge: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if noEdge {
                Text("No edge — do not bet")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Text("Bet \(NumberFormatting.currency(recommendedStake))")
                    .font(.title2.weight(.bold))
                HStack {
                    Text("Fraction of bankroll")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(NumberFormatting.percent(fractionOfBankroll))
                }
                .font(.footnote)
                HStack {
                    Text("Expected value")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(expectedValuePerDollar.map { NumberFormatting.signedPercent($0) } ?? "—")
                }
                .font(.footnote)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview("Positive edge") {
    Form {
        KellyResultCard(recommendedStake: 62.50, fractionOfBankroll: 0.0625, expectedValuePerDollar: 0.12, noEdge: false)
    }
}

#Preview("No edge") {
    Form {
        KellyResultCard(recommendedStake: 0, fractionOfBankroll: 0, expectedValuePerDollar: -0.02, noEdge: true)
    }
}
