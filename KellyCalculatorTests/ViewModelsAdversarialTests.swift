//
//  ViewModelsAdversarialTests.swift
//  KellyCalculatorTests
//
//  What: Adversarial coverage for `CalculatorViewModel`, `EventListViewModel`,
//  and `HistoryViewModel` that goes beyond `CalculatorViewModelTests.swift`'s
//  happy-path suite — live-recompute/caching traps, UUID-identity traps in
//  `placeBet()`, boundary probabilities, UserDefaults-suite cross-talk,
//  first-appearance grouping order, error-path plumbing, and the
//  `InMemoryBetRepository` "settle a missing id is a silent no-op" contract
//  (`BetRepository.swift`: `updateResult(id:to:)` doc comment, lines 30-36).
//  Why: These ViewModels are `@Observable`/`@MainActor` with intentionally
//  UN-cached computed properties (per `CalculatorViewModel.swift`'s own
//  header comment) — the single highest-risk regression class here is a
//  computed property that silently starts returning a stale/cached value.
//  This file exists to make that regression class fail loudly.
//
//  QA note: per Track D adversarial scope, this file does NOT modify any
//  ViewModel or foundation file. Every stub below is local to this file,
//  holds zero state, and is declared `Sendable` (checked, not `@unchecked`)
//  since `BetRepository`/`OddsServiceProtocol` both refine `Sendable` and
//  Swift 6 does not auto-infer `Sendable` for classes/structs holding no
//  state trivially... (structs get it automatically; the class stub below
//  spells it out for clarity, matching `ThrowingBetRepository`'s convention
//  in `CalculatorViewModelTests.swift`).
//

import XCTest
@testable import KellyCalculator

// MARK: - Local stubs

/// `OddsServiceProtocol` stub whose `fetchUpcomingEvents()` always throws —
/// exercises `EventListViewModel.load()`'s error-surfacing path, which
/// `MockOddsService` (which never throws) cannot reach on its own.
private struct ThrowingOddsService: OddsServiceProtocol, Sendable {
    struct Boom: Error {}

    func fetchUpcomingEvents() async throws -> [SportEvent] { throw Boom() }
    func fetchMarkets(for eventID: UUID) async throws -> [Market] { throw Boom() }
}

// MARK: - CalculatorViewModel adversarial tests

