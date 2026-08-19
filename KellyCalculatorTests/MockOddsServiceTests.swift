//
//  MockOddsServiceTests.swift
//  KellyCalculatorTests
//
//  What: Verifies the seeded shape and determinism contract of
//  `MockOddsService`: two events (NFL, NBA), three markets each covering
//  all `MarketType` cases, plausible odds, stable ordering/equality across
//  calls, and the `.eventNotFound` error path.
//  Why: `MockOddsService` is the only odds data the shipped demo ever
//  shows, so its shape must be locked down by tests per HANDOFF §9.1 item
//  5.
//

import XCTest
@testable import KellyCalculator

final class MockOddsServiceTests: XCTestCase {

    /// `fetchUpcomingEvents()` returns exactly the two seeded events.
    func testFetchUpcomingEventsReturnsTwoEvents() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        XCTAssertEqual(events.count, 2)
    }

    /// The seeded leagues are exactly NFL and NBA, in that order.
    func testFetchUpcomingEventsReturnsNFLAndNBA() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        XCTAssertEqual(events.map(\.league), ["NFL", "NBA"])
    }

    /// Every seeded event offers exactly three markets covering all three
    /// `MarketType` cases (moneyline, spread, total).
    func testEveryEventHasAllThreeMarketTypes() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()

        for event in events {
            XCTAssertEqual(event.markets.count, 3, "\(event.league) should offer exactly 3 markets")
            let types = Set(event.markets.map(\.type))
            XCTAssertEqual(types, Set([.moneyline, .spread, .total]), "\(event.league) should cover all market types")
        }
    }

    /// Every seeded market has plausible (better than even-money) decimal
    /// odds.
    func testEveryMarketHasOddsGreaterThanOne() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()

        for event in events {
            for market in event.markets {
                XCTAssertGreaterThan(market.decimalOdds, 1.0, "\(event.league) \(market.name) should have decimalOdds > 1.0")
            }
        }
    }

    /// Two separate awaited calls to `fetchUpcomingEvents()` on the SAME
    /// instance return value-identical results.
    ///
    /// NOTE: this is intra-instance and, on its own, is not a strong
    /// determinism proof — `MockOddsService` builds its seed array once in
    /// `init()` and both calls here just return the same stored array, so
    /// this would still pass even if `init()` used `UUID()`/`Date.now`
    /// (both calls would still read back whatever was stashed at init).
    /// `testFetchUpcomingEventsIsDeterministicAcrossFreshInstances` below
    /// is the test that actually proves the no-`UUID()`/no-`Date.now`
    /// contract Track D/E depend on. Kept as a cheap smoke check.
    func testFetchUpcomingEventsIsDeterministic() async throws {
        let service = MockOddsService()
        let first = try await service.fetchUpcomingEvents()
        let second = try await service.fetchUpcomingEvents()
        XCTAssertEqual(first, second)
    }

    /// THE real determinism contract: two independently constructed
    /// `MockOddsService` instances — not two calls on one instance — must
    /// produce byte-identical catalogs (ids, dates, names, odds, ordering).
    /// This is what would fail if `init()` ever switched to `UUID()` or
    /// `Date()`/`.now` for the seed data, and it's the invariant
    /// downstream consumers (SwiftUI `ForEach` identity, Core Data
    /// `BetEntity.marketID` linkage) actually rely on: any app-lifetime
    /// instance of the mock must agree with any other.
    func testFetchUpcomingEventsIsDeterministicAcrossFreshInstances() async throws {
        let serviceA = MockOddsService()
        let serviceB = MockOddsService()

        let eventsA = try await serviceA.fetchUpcomingEvents()
        let eventsB = try await serviceB.fetchUpcomingEvents()

        XCTAssertEqual(eventsA, eventsB, "Two fresh MockOddsService instances must produce byte-identical catalogs")

        // Assert field-by-field too, not just via Equatable, so a future
        // change to SportEvent's synthesized `==` (or a bug in it) can't
        // mask a real divergence.
        XCTAssertEqual(eventsA.map(\.id), eventsB.map(\.id))
        XCTAssertEqual(eventsA.map(\.league), eventsB.map(\.league))
        XCTAssertEqual(eventsA.map(\.homeTeam), eventsB.map(\.homeTeam))
        XCTAssertEqual(eventsA.map(\.awayTeam), eventsB.map(\.awayTeam))
        XCTAssertEqual(eventsA.map(\.startTime), eventsB.map(\.startTime))
        XCTAssertEqual(eventsA.flatMap(\.markets).map(\.id), eventsB.flatMap(\.markets).map(\.id))
        XCTAssertEqual(eventsA.flatMap(\.markets).map(\.name), eventsB.flatMap(\.markets).map(\.name))
        XCTAssertEqual(eventsA.flatMap(\.markets).map(\.decimalOdds), eventsB.flatMap(\.markets).map(\.decimalOdds))
    }

    /// Pins the exact seeded catalog VALUES per HANDOFF §10.3
    /// (`MockOddsService` is the only odds data the shipped demo ever
    /// shows): market names, market types, and decimal odds for both
    /// events. A shape-only test (count/type-set/odds>1) would silently
    /// pass if someone swapped "Eagles ML" for "Chiefs ML" or 2.0 for 1.9
    /// — this test would not.
    func testSeededCatalogHasPinnedValues() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let nfl = try XCTUnwrap(events.first(where: { $0.league == "NFL" }))
        let nba = try XCTUnwrap(events.first(where: { $0.league == "NBA" }))

        XCTAssertEqual(nfl.homeTeam, "Eagles")
        XCTAssertEqual(nfl.awayTeam, "Chiefs")
        XCTAssertEqual(
            nfl.markets.map { [$0.name, $0.type.rawValue, String($0.decimalOdds)] },
            [
                ["Eagles ML", "moneyline", "2.0"],
                ["Eagles -3.5", "spread", "1.5"],
                ["Over 47.5", "total", "2.5"]
            ]
        )

        XCTAssertEqual(nba.homeTeam, "Celtics")
        XCTAssertEqual(nba.awayTeam, "Lakers")
        XCTAssertEqual(
            nba.markets.map { [$0.name, $0.type.rawValue, String($0.decimalOdds)] },
            [
                ["Celtics ML", "moneyline", "2.0"],
                ["Celtics -4.5", "spread", "1.5"],
                ["Over 220.5", "total", "2.5"]
            ]
        )
    }

    /// `fetchUpcomingEvents()` returns NFL before NBA on every call and
    /// every fresh instance — not just "the set is {NFL, NBA}" but the
    /// documented, order-sensitive contract from
    /// `OddsServiceProtocol.fetchUpcomingEvents()`'s doc comment
    /// ("NFL events first, then NBA events"). Checked across several
    /// fresh instances and repeat calls to rule out any accidental
    /// non-determinism (e.g. an `Array` built from a `Set` or
    /// `Dictionary` somewhere upstream, which would reorder randomly
    /// across process runs but might coincidentally pass once).
    func testFetchUpcomingEventsOrderIsStableAcrossInstancesAndCalls() async throws {
        for _ in 0..<5 {
            let service = MockOddsService()
            let firstCall = try await service.fetchUpcomingEvents()
            let secondCall = try await service.fetchUpcomingEvents()
            XCTAssertEqual(firstCall.map(\.league), ["NFL", "NBA"])
            XCTAssertEqual(secondCall.map(\.league), ["NFL", "NBA"])
        }
    }

    /// No two markets in the ENTIRE seeded catalog (across both events)
    /// share an `id`, even though the moneyline/spread/total market ids
    /// are constructed from near-identical byte tuples per event (only
    /// the last byte differs: `0x10`/`0x11`/`0x12`, and the first byte
    /// differs by event: `0x01`/`0x02`). Track D/E bind these ids as
    /// SwiftUI `ForEach` identity; a duplicate silently produces the
    /// wrong child view/binding instead of a crash, so this must be
    /// pinned explicitly rather than trusted to "look distinct".
    func testAllMarketIDsAreUniqueAcrossEntireCatalog() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let allMarketIDs = events.flatMap(\.markets).map(\.id)

        XCTAssertEqual(allMarketIDs.count, 6, "Expected exactly 6 markets across the 2-event catalog")
        XCTAssertEqual(Set(allMarketIDs).count, allMarketIDs.count, "Found duplicate Market.id within the seeded catalog")
    }

    /// Event ids and market ids also never collide with each other, even
    /// though both are `UUID`s drawn from the same hand-rolled byte-tuple
    /// scheme. If an event id ever equaled a market id, passing a market
    /// id to `fetchMarkets(for:)` would wrongly resolve instead of
    /// throwing `.eventNotFound`.
    func testEventIDsAndMarketIDsAreDisjoint() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let eventIDs = Set(events.map(\.id))
        let marketIDs = Set(events.flatMap(\.markets).map(\.id))

        XCTAssertTrue(eventIDs.isDisjoint(with: marketIDs), "Event ids and market ids must not collide")
    }

    /// `fetchMarkets(for:)` with a known event id returns exactly that
    /// event's three markets, in order, with matching ids — for BOTH
    /// seeded events, not just the first.
    func testFetchMarketsForKnownEventReturnsThreeMarkets() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        XCTAssertEqual(events.count, 2, "Test assumes exactly 2 seeded events; update if the catalog grows")

        for knownEvent in events {
            let markets = try await service.fetchMarkets(for: knownEvent.id)
            XCTAssertEqual(markets.count, 3)
            XCTAssertEqual(markets, knownEvent.markets)
            XCTAssertEqual(markets.map(\.id), knownEvent.markets.map(\.id), "\(knownEvent.league) markets should come back with matching ids in order")
        }
    }

    /// `fetchMarkets(for:)` with a random unknown event id (`UUID()`)
    /// throws specifically `OddsServiceError.eventNotFound` — not just
    /// "throws something". Uses `XCTAssertThrowsError`'s async-friendly
    /// `do/catch` form so a wrong-case or wrong-type error fails loudly
    /// instead of being swallowed by a non-matching `catch`.
    func testFetchMarketsForUnknownEventThrowsEventNotFound() async throws {
        let service = MockOddsService()

        do {
            _ = try await service.fetchMarkets(for: UUID())
            XCTFail("Expected OddsServiceError.eventNotFound to be thrown")
        } catch let error as OddsServiceError {
            XCTAssertEqual(error, .eventNotFound)
        } catch {
            XCTFail("Expected OddsServiceError.eventNotFound, got \(type(of: error)): \(error)")
        }
    }

    /// The all-zero "nil" `UUID` (`00000000-0000-0000-0000-000000000000`)
    /// — a common bug-magnet default/sentinel value — is not a known
    /// event id and must throw `.eventNotFound` like any other unknown
    /// id, not accidentally match a zero-initialized field somewhere.
    func testFetchMarketsForNilUUIDThrowsEventNotFound() async throws {
        let service = MockOddsService()
        let nilUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

        do {
            _ = try await service.fetchMarkets(for: nilUUID)
            XCTFail("Expected OddsServiceError.eventNotFound to be thrown")
        } catch let error as OddsServiceError {
            XCTAssertEqual(error, .eventNotFound)
        }
    }

    /// A "near-miss" id — specifically, one of the seeded catalog's own
    /// MARKET ids (e.g. the NFL moneyline market's id) passed as an EVENT
    /// id — must throw `.eventNotFound` rather than accidentally
    /// resolving. This exercises the id-namespace-collision risk
    /// directly: `MockOddsService`'s event ids and market ids are built
    /// from very similar byte tuples (only the trailing byte differs), so
    /// this guards against `fetchMarkets(for:)` matching on anything
    /// looser than an exact `SportEvent.id` equality check.
    func testFetchMarketsForMarketIDPassedAsEventIDThrowsEventNotFound() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let someMarketID = try XCTUnwrap(events.first?.markets.first?.id)

        do {
            _ = try await service.fetchMarkets(for: someMarketID)
            XCTFail("Expected OddsServiceError.eventNotFound to be thrown when a market id is passed as an event id")
        } catch let error as OddsServiceError {
            XCTAssertEqual(error, .eventNotFound)
        }
    }

    /// A one-bit-flipped variant of a real event id (last UUID byte
    /// incremented) is still an unknown id and must throw
    /// `.eventNotFound`. Guards against any accidental prefix/partial
    /// matching logic creeping into `fetchMarkets(for:)`.
    func testFetchMarketsForOffByOneEventIDThrowsEventNotFound() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let realEventID = try XCTUnwrap(events.first?.id)
        let realBytes = withUnsafeBytes(of: realEventID.uuid) { Array($0) }
        var mutatedBytes = realBytes
        mutatedBytes[15] = mutatedBytes[15] &+ 1
        let nearMissID = mutatedBytes.withUnsafeBufferPointer { buffer -> UUID in
            let tuple: uuid_t = (
                buffer[0], buffer[1], buffer[2], buffer[3],
                buffer[4], buffer[5], buffer[6], buffer[7],
                buffer[8], buffer[9], buffer[10], buffer[11],
                buffer[12], buffer[13], buffer[14], buffer[15]
            )
            return UUID(uuid: tuple)
        }
        XCTAssertNotEqual(nearMissID, realEventID, "Test setup bug: mutated id must actually differ from the real one")

        do {
            _ = try await service.fetchMarkets(for: nearMissID)
            XCTFail("Expected OddsServiceError.eventNotFound to be thrown")
        } catch let error as OddsServiceError {
            XCTAssertEqual(error, .eventNotFound)
        }
    }

    /// Concurrent awaited `fetchUpcomingEvents()` calls fired
    /// simultaneously via a `TaskGroup` (exercising `MockOddsService`'s
    /// `Sendable` struct contract under actual concurrency, not just
    /// sequential awaits) all return value-identical results, and the
    /// struct — being an all-`let` value type — never exhibits a data
    /// race under Swift 6 strict concurrency checking.
    func testConcurrentFetchesReturnIdenticalResults() async throws {
        let service = MockOddsService()

        let results = try await withThrowingTaskGroup(of: [SportEvent].self) { group in
            for _ in 0..<20 {
                group.addTask {
                    try await service.fetchUpcomingEvents()
                }
            }
            var collected: [[SportEvent]] = []
            for try await result in group {
                collected.append(result)
            }
            return collected
        }

        XCTAssertEqual(results.count, 20)
        let first = try XCTUnwrap(results.first)
        for result in results {
            XCTAssertEqual(result, first, "All concurrent fetches on one MockOddsService instance must agree")
        }
    }

    /// Concurrent `fetchMarkets(for:)` calls across BOTH seeded events,
    /// interleaved, each resolve to the correct event's markets — a
    /// regression guard against any shared-mutable-state bug that could
    /// cross-wire results between concurrently in-flight calls for
    /// different ids.
    func testConcurrentFetchMarketsForDifferentEventsResolveCorrectly() async throws {
        let service = MockOddsService()
        let events = try await service.fetchUpcomingEvents()
        let nfl = try XCTUnwrap(events.first(where: { $0.league == "NFL" }))
        let nba = try XCTUnwrap(events.first(where: { $0.league == "NBA" }))

        let results = try await withThrowingTaskGroup(of: (String, [Market]).self) { group in
            for i in 0..<30 {
                let (label, id) = i.isMultiple(of: 2) ? ("NFL", nfl.id) : ("NBA", nba.id)
                group.addTask {
                    (label, try await service.fetchMarkets(for: id))
                }
            }
            var collected: [(String, [Market])] = []
            for try await result in group {
                collected.append(result)
            }
            return collected
        }

        XCTAssertEqual(results.count, 30)
        for (label, markets) in results {
            let expected = label == "NFL" ? nfl.markets : nba.markets
            XCTAssertEqual(markets, expected, "\(label) fetch under concurrent load returned the wrong markets")
        }
    }
}
