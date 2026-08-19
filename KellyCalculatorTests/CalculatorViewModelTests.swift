//
//  CalculatorViewModelTests.swift
//  KellyCalculatorTests
//
//  What: Unit tests for `CalculatorViewModel` — multiplier scaling, edge
//  gating, empty/partial-selection states, bet placement (happy path,
//  no-op guard, and repository-failure surfacing), and bankroll
//  persistence round-tripping.
//  Why: `CalculatorViewModel` is the highest-risk ViewModel in the app: it
//  is the only place the multiplier-scaled Kelly fraction is floored and
//  turned into a dollar stake, so a regression here ships the wrong bet
//  size. Every test injects `InMemoryBetRepository` + `MockOddsService`
//  (or the `ThrowingBetRepository` stub below) and a volatile,
//  per-test-unique `UserDefaults` suite — `.standard` is never touched.
//

import XCTest
@testable import KellyCalculator

/// `BetRepository` stub whose every method throws — exercises
/// `CalculatorViewModel.placeBet()`'s error-surfacing path, which
/// `InMemoryBetRepository` (which never throws) cannot reach on its own.
///
/// Declared `Sendable` (checked, not `@unchecked`) rather than relying on
/// implicit inference: `BetRepository` refines `Sendable`, and unlike
/// structs/enums, classes never get Sendable conformance inferred
/// automatically under Swift 6 — but since this type holds no stored state
/// at all, the compiler can verify the explicit conformance trivially.
final class ThrowingBetRepository: BetRepository, Sendable {
    /// The error every method throws.
    struct Boom: Error {}

    func save(_ bet: Bet) async throws { throw Boom() }
    func fetchAll() async throws -> [Bet] { throw Boom() }
    func updateResult(id: UUID, to result: BetResult) async throws { throw Boom() }
    func delete(id: UUID) async throws { throw Boom() }
}