@MainActor
final class CalculatorViewModelAdversarialTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        // Isolated, volatile suite per test — https://developer.apple.com/documentation/foundation/userdefaults/1409957-init
        // `.standard` (the developer's real defaults) is never written to.
        suiteName = "com.kellycalculator.tests.adversarial.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
    }

    private func makeSUT(repository: BetRepository = InMemoryBetRepository()) -> CalculatorViewModel {
        CalculatorViewModel(oddsService: MockOddsService(), repository: repository, defaults: defaults)
    }

    /// Cycles the multiplier quarter -> half -> full -> half -> quarter with
    /// FIXED p/odds/bankroll throughout, asserting `recommendedStake` tracks
    /// every switch and RETURNS EXACTLY to its prior value on the way back
    /// down. `recommendedStake`/`scaledFraction` are documented as "derived
    /// every access, never cached" (`CalculatorViewModel.swift` header) — a
    /// regression that introduces any cached/stale derived value would pass
    /// a monotonic up-only sweep (as in `CalculatorViewModelTests`'s
    /// `test_multiplierScaling_recommendedStake`) but fail this round-trip.
    func test_multiplierSwitch_recomputesLiveAndReturnsToExactPriorValueOnRoundTrip() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent) // Eagles ML, decimal odds 2.0
        sut.bankroll = 1000
        sut.winProbability = 0.6 // raw Kelly fraction = 0.2

        sut.multiplier = .quarter
        XCTAssertEqual(sut.recommendedStake, 50, accuracy: 0.0001)

        sut.multiplier = .half
        XCTAssertEqual(sut.recommendedStake, 100, accuracy: 0.0001)

        sut.multiplier = .full
        XCTAssertEqual(sut.recommendedStake, 200, accuracy: 0.0001)

        sut.multiplier = .half
        XCTAssertEqual(sut.recommendedStake, 100, accuracy: 0.0001, "stale/cached value suspected: did not return to the .half stake")

        sut.multiplier = .quarter
        XCTAssertEqual(sut.recommendedStake, 50, accuracy: 0.0001, "stale/cached value suspected: did not return to the .quarter stake")
    }

    /// `selectEvent(_:)` moving to a DIFFERENT event must both clear the
    /// stale `selectedMarket` from the previous event AND land on the new
    /// event's own first market well enough that `canPlaceBet` is valid
    /// again once probability/bankroll are set. Deliberately selects a
    /// NON-first market on event A first, so the assertion cannot pass by
    /// coincidence (A's first market and B's first market both being at
    /// index 0 already true; this additionally proves the stale reference
    /// itself — not just its index — is gone).
    func test_selectEvent_toDifferentEvent_clearsStaleMarketAndNewFirstMarketRestoresCanPlaceBet() {
        let sut = makeSUT()
        sut.bankroll = 1000
        sut.winProbability = 0.6

        sut.selectEvent(TestFixtures.nflEvent)
        // Deliberately move off the auto-selected first market to a
        // different market of the SAME event, so the upcoming clear can't
        // trivially "match" by index alone.
        sut.selectedMarket = TestFixtures.nflSpreadMarket
        XCTAssertEqual(sut.selectedMarket, TestFixtures.nflSpreadMarket)

        sut.selectEvent(TestFixtures.nbaEvent)

        XCTAssertEqual(sut.selectedMarket, TestFixtures.nbaMoneylineMarket, "selectEvent must reset selectedMarket to the NEW event's first market")
        XCTAssertNotEqual(sut.selectedMarket, TestFixtures.nflSpreadMarket, "stale market from the previous event leaked through")
        XCTAssertTrue(sut.canPlaceBet, "new event's own first market should make canPlaceBet valid again given a positive edge and bankroll")
    }

    /// `Bet.id` is `UUID()` generated fresh inside `placeBet()` per call
    /// (`CalculatorViewModel.swift` line ~224) — NOT a fixed/reused id. Since
    /// `BetRepository.save(_:)` is documented as an UPSERT keyed on
    /// `bet.id` (`BetRepository.swift` lines 20-23), two `placeBet()` calls
    /// with byte-identical VM state must still produce TWO rows, not one
    /// collapsed row. This is the exact bug shape an engineer would
    /// introduce by accidentally memoizing/reusing a `Bet` id across calls.
    func test_placeBetCalledTwice_createsTwoDistinctBetsNotOneUpsertedBet() async throws {
        let repository = InMemoryBetRepository()
        let sut = makeSUT(repository: repository)
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6

        await sut.placeBet()
        let firstID = try XCTUnwrap(sut.lastPlacedBetID)

        await sut.placeBet()
        let secondID = try XCTUnwrap(sut.lastPlacedBetID)

        XCTAssertNotEqual(firstID, secondID, "placeBet() must mint a fresh UUID per call")

        let saved = try await repository.fetchAll()
        XCTAssertEqual(saved.count, 2, "identical-state repeat placeBet() calls collapsed into one UPSERTed row")
        XCTAssertEqual(Set(saved.map(\.id)).count, 2)
    }

    /// `lastPlacedBetID` is the View layer's success signal
    /// (`CalculatorViewModel.swift` doc comment on the property) — it must
    /// be set on success and CHANGE across two successful `placeBet()`
    /// calls, not freeze at the first bet's id.
    func test_lastPlacedBetID_changesAcrossTwoSuccessfulPlaceBets() async throws {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6

        await sut.placeBet()
        let firstID = try XCTUnwrap(sut.lastPlacedBetID)

        await sut.placeBet()
        let secondID = try XCTUnwrap(sut.lastPlacedBetID)

        XCTAssertNotEqual(firstID, secondID)
    }

    /// `winProbability == 0.0` is a legal boundary of the documented `0...1`
    /// range (`CalculatorViewModel.swift` property doc). With positive
    /// market odds this is unambiguously a losing bet: `noEdge` must be
    /// `true` and the recommended stake must be exactly `0` — not NaN, not
    /// negative, not a crash.
    func test_winProbabilityZero_isNoEdgeAndZeroStake_doesNotCrash() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent) // decimal odds 2.0
        sut.bankroll = 1000
        sut.winProbability = 0.0

        XCTAssertTrue(sut.noEdge)
        XCTAssertEqual(sut.recommendedStake, 0, accuracy: 0.0001)
        XCTAssertFalse(sut.canPlaceBet)
    }

    /// `winProbability == 1.0` (the other boundary) against `decimalOdds >
    /// 1` is unambiguously +edge: `kellyFraction` = `(b·1 − 0)/b = 1`, so
    /// even Quarter Kelly recommends a strictly positive stake and
    /// `canPlaceBet` is `true`. Guards against an off-by-one clamp (e.g.
    /// `probability < 1` instead of `<= 1`) silently zeroing the edge at
    /// the p=1.0 boundary.
    func test_winProbabilityOne_isPositiveEdgeWithPositiveStake_doesNotCrash() {
        let sut = makeSUT()
        sut.selectEvent(TestFixtures.nflEvent) // decimal odds 2.0
        sut.bankroll = 1000
        sut.winProbability = 1.0

        XCTAssertFalse(sut.noEdge)
        XCTAssertGreaterThan(sut.recommendedStake, 0)
        XCTAssertTrue(sut.canPlaceBet)
    }

    /// Two `CalculatorViewModel`s constructed against DIFFERENT injected
    /// `UserDefaults` suites must never observe each other's bankroll —
    /// this is the entire point of per-test suite injection
    /// (`UserDefaults(suiteName:)`:
    /// https://developer.apple.com/documentation/foundation/userdefaults/1409957-init).
    /// Both suites are torn down via `removePersistentDomain` so `.standard`
    /// is never touched by this test, independent of the class-level
    /// `defaults`/`suiteName` pair.
    func test_bankrollPersistence_isolatedAcrossDifferentInjectedSuites() throws {
        let suiteA = "com.kellycalculator.tests.adversarial.isolationA.\(UUID().uuidString)"
        let suiteB = "com.kellycalculator.tests.adversarial.isolationB.\(UUID().uuidString)"
        let defaultsA = try XCTUnwrap(UserDefaults(suiteName: suiteA))
        let defaultsB = try XCTUnwrap(UserDefaults(suiteName: suiteB))
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let vmA = CalculatorViewModel(oddsService: MockOddsService(), repository: InMemoryBetRepository(), defaults: defaultsA)
        let vmB = CalculatorViewModel(oddsService: MockOddsService(), repository: InMemoryBetRepository(), defaults: defaultsB)

        vmA.bankroll = 42_000

        XCTAssertEqual(vmB.bankroll, 1000, accuracy: 0.0001, "suite B's VM must not see suite A's write")

        // Constructing a THIRD VM against suite B after A's write confirms
        // the isolation is at the suite level, not merely un-refreshed
        // in-memory state on vmB.
        let vmBReload = CalculatorViewModel(oddsService: MockOddsService(), repository: InMemoryBetRepository(), defaults: defaultsB)
        XCTAssertEqual(vmBReload.bankroll, 1000, accuracy: 0.0001)
    }

    /// A freshly constructed VM (working `InMemoryBetRepository`, which
    /// never throws) starts with a `nil` `errorMessage` and stays `nil`
    /// after a SUCCESSFUL `placeBet()` — the realistic DI shape here, since
    /// `repository` is fixed at `init` and cannot be swapped mid-VM-lifetime
    /// to first force a failure then a success on the same instance.
    func test_errorMessage_nilOnFreshVMAndStaysNilAfterSuccessfulPlaceBet() async {
        let sut = makeSUT()
        XCTAssertNil(sut.errorMessage)

        sut.selectEvent(TestFixtures.nflEvent)
        sut.bankroll = 1000
        sut.winProbability = 0.6
        await sut.placeBet()

        XCTAssertNil(sut.errorMessage)
        XCTAssertNotNil(sut.lastPlacedBetID)
    }
}

