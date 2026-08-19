//
//  TestFixtures.swift
//  KellyCalculatorTests
//
//  What: Shared, deterministic sample data (`Bet`s and `SportEvent`s) for
//  use across the test suite.
//  Why: Every fixture uses a fixed UUID and fixed `Date` (never `UUID()` /
//  `Date.now`) so assertions and snapshots are reproducible run to run.
//  Consumers should treat these as read-only sample data.
//

import Foundation
@testable import KellyCalculator

/// Namespace for shared test fixtures. Read-only; do not mutate the
/// returned values in a test — copy first if a test needs to modify one.
enum TestFixtures {

    // MARK: - Fixed identifiers

    static let wonBetID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let lostBetID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let pushBetID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    static let pendingBetID = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!

    static let nflEventID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
    static let nbaEventID = UUID(uuidString: "00000000-0000-0000-0000-000000000011")!

    static let nflMoneylineMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
    static let nflSpreadMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
    static let nflTotalMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000022")!

    static let nbaMoneylineMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000023")!
    static let nbaSpreadMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000024")!
    static let nbaTotalMarketID = UUID(uuidString: "00000000-0000-0000-0000-000000000025")!

    // MARK: - Fixed dates

    /// 2023-11-14 22:13:20 UTC.
    static let placedAt = Date(timeIntervalSince1970: 1_700_000_000)
    /// 2023-11-15 22:13:20 UTC (one day after `placedAt`).
    static let settledAt = Date(timeIntervalSince1970: 1_700_086_400)
    /// 2023-11-19 10:00:00 UTC.
    static let nflStartTime = Date(timeIntervalSince1970: 1_700_388_000)
    /// 2023-11-20 00:30:00 UTC.
    static let nbaStartTime = Date(timeIntervalSince1970: 1_700_440_200)

    // MARK: - Bets

    /// Odds 2.0, estimated probability 0.6, stake 100, settled `.won`.
    /// Expected `edge == 0.1`, `profitLoss == 100`.
    static let wonBet = Bet(
        id: wonBetID,
        event: "Chiefs @ Eagles",
        selection: "Eagles ML",
        decimalOdds: 2.0,
        estimatedWinProbability: 0.6,
        stake: 100,
        placedAt: placedAt,
        result: .won,
        settledAt: settledAt
    )

    /// Odds 2.0, stake 50, settled `.lost`.
    /// Expected `profitLoss == -50`.
    static let lostBet = Bet(
        id: lostBetID,
        event: "Chiefs @ Eagles",
        selection: "Chiefs ML",
        decimalOdds: 2.0,
        estimatedWinProbability: 0.55,
        stake: 50,
        placedAt: placedAt,
        result: .lost,
        settledAt: settledAt
    )

    /// Odds 2.5, stake 75, settled `.push`.
    /// Expected `profitLoss == 0`.
    static let pushBet = Bet(
        id: pushBetID,
        event: "Lakers @ Celtics",
        selection: "Over 220.5",
        decimalOdds: 2.5,
        estimatedWinProbability: 0.5,
        stake: 75,
        placedAt: placedAt,
        result: .push,
        settledAt: settledAt
    )

    /// Odds 1.5, stake 40, not yet settled.
    /// Expected `profitLoss == 0`, `settledAt == nil`.
    static let pendingBet = Bet(
        id: pendingBetID,
        event: "Lakers @ Celtics",
        selection: "Celtics -4.5",
        decimalOdds: 1.5,
        estimatedWinProbability: 0.62,
        stake: 40,
        placedAt: placedAt,
        result: .pending,
        settledAt: nil
    )

    // MARK: - Markets

    static let nflMoneylineMarket = Market(
        id: nflMoneylineMarketID,
        name: "Eagles ML",
        type: .moneyline,
        decimalOdds: 2.0
    )

    static let nflSpreadMarket = Market(
        id: nflSpreadMarketID,
        name: "Eagles -3.5",
        type: .spread,
        decimalOdds: 1.5
    )

    static let nflTotalMarket = Market(
        id: nflTotalMarketID,
        name: "Over 47.5",
        type: .total,
        decimalOdds: 2.5
    )

    static let nbaMoneylineMarket = Market(
        id: nbaMoneylineMarketID,
        name: "Celtics ML",
        type: .moneyline,
        decimalOdds: 2.0
    )

    static let nbaSpreadMarket = Market(
        id: nbaSpreadMarketID,
        name: "Celtics -4.5",
        type: .spread,
        decimalOdds: 1.5
    )

    static let nbaTotalMarket = Market(
        id: nbaTotalMarketID,
        name: "Over 220.5",
        type: .total,
        decimalOdds: 2.5
    )

    // MARK: - Sport events

    /// NFL event with moneyline, spread, and total markets at round odds
    /// (2.0 / 1.5 / 2.5) for clean implied probabilities.
    static let nflEvent = SportEvent(
        id: nflEventID,
        league: "NFL",
        homeTeam: "Eagles",
        awayTeam: "Chiefs",
        startTime: nflStartTime,
        markets: [nflMoneylineMarket, nflSpreadMarket, nflTotalMarket]
    )

    /// NBA event with moneyline, spread, and total markets at round odds
    /// (2.0 / 1.5 / 2.5) for clean implied probabilities.
    static let nbaEvent = SportEvent(
        id: nbaEventID,
        league: "NBA",
        homeTeam: "Celtics",
        awayTeam: "Lakers",
        startTime: nbaStartTime,
        markets: [nbaMoneylineMarket, nbaSpreadMarket, nbaTotalMarket]
    )
}
