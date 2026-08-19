//
//  Bet.swift
//  KellyCalculator
//
//  What: Value-type model for a single placed (or pending) sports bet.
//  Why: Domain and UI layers work with this plain struct, never with
//  `NSManagedObject`. The Persistence track (Track B) owns the mapping to/from
//  `BetEntity` in a separate extension file — this file intentionally has no
//  Core Data import and no entity-mapping code.
//

import Foundation

/// A single sports bet: the market selected, the odds and stake at the time
/// of placement, and (once settled) the result.
struct Bet: Identifiable, Codable, Equatable, Hashable {
    /// Stable identity, also used as the Core Data primary key.
    let id: UUID
    /// Denormalized display string for the event, e.g. "Eagles @ Cowboys".
    var event: String
    /// The selection within the event/market, e.g. "Eagles ML".
    var selection: String
    /// Decimal odds at time of placement (e.g. 2.0 == +100 American).
    var decimalOdds: Double
    /// The bettor's own estimated win probability, 0.0...1.0.
    var estimatedWinProbability: Double
    /// Dollar amount staked.
    var stake: Double
    /// When the bet was placed.
    var placedAt: Date
    /// Current settlement state.
    var result: BetResult
    /// When the bet was settled, if it has been.
    var settledAt: Date?

    /// Memberwise initializer (explicit so call sites are self-documenting
    /// and the argument order matches the property declaration order).
    init(
        id: UUID,
        event: String,
        selection: String,
        decimalOdds: Double,
        estimatedWinProbability: Double,
        stake: Double,
        placedAt: Date,
        result: BetResult,
        settledAt: Date?
    ) {
        self.id = id
        self.event = event
        self.selection = selection
        self.decimalOdds = decimalOdds
        self.estimatedWinProbability = estimatedWinProbability
        self.stake = stake
        self.placedAt = placedAt
        self.result = result
        self.settledAt = settledAt
    }

    /// The market-implied win probability derived from decimal odds, i.e.
    /// the "vig-inclusive" probability the price alone represents.
    /// Returns 0 for non-positive odds rather than dividing by zero.
    var impliedProbability: Double {
        decimalOdds > 0 ? 1 / decimalOdds : 0
    }

    /// The bettor's estimated edge over the market: estimated probability
    /// minus the market-implied probability. Positive means the bettor
    /// believes they have an advantage. Computed literally (not routed
    /// through `impliedProbability`) per architect decision.
    var edge: Double {
        estimatedWinProbability - 1 / decimalOdds
    }

    /// Realized profit or loss in dollars for this bet, based on its
    /// current `result`:
    /// - `.won`: `stake * (decimalOdds - 1)`
    /// - `.lost`: `-stake`
    /// - `.push`: `0` (stake returned)
    /// - `.pending`: `0` (not yet settled)
    var profitLoss: Double {
        switch result {
        case .won:
            stake * (decimalOdds - 1)
        case .lost:
            -stake
        case .push:
            0
        case .pending:
            0
        }
    }
}
