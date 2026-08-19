//
//  ProbabilitySlider.swift
//  KellyCalculator
//
//  What: Win-probability slider (`0...1`) with an inline percent readout,
//  plus the market's implied probability and the signed edge (red/green) —
//  HANDOFF §7.1 step 4.
//  Why: Purely presentational — no Kelly math here, just formatting via
//  `NumberFormatting.percent`/`signedPercent` (both take raw `0...1`
//  fractions and multiply internally, so values are passed through
//  unmodified). Grouped as one component so probability, implied
//  probability, and edge stay visually and structurally together.
//

import SwiftUI

/// Win-probability input slider plus implied-probability and edge readouts.
struct ProbabilitySlider: View {
    /// The user's estimated win probability, `0...1` (NOT `0...100`).
    @Binding var probability: Double
    /// The market's implied probability, `0...1`. `nil` renders "—".
    let impliedProbability: Double?
    /// Signed edge (`probability - impliedProbability`), `0...1`-scale.
    /// `nil` renders "—".
    let edge: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Win Probability")
                Spacer()
                Text(NumberFormatting.percent(probability))
                    .foregroundStyle(.secondary)
            }

            // Identifier lives on the `Slider` control itself. Do NOT wrap
            // this VStack (or the slider) in
            // `.accessibilityElement(children: .combine)` — combining
            // children merges the slider into a single non-adjustable
            // accessibility element, which breaks XCUITest's
            // `.adjust(toNormalizedSliderPosition:)` on the underlying
            // control.
            Slider(value: $probability, in: 0...1)
                .accessibilityIdentifier("winProbabilitySlider")

            HStack {
                Text("Implied")
                    .foregroundStyle(.secondary)
                Text(impliedProbability.map { NumberFormatting.percent($0) } ?? "—")
                Spacer()
                Text("Edge")
                    .foregroundStyle(.secondary)
                Text(edge.map { NumberFormatting.signedPercent($0) } ?? "—")
                    .foregroundStyle((edge ?? 0) >= 0 ? .green : .red)
            }
            .font(.footnote)
        }
    }
}

#Preview {
    @Previewable @State var probability: Double = 0.6
    return Form {
        ProbabilitySlider(probability: $probability, impliedProbability: 0.5, edge: 0.1)
    }
}
