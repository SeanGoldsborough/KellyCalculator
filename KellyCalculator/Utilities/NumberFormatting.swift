//
//  NumberFormatting.swift
//  KellyCalculator
//
//  What: Display-formatting helpers for money and percentage values shown
//  in the Calculator and History screens.
//  Why: Deliberately an enum namespace of pure functions built on Swift's
//  value-type `FormatStyle` APIs (`.currency`, `.percent`), NOT a shared
//  `static let` `NumberFormatter`. `Foundation.NumberFormatter` is a
//  non-`Sendable` reference type — a shared static instance does not
//  compile under Swift 6 complete concurrency checking (this project's
//  `SWIFT_VERSION = 6.0`). Building a fresh `FormatStyle` value per call is
//  cheap and trivially `Sendable`.
//

import Foundation

/// Namespace for currency/percentage display formatting used by the
/// Calculator and History ViewModels/Views.
enum NumberFormatting {

    /// Formats a dollar amount as US currency, e.g. `1234.5` → `"$1,234.50"`.
    ///
    /// - Parameter value: A dollar amount.
    /// - Returns: The formatted currency string.
    ///
    /// Localization upgrade path: the currency code is hardcoded `"USD"`
    /// per HANDOFF §3 (no localization in scope for this demo). To localize,
    /// replace the hardcoded `code:` with `Locale.current.currency?.identifier`
    /// (falling back to `"USD"`) and this call site is the only place that
    /// needs to change — callers pass a plain `Double` either way.
    static func currency(_ value: Double) -> String {
        value.formatted(.currency(code: "USD"))
    }

    /// Formats a `0...1` fraction as a percentage, e.g. `0.25` → `"25.0%"`.
    ///
    /// - Parameters:
    ///   - fraction: A value in `0...1` (not `0...100`).
    ///   - fractionDigits: Decimal places to show. Defaults to `1`.
    /// - Returns: The formatted percentage string.
    static func percent(_ fraction: Double, fractionDigits: Int = 1) -> String {
        fraction.formatted(.percent.precision(.fractionLength(fractionDigits)))
    }

    /// Formats a `0...1` fraction as a percentage with an explicit sign,
    /// e.g. `0.1` → `"+10.0%"`, `-0.05` → `"-5.0%"`. Used for the edge
    /// display, where the sign itself is the signal (positive edge vs.
    /// negative edge).
    ///
    /// - Parameters:
    ///   - fraction: A signed fraction (not `0...100`).
    ///   - fractionDigits: Decimal places to show. Defaults to `1`.
    /// - Returns: The formatted, always-signed percentage string.
    static func signedPercent(_ fraction: Double, fractionDigits: Int = 1) -> String {
        fraction.formatted(.percent.precision(.fractionLength(fractionDigits)).sign(strategy: .always()))
    }
}