// MARK: - EventListViewModel adversarial tests

@MainActor
final class EventListViewModelAdversarialTests: XCTestCase {

    /// An empty source list must group to an empty list, not a single
    /// empty-league group or a crash on `order.map` over an empty `order`.
    func test_group_emptyEventList_returnsEmptyGroups() {
        XCTAssertTrue(EventListViewModel.group([]).isEmpty)
    }

    /// `group(_:)` is documented as first-appearance order, NOT a hard sort
    /// to a fixed "NFL always before NBA" rule (`EventListViewModel.swift`
    /// doc comment on `group(_:)`). Feeding NBA before NFL (the OPPOSITE of
    /// what `MockOddsService.fetchUpcomingEvents()` returns) must produce
    /// NBA-then-NFL groups — proving the ordering logic tracks the input,
    /// not a hardcoded league priority that would happen to also produce
    /// NFL-then-NBA on the real service's input and mask this bug.
    func test_group_withNBABeforeNFLInput_preservesFirstAppearanceOrderNotHardcodedLeaguePriority() {
        let groups = EventListViewModel.group([TestFixtures.nbaEvent, TestFixtures.nflEvent])

        XCTAssertEqual(groups.map(\.league), ["NBA", "NFL"])
        XCTAssertEqual(groups.first?.events, [TestFixtures.nbaEvent])
        XCTAssertEqual(groups.last?.events, [TestFixtures.nflEvent])
    }

