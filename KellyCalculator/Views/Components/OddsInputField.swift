//
//  OddsInputField.swift
//  KellyCalculator
//
//  What: A labeled, currency-formatted numeric text field bound to a
//  `Double`.
//  Why: REPURPOSED — this filename is a holdover from the documented
//  directory layout (HANDOFF §6), which originally implied manual odds
//  entry. HANDOFF §7.1's Calculator flow has no manual-odds-entry step (odds
//  come from the selected `Market`), so per Track E's UI wiring spec this
//  component is reused as the bankroll currency field instead of being
//  dropped or left unbuilt. It carries no domain logic — purely
//  presentational, like `KellyResultCard`.
//

import SwiftUI

/// A labeled, currency-formatted numeric text field (used for the bankroll
/// input on the Calculator tab).
struct OddsInputField: View {
    /// The bound dollar amount.
    @Binding var value: Double
    /// Field label, e.g. "Bankroll".
    let title: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: $value, format: .currency(code: "USD"))
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .accessibilityLabel(title)
        }
    }
}

#Preview {
    @Previewable @State var bankroll: Double = 1000
    return Form {
        OddsInputField(value: $bankroll, title: "Bankroll")
    }
}