@MainActor
final class CalculatorViewModelTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        // A fresh, unique suite per test so bankroll persistence tests
        // never see another test's leftover value, and `.standard` (the
        // developer's real defaults) is never written to.
        suiteName = "com.kellycalculator.tests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
    }

    /// Builds a `CalculatorViewModel` wired to the per-test volatile
    /// defaults suite, defaulting to a fresh `InMemoryBetRepository`.
    private func makeSUT(repository: BetRepository = InMemoryBetRepository()) -> CalculatorViewModel {
        CalculatorViewModel(oddsService: MockOddsService(), repository: repository, defaults: defaults)
    }

    // MARK: - 1. Multiplier scaling

    /// p=0.6, odds=2.0, bankroll=1000 → raw Kelly fraction is 0.2; each
    /// multiplier scales it linearly into the recommended dollar stake.
    func test_multiplierScaling_recommendedStake() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent) // first market = Eagles ML, odds 2.0
        sut.bankroll = 1000
        sut.winProbability = 0.6

        sut.multiplier = .quarter
        XCTAssertEqual(sut.recommendedStake, 50, accuracy: 0.0001)

        sut.multiplier = .half
        XCTAssertEqual(sut.recommendedStake, 100, accuracy: 0.0001)

        sut.multiplier = .full
        XCTAssertEqual(sut.recommendedStake, 200, accuracy: 0.0001)
    }

    // MARK: - 2. Negative edge

    func test_negativeEdge_zerosStakeAndBlocksBet() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.4 // implied prob is 0.5 -> negative edge

        XCTAssertEqual(sut.recommendedStake, 0, accuracy: 0.0001)
        XCTAssertTrue(sut.noEdge)
        XCTAssertFalse(sut.canPlaceBet)
    }

    // MARK: - 3. Zero edge

    func test_zeroEdge_zerosStakeAndBlocksBet() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.5 // matches implied prob exactly -> fair bet

        XCTAssertEqual(sut.recommendedStake, 0, accuracy: 0.0001)
        XCTAssertTrue(sut.noEdge)
        XCTAssertFalse(sut.canPlaceBet)
    }

    // MARK: - 4. Positive edge, fully populated -> can place bet

    func test_positiveEdgeWithEventMarketBankroll_canPlaceBetTrue() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6

        XCTAssertTrue(sut.canPlaceBet)
    }

    // MARK: - 5. Zero bankroll blocks a bet even with a positive edge

    func test_zeroBankroll_blocksBetEvenWithEdge() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 0
        sut.winProbability = 0.6

        XCTAssertFalse(sut.canPlaceBet)
    }

    // MARK: - 6. Empty state (no event selected)

    func test_noEventSelected_emptyState() {
        let sut = makeSUT()

        XCTAssertFalse(sut.canPlaceBet)
        XCTAssertNil(sut.impliedProbability)
        XCTAssertNil(sut.edge)
        XCTAssertNil(sut.expectedValuePerDollar)
        XCTAssertTrue(sut.noEdge)
    }

    // MARK: - 7. Event selected, no market selected

    func test_eventSelectedNoMarket_canPlaceBetFalse() {
        let sut = makeSUT()
        sut.bankroll = 1000
        // Assigned directly (bypassing `selectEvent`, which would
        // auto-populate `selectedMarket`) to construct the
        // event-without-market state.
        sut.selectedEvent = TestFixtures.nflEvent

        XCTAssertNil(sut.selectedMarket)
        XCTAssertFalse(sut.canPlaceBet)
    }

    // MARK: - 8. Implied probability / edge

    func test_impliedProbabilityAndEdge() throws {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.winProbability = 0.6

        let implied = try XCTUnwrap(sut.impliedProbability)
        let edge = try XCTUnwrap(sut.edge)
        XCTAssertEqual(implied, 0.5, accuracy: 0.0001)
        XCTAssertEqual(edge, 0.1, accuracy: 0.0001)
    }

    // MARK: - 9. Expected value matches the domain function directly

    func test_expectedValuePerDollar_matchesDomainFunction() throws {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.winProbability = 0.6

        let ev = try XCTUnwrap(sut.expectedValuePerDollar)
        let expected = KellyCalculator.expectedValue(probability: 0.6, decimalOdds: 2.0)
        XCTAssertEqual(ev, expected, accuracy: 0.0001)
    }

    // MARK: - 10. placeBet() writes correct fields

    func test_placeBet_writesCorrectFields() async throws {
        let repository = InMemoryBetRepository()
        let sut = makeSUT(repository: repository)
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6

        await sut.placeBet()

        let saved = try await repository.fetchAll()
        XCTAssertEqual(saved.count, 1)
        let bet = try XCTUnwrap(saved.first)
        XCTAssertEqual(bet.event, TestFixtures.nflEvent.title)
        XCTAssertEqual(bet.selection, TestFixtures.nflMoneylineMarket.name)
        XCTAssertEqual(bet.decimalOdds, 2.0, accuracy: 0.0001)
        XCTAssertEqual(bet.estimatedWinProbability, 0.6, accuracy: 0.0001)
        XCTAssertEqual(bet.stake, 50, accuracy: 0.0001)
        XCTAssertEqual(bet.result, .pending)
        XCTAssertNil(bet.settledAt)
        XCTAssertEqual(sut.lastPlacedBetID, bet.id)
        XCTAssertNil(sut.errorMessage)
    }

    // MARK: - 11. placeBet() is a no-op when canPlaceBet is false

    func test_placeBet_noOpWhenCannotPlaceBet() async throws {
        let repository = InMemoryBetRepository()
        let sut = makeSUT(repository: repository)
        // No event selected -> canPlaceBet is false.

        await sut.placeBet()

        let saved = try await repository.fetchAll()
        XCTAssertTrue(saved.isEmpty)
        XCTAssertNil(sut.lastPlacedBetID)
    }

    // MARK: - 12. placeBet() surfaces repository errors without throwing

    func test_placeBet_surfacesErrorFromThrowingRepository() async {
        let sut = makeSUT(repository: ThrowingBetRepository())
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6

        await sut.placeBet() // must not throw or crash

        XCTAssertNotNil(sut.errorMessage)
        XCTAssertNil(sut.lastPlacedBetID)
    }

    // MARK: - 13. Bankroll persistence round-trips through the same suite

    func test_bankrollPersistence_roundTripsThroughSameSuite() {
        let sutA = makeSUT()
        sutA.bankroll = 500

        let sutB = makeSUT() // fresh VM, same injected `defaults` suite
        XCTAssertEqual(sutB.bankroll, 500, accuracy: 0.0001)
    }

    // MARK: - 14. Bankroll defaults to 1000 when unset

    func test_bankrollDefault_whenUnset() {
        let sut = makeSUT()
        XCTAssertEqual(sut.bankroll, 1000, accuracy: 0.0001)
    }

    // MARK: - 15. selectEvent(_:) resets a stale market selection

    func test_selectEvent_resetsStaleMarket() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        XCTAssertEqual(sut.selectedMarket, TestFixtures.nflMoneylineMarket)

        sut.selectEvent(TestFixtures.nbaEvent)

        XCTAssertEqual(sut.selectedMarket, TestFixtures.nbaMoneylineMarket)
        XCTAssertNotEqual(sut.selectedMarket, TestFixtures.nflMoneylineMarket)
    }
}