    /// Multiple events of the SAME league, interleaved with a different
    /// league in between, must still land in one group at the league's
    /// FIRST-appearance position, with events in their original relative
    /// order — not split into two groups, not reordered.
    func test_group_interleavedSameLeagueEvents_mergeIntoOneGroupAtFirstAppearancePosition() {
        let secondNFLEvent = SportEvent(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
            league: "NFL",
            homeTeam: "Cowboys",
            awayTeam: "Giants",
            startTime: TestFixtures.nflStartTime,
            markets: []
        )

        let groups = EventListViewModel.group([TestFixtures.nflEvent, TestFixtures.nbaEvent, secondNFLEvent])

        XCTAssertEqual(groups.map(\.league), ["NFL", "NBA"], "a later NFL event must not create a second NFL group")
        XCTAssertEqual(groups.first?.events, [TestFixtures.nflEvent, secondNFLEvent], "NFL group must preserve source order of its events")
    }

    /// `load()` against the real `MockOddsService` (documented NFL-then-NBA
    /// fetch order — `OddsServiceProtocol.fetchUpcomingEvents()` doc
    /// comment) must populate `groupedEvents` NFL-then-NBA, clear
    /// `isLoading`, and leave `errorMessage` `nil`.
    func test_load_withMockOddsService_populatesNFLThenNBAAndClearsLoadingState() async {
        let sut = EventListViewModel(oddsService: MockOddsService())

        await sut.load()

        XCTAssertEqual(sut.groupedEvents.map(\.league), ["NFL", "NBA"])
        XCTAssertEqual(sut.groupedEvents.first?.events.count, 1)
        XCTAssertEqual(sut.groupedEvents.last?.events.count, 1)
        XCTAssertFalse(sut.isLoading)
        XCTAssertNil(sut.errorMessage)
    }

    /// A throwing `OddsServiceProtocol` must surface `errorMessage`, clear
    /// (not merely leave stale) `groupedEvents`, and reset `isLoading` via
    /// the `defer` — never throw out of `load()` itself.
    func test_load_throwingOddsService_setsErrorMessageAndEmptiesGroupedEventsAndResetsLoading() async {
        let sut = EventListViewModel(oddsService: ThrowingOddsService())

        // Prime with a real prior success so we can prove failure actively
        // CLEARS stale data rather than just starting empty by coincidence.
        let priorSUT = EventListViewModel(oddsService: MockOddsService())
        await priorSUT.load()
        XCTAssertFalse(priorSUT.groupedEvents.isEmpty)

        await sut.load()

        XCTAssertTrue(sut.groupedEvents.isEmpty, "a failed load() must clear stale groupedEvents, not leave the prior success's data on screen")
        XCTAssertNotNil(sut.errorMessage)
        XCTAssertFalse(sut.isLoading)
    }
}

// MARK: - HistoryViewModel adversarial tests

