//
//  BetResult.swift
//  KellyCalculator
//
//  What: Settlement state for a placed `Bet`.
//  Why: A bet starts `.pending` and is later settled by the user (via History
//  swipe actions) into `.won`, `.lost`, or `.push`. Raw string values are the
//  Core Data persistence contract (`BetEntity.result`) — do not rename cases
//  or change raw values without a migration plan.
//

import Foundation

/// The settlement outcome of a `Bet`.
///
/// Raw values are persisted as `BetEntity.result` (String attribute), so
/// renaming a case's raw value is a breaking schema change.
enum BetResult: String, Codable, CaseIterable {
    /// Bet has been placed but not yet settled.
    case pending
    /// Bet won; payout applies.
    case won
    /// Bet lost; stake is forfeited.
    case lost
    /// Bet push (tie); stake is returned, no profit or loss.
    case push
}
