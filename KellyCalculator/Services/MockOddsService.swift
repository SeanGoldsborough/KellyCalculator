//
//  MockOddsService.swift
//  KellyCalculator
//
//  What: An in-memory `OddsServiceProtocol` implementation seeded with two
//  fixed events (one NFL, one NBA), each offering moneyline, spread, and
//  total markets.
//  Why: Per HANDOFF §10.3, this app ships mock-only — no network flakiness,
//  no rate limits, no API key management for a live demo. Owns its own seed
//  data (rather than importing `KellyCalculatorTests/TestFixtures.swift`)
//  because production code cannot depend on the test target. All
//  identifiers and dates are hardcoded constants — never `UUID()` or
//  `Date()`/`.now` — so every call returns byte-identical output.
//

import Foundation

/// Seeded, deterministic, offline `OddsServiceProtocol` implementation.
/// All-`let` value type: trivially `Sendable`.
struct MockOddsService: OddsServiceProtocol {

    // MARK: - Fixed identifiers
    //
    // Built with the `UUID(uuid:)` byte-tuple initializer (not
    // `UUID(uuidString:)`) so there is no force-unwrap and no possibility of
    // a malformed literal string silently failing at runtime.

    private let nflEventID = UUID(uuid: (0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01))
    private let nbaEventID = UUID(uuid: (0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x01))

    private let nflMoneylineMarketID = UUID(uuid: (0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10))
    private let nflSpreadMarketID = UUID(uuid: (0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x11))
    private let nflTotalMarketID = UUID(uuid: (0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x12))

    private let nbaMoneylineMarketID = UUID(uuid: (0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10))
    private let nbaSpreadMarketID = UUID(uuid: (0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x11))
    private let nbaTotalMarketID = UUID(uuid: (0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x12))

    // MARK: - Fixed dates
    //
    // Both timestamps are ~2030, well in the future relative to any
    // reasonable "now", so a `startTime > .now` filter upstream still shows
    // these events.

    /// 2030-01-01 00:00:00 UTC.
    private let nflStartTime = Date(timeIntervalSince1970: 1_893_456_000)
    /// 2030-01-02 00:00:00 UTC.
    private let nbaStartTime = Date(timeIntervalSince1970: 1_893_542_400)

    // MARK: - Seed data

    private let events: [SportEvent]

    /// Builds the fixed two-event, six-market seed catalog once at
    /// initialization. Deterministic: every instance holds byte-identical
    /// data.
    init() {
        let nflEvent = SportEvent(
            id: nflEventID,
            league: "NFL",
            homeTeam: "Eagles",
            awayTeam: "Chiefs",
            startTime: nflStartTime,
            markets: [
                Market(id: nflMoneylineMarketID, name: "Eagles ML", type: .moneyline, decimalOdds: 2.0),
                Market(id: nflSpreadMarketID, name: "Eagles -3.5", type: .spread, decimalOdds: 1.5),
                Market(id: nflTotalMarketID, name: "Over 47.5", type: .total, decimalOdds: 2.5)
            ]
        )

        let nbaEvent = SportEvent(
            id: nbaEventID,
            league: "NBA",
            homeTeam: "Celtics",
            awayTeam: "Lakers",
            startTime: nbaStartTime,
            markets: [
                Market(id: nbaMoneylineMarketID, name: "Celtics ML", type: .moneyline, decimalOdds: 2.0),
                Market(id: nbaSpreadMarketID, name: "Celtics -4.5", type: .spread, decimalOdds: 1.5),
                Market(id: nbaTotalMarketID, name: "Over 220.5", type: .total, decimalOdds: 2.5)
            ]
        )

        self.events = [nflEvent, nbaEvent]
    }

    /// Returns the fixed catalog in stable order: the NFL event, then the
    /// NBA event.
    func fetchUpcomingEvents() async throws -> [SportEvent] {
        events
    }

    /// Looks up the markets for `eventID` among the fixed catalog.
    /// - Throws: `OddsServiceError.eventNotFound` if no event in the
    ///   catalog has a matching `id`.
    func fetchMarkets(for eventID: UUID) async throws -> [Market] {
        guard let event = events.first(where: { $0.id == eventID }) else {
            throw OddsServiceError.eventNotFound
        }
        return event.markets
    }
}