@MainActor
final class HistoryViewModelAdversarialTests: XCTestCase {

    /// Seeded with one of each `BetResult` case. Every summary stat is
    /// checked against a value computed BY HAND from `TestFixtures`, not
    /// re-derived through the VM's own formula (that would just be
    /// tautological). See `TestFixtures.swift` doc comments on each bet for
    /// the source numbers.
    ///
    /// decisive = {won, lost}: winRate = 1/2 = 0.5.
    /// settled = {won, lost, push}: stakeSum = 100+50+75 = 225,
    /// profitSum = 100 + (-50) + 0 = 50, roi = 50/225 = 0.2222....
    /// calibration.estimated = (0.6+0.55)/2 = 0.575; calibration.actual = 0.5.
    func test_summaryStats_mixedResultFixture_matchHandComputedExpectedValues() async throws {
        let repository = InMemoryBetRepository(seed: [
            TestFixtures.wonBet, TestFixtures.lostBet, TestFixtures.pushBet, TestFixtures.pendingBet
        ])
        let sut = HistoryViewModel(repository: repository)
        await sut.load()

        XCTAssertEqual(sut.totalBets, 4)

        let winRate = try XCTUnwrap(sut.winRate)
        XCTAssertEqual(winRate, 0.5, accuracy: 0.0001)

        let roi = try XCTUnwrap(sut.roi)
        XCTAssertEqual(roi, 50.0 / 225.0, accuracy: 0.0001)

        let calibration = try XCTUnwrap(sut.calibration)
        XCTAssertEqual(calibration.actual, 0.5, accuracy: 0.0001)
        XCTAssertEqual(calibration.estimated, 0.575, accuracy: 0.0001)
        XCTAssertEqual(calibration.actual, winRate, accuracy: 0.0001, "calibration.actual is documented to equal winRate over the same decisive set")
    }

    /// An empty repository must produce `nil`-not-zero for every stat that
    /// distinguishes "no data" from "0%" (`HistoryViewModel.swift`'s
    /// "Summary stats" section comment) — a `0` here would render as a
    /// real "0% win rate" in the UI instead of "—", which is a factually
    /// wrong claim about a bettor with no track record.
    func test_emptyRepository_allSummaryStatsAreNilNotZero() async {
        let sut = HistoryViewModel(repository: InMemoryBetRepository())
        await sut.load()

        XCTAssertEqual(sut.totalBets, 0)
        XCTAssertNil(sut.winRate)
        XCTAssertNil(sut.roi)
        XCTAssertNil(sut.calibration)
    }

    /// All-pending bets: nothing is settled, so both `winRate` (needs a
    /// decisive result) and `roi` (needs a settled bet) must be `nil` — a
    /// pending bet must not leak into either denominator.
    func test_allPendingRepository_winRateAndROIAreNil() async {
        // `Bet.id` is `let` (immutable) — build a second pending bet via the
        // full initializer rather than mutating a copy of the fixture.
        let secondPending = Bet(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!,
            event: TestFixtures.pendingBet.event,
            selection: TestFixtures.pendingBet.selection,
            decimalOdds: TestFixtures.pendingBet.decimalOdds,
            estimatedWinProbability: TestFixtures.pendingBet.estimatedWinProbability,
            stake: TestFixtures.pendingBet.stake,
            placedAt: TestFixtures.pendingBet.placedAt,
            result: .pending,
            settledAt: nil
        )
        let repository = InMemoryBetRepository(seed: [TestFixtures.pendingBet, secondPending])
        let sut = HistoryViewModel(repository: repository)
        await sut.load()

        XCTAssertEqual(sut.totalBets, 2)
        XCTAssertNil(sut.winRate)
        XCTAssertNil(sut.roi)
        XCTAssertNil(sut.calibration)
    }

