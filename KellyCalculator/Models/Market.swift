//
//  Market.swift
//  KellyCalculator
//
//  What: A single wagerable market on a `SportEvent` (moneyline, spread, or
//  total) with its offered decimal odds.
//  Why: Kept minimal for the demo — spread/total line values are embedded in
//  `name` (e.g. "Eagles -3.5") rather than a structured field, per architect
//  decision. A structured `line: Double?` can be added later without
//  breaking this contract if a real odds provider needs it.
//

import Foundation

/// The kind of wager a `Market` represents.
enum MarketType: String, Codable, CaseIterable {
    /// Straight win/loss bet on one side.
    case moneyline
    /// Bet against a point handicap.
    case spread
    /// Bet on the combined score over/under a line.
    case total
}

/// A single wagerable market (e.g. "Eagles ML") on a `SportEvent`.
struct Market: Identifiable, Codable, Equatable, Hashable {
    /// Stable identity.
    let id: UUID
    /// Display name, including any line for spread/total markets.
    var name: String
    /// The kind of market this is.
    var type: MarketType
    /// Decimal odds offered for this market.
    var decimalOdds: Double

    /// The market-implied probability derived from decimal odds. Returns 0
    /// for non-positive odds rather than dividing by zero.
    var impliedProbability: Double {
        decimalOdds > 0 ? 1 / decimalOdds : 0
    }
}