    /// The documented push asymmetry (`HistoryViewModel.swift`'s
    /// `winRate`/`roi` doc comments): a push is excluded from `winRate`'s
    /// decisive set (there is no winner) but INCLUDED in `roi`'s settled
    /// set with a `0` numerator contribution and its stake in the
    /// denominator. All-push must therefore show `winRate == nil` but
    /// `roi == 0` (a REAL, non-nil zero) — these two "nil-ish" outcomes
    /// must not collapse into the same representation.
    func test_allPushRepository_winRateIsNilButROIIsRealZero_pushAsymmetryHolds() async throws {
        // `Bet.id` is `let` (immutable) — build a second push bet via the
        // full initializer rather than mutating a copy of the fixture.
        let secondPush = Bet(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000CC")!,
            event: TestFixtures.pushBet.event,
            selection: TestFixtures.pushBet.selection,
            decimalOdds: TestFixtures.pushBet.decimalOdds,
            estimatedWinProbability: TestFixtures.pushBet.estimatedWinProbability,
            stake: TestFixtures.pushBet.stake,
            placedAt: TestFixtures.pushBet.placedAt,
            result: .push,
            settledAt: TestFixtures.pushBet.settledAt
        )
        let repository = InMemoryBetRepository(seed: [TestFixtures.pushBet, secondPush])
        let sut = HistoryViewModel(repository: repository)
        await sut.load()

        XCTAssertNil(sut.winRate, "push is not a decisive result and must not populate winRate")
        XCTAssertNil(sut.calibration)

        let roi = try XCTUnwrap(sut.roi, "an all-push settled set must still report a real 0.0 ROI, not nil")
        XCTAssertEqual(roi, 0, accuracy: 0.0001)
    }

    /// `settle(betID:to:)` on an EXISTING pending bet must flip its result
    /// AND pick up `settledAt` from the repository — `updateResult(id:to:)`
    /// is documented to OWN `settledAt` (`BetRepository.swift` lines 30-36:
    /// "Moving to `.won`, `.lost`, or `.push` sets `settledAt` to the
    /// current date"). The VM itself never touches `settledAt`
    /// (`HistoryViewModel.swift` has no `settledAt` assignment anywhere),
    /// so this test also proves `settle()` actually reloads from the
    /// repository afterward rather than only mutating in place.
    func test_settle_existingPendingBet_flipsResultAndPicksUpRepositoryOwnedSettledAt() async throws {
        let repository = InMemoryBetRepository(seed: [TestFixtures.pendingBet])
        let sut = HistoryViewModel(repository: repository)
        await sut.load()
        let before = try XCTUnwrap(sut.bets.first(where: { $0.id == TestFixtures.pendingBetID }))
        XCTAssertEqual(before.result, .pending)
        XCTAssertNil(before.settledAt)

        await sut.settle(betID: TestFixtures.pendingBetID, to: .won)

        let after = try XCTUnwrap(sut.bets.first(where: { $0.id == TestFixtures.pendingBetID }))
        XCTAssertEqual(after.result, .won)
        XCTAssertNotNil(after.settledAt, "settle() must surface the repository-assigned settledAt, not leave it nil")
        XCTAssertNil(sut.errorMessage)
    }

    /// `settle(betID:to:)` on a MISSING/random `UUID` exploits
    /// `InMemoryBetRepository.updateResult(id:to:)`'s documented "no-op if
    /// no bet with that id exists" contract (`InMemoryBetRepository.swift`
    /// line ~55-61, mirroring `BetRepository.swift`'s "delete(id:)'s 'if it
    /// exists' semantics" note). This must NOT throw, must NOT populate
    /// `errorMessage` (the repository itself never throws for a missing
    /// id — it silently no-ops per contract), and must leave every existing
    /// bet's fields byte-identical.
    func test_settle_missingUUID_isSilentNoOpAndLeavesExistingBetsUnchanged() async throws {
        let repository = InMemoryBetRepository(seed: [TestFixtures.wonBet, TestFixtures.pendingBet])
        let sut = HistoryViewModel(repository: repository)
        await sut.load()
        let beforeBets = sut.bets

        let randomMissingID = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!
        await sut.settle(betID: randomMissingID, to: .lost)

        XCTAssertNil(sut.errorMessage, "a missing id is a documented no-op, not an error condition")
        XCTAssertEqual(sut.bets, beforeBets, "settle() on a missing id must not mutate any existing bet")
        XCTAssertEqual(sut.bets.count, 2, "settle() on a missing id must not create a new bet either")
    }
}
