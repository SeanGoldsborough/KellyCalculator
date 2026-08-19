//
//  CoreDataBetRepositoryAdversarialTests.swift
//  KellyCalculatorTests
//
//  What: Adversarial coverage for `CoreDataBetRepository` / `InMemoryBetRepository`
//  beyond the happy-path suite in `CoreDataBetRepositoryTests` — targets the
//  specific weak spots the Track B code review flagged (HANDOFF.local.md,
//  2026-08-19 code-reviewer entry): non-deterministic tie-break on equal
//  `placedAt`, CoreData/InMemory parity as a "drop-in substitute" contract,
//  no-op semantics for missing ids against a NON-EMPTY store, the soft
//  `.pending` fallback for an unrecognized `result` raw value, write
//  concurrency, and full-field round-trip fidelity for the `settledAt ==
//  nil` (pending) case the shipped suite doesn't exercise.
//  Why: `BetRepository` is the stable contract every downstream ViewModel
//  builds on (see `BetRepository.swift`). These are the edges a real
//  reviewer would refuse to sign off on without evidence one way or the
//  other. A failing test here that catches a genuine gap is the intended,
//  valuable outcome — nothing in this file is loosened to force green.
//
//  Read-only references backing specific attacks below:
//  https://developer.apple.com/documentation/coredata/nsfetchrequest/1506191-sortdescriptors
//  ("the order of objects is not otherwise guaranteed" when a fetch's sort
//  descriptors don't fully order the result set — the documented basis for
//  Attack 1.)
//  https://developer.apple.com/documentation/swift/dictionary
//  (`Dictionary`/`Dictionary.Values` iteration order is a function of key
//  hashes, not insertion order, and the hash seed is randomized per process
//  — the basis for contrasting `InMemoryBetRepository`'s tie-break against
//  Core Data's in Attack 1.)
//

import CoreData
import XCTest
@testable import KellyCalculator

final class CoreDataBetRepositoryAdversarialTests: XCTestCase {

    /// Every `NSPersistentContainer` this file builds, retained for the
    /// life of the test so the context(s) handed to repositories under
    /// test keep their persistent store coordinator alive.
    private var containers: [NSPersistentContainer] = []

    override func tearDownWithError() throws {
        containers = []
        try super.tearDownWithError()
    }

    // MARK: - Fixtures shared by the equal-placedAt attacks

    /// All four `TestFixtures` bets share the exact same `placedAt`
    /// (`TestFixtures.placedAt` — see `TestFixtures.swift`). That's exactly
    /// the tie condition `fetchAll`'s single-key sort descriptor can't
    /// resolve, so every test in "Attack 1" reuses this set.
    private var tiedPlacedAtBets: [Bet] {
        [TestFixtures.wonBet, TestFixtures.lostBet, TestFixtures.pushBet, TestFixtures.pendingBet]
    }

    // MARK: - Container / repository helpers

    /// Builds a fresh, independently-loaded in-memory Core Data container.
    /// Reuses `CoreDataStack.model` (see that file's header) so multiple
    /// containers built by this method never trigger Core Data's "Multiple
    /// NSEntityDescriptions claim BetEntity" crash. Mirrors the pattern in
    /// `CoreDataBetRepositoryTests.setUpWithError`.
    private func makeInMemoryContainer() throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "KellyCalculator", managedObjectModel: CoreDataStack.model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        let loadExpectation = expectation(description: "in-memory store loaded")
        container.loadPersistentStores { _, error in
            loadError = error
            loadExpectation.fulfill()
        }
        wait(for: [loadExpectation], timeout: 5)
        if let loadError {
            throw loadError
        }
        containers.append(container)
        return container
    }

    private func makeCoreDataRepository() throws -> CoreDataBetRepository {
        CoreDataBetRepository(context: try makeInMemoryContainer().viewContext)
    }

    // MARK: - Attack 1: non-deterministic tie-break on equal `placedAt`

    /// `fetchAll`'s only sort descriptor is `placedAt` descending
    /// (`CoreDataBetRepository.fetchAll()`). When every row shares one
    /// `placedAt`, Core Data documents the tie order as unspecified. This
    /// proves that's not theoretical: saving the exact same four bets in
    /// two different insertion orders, into two independent stores, checks
    /// whether `fetchAll` order is a pure function of the bets' own data
    /// (both orders equal) or tracks insertion history instead (orders
    /// differ). A UI list bound to this order would visibly reshuffle rows
    /// with identical timestamps depending only on how they were entered.
    ///
    /// If this fails, that's the real finding: `fetchAll()`'s
    /// `NSSortDescriptor`s need a secondary key (e.g. `\.id`) for a stable,
    /// data-derived order — exactly the NIT the code reviewer already
    /// flagged (HANDOFF.local.md, 2026-08-19).
    func testFetchAllTieBreakOrderDependsOnInsertionOrderNotOnData() async throws {
        let forwardRepo = try makeCoreDataRepository()
        for bet in tiedPlacedAtBets {
            try await forwardRepo.save(bet)
        }
        let forwardOrder = try await forwardRepo.fetchAll().map(\.id)

        let reversedRepo = try makeCoreDataRepository()
        for bet in tiedPlacedAtBets.reversed() {
            try await reversedRepo.save(bet)
        }
        let reversedOrder = try await reversedRepo.fetchAll().map(\.id)

        XCTAssertEqual(
            forwardOrder,
            reversedOrder,
            """
            REAL BUG: CoreDataBetRepository.fetchAll() sorts only by \
            placedAt; with tied placedAt values the returned order tracks \
            insertion order instead of being a deterministic function of \
            the bets' data. Forward-insert order: \(forwardOrder). \
            Reverse-insert order: \(reversedOrder). Add a secondary \
            NSSortDescriptor (e.g. \\.id) for a stable, reproducible order.
            """
        )
    }

    /// Companion control for the above, on `InMemoryBetRepository`: its
    /// tie-break is `Dictionary.Values` iteration order, which is a
    /// function of the UUIDs' hashes (randomized per process launch), not
    /// of insertion order — so re-inserting the same four bets in reverse
    /// order into a second in-memory repository is expected to leave the
    /// tie order UNCHANGED within a single test run. This is what makes a
    /// failure in the CoreData test above a genuine, addressable asymmetry
    /// rather than "sorting ties is just inherently unstable everywhere,
    /// nothing to fix."
    func testInMemoryFetchAllTieBreakOrderIsInsertionOrderIndependentWithinOneProcess() async throws {
        let forwardRepo = InMemoryBetRepository()
        for bet in tiedPlacedAtBets {
            try await forwardRepo.save(bet)
        }
        let forwardOrder = try await forwardRepo.fetchAll().map(\.id)

        let reversedRepo = InMemoryBetRepository()
        for bet in tiedPlacedAtBets.reversed() {
            try await reversedRepo.save(bet)
        }
        let reversedOrder = try await reversedRepo.fetchAll().map(\.id)

        XCTAssertEqual(
            forwardOrder,
            reversedOrder,
            "expected InMemoryBetRepository's dictionary-hash-based tie-break to be insertion-order independent within one process"
        )
    }

    /// The parity contract (`InMemoryBetRepository.swift` header: "a
    /// drop-in substitute... exactly") means `fetchAll()` should return
    /// bets in the SAME order from both backing stores given the same
    /// operations. This is the sharpest version of Attack 1: even if each
    /// impl were internally self-consistent, nothing guarantees they agree
    /// with EACH OTHER on a tie-break rule, because neither documents one.
    func testFetchAllOrderParityBetweenCoreDataAndInMemoryOnTiedPlacedAt() async throws {
        let coreDataRepo = try makeCoreDataRepository()
        let inMemoryRepo = InMemoryBetRepository()

        for bet in tiedPlacedAtBets {
            try await coreDataRepo.save(bet)
            try await inMemoryRepo.save(bet)
        }

        let coreDataOrder = try await coreDataRepo.fetchAll().map(\.id)
        let inMemoryOrder = try await inMemoryRepo.fetchAll().map(\.id)

        XCTAssertEqual(
            coreDataOrder,
            inMemoryOrder,
            """
            REAL BUG (parity contract): CoreDataBetRepository and \
            InMemoryBetRepository disagree on tie-break order for equal \
            placedAt. CoreData: \(coreDataOrder). InMemory: \(inMemoryOrder). \
            Swapping repository implementations at the @main DI seam \
            changes user-visible ordering for same-timestamp bets.
            """
        )
    }

    // MARK: - Attack 2: CoreData/InMemory parity across the full op sequence

    /// UPSERT overwrite must look identical from both backing stores.
    func testParityUpsertOverwrite() async throws {
        let coreDataRepo = try makeCoreDataRepository()
        let inMemoryRepo = InMemoryBetRepository()

        try await coreDataRepo.save(TestFixtures.pendingBet)
        try await inMemoryRepo.save(TestFixtures.pendingBet)

        var updated = TestFixtures.pendingBet
        updated.event = "Updated Event"
        updated.stake = 999
        updated.result = .won
        updated.settledAt = TestFixtures.settledAt

        try await coreDataRepo.save(updated)
        try await inMemoryRepo.save(updated)

        let coreDataAll = try await coreDataRepo.fetchAll()
        let inMemoryAll = try await inMemoryRepo.fetchAll()

        XCTAssertEqual(coreDataAll, inMemoryAll)
    }

    /// `updateResult`'s settle / return-to-pending `settledAt` transitions
    /// must match between backing stores.
    func testParityUpdateResultSettledAtTransitions() async throws {
        let coreDataRepo = try makeCoreDataRepository()
        let inMemoryRepo = InMemoryBetRepository()

        try await coreDataRepo.save(TestFixtures.pendingBet)
        try await inMemoryRepo.save(TestFixtures.pendingBet)

        try await coreDataRepo.updateResult(id: TestFixtures.pendingBet.id, to: .won)
        try await inMemoryRepo.updateResult(id: TestFixtures.pendingBet.id, to: .won)

        let coreDataSettled = try await coreDataRepo.fetchAll()
        let inMemorySettled = try await inMemoryRepo.fetchAll()
        XCTAssertEqual(coreDataSettled.map(\.result), inMemorySettled.map(\.result))
        let coreDataSettledBet = try XCTUnwrap(coreDataSettled.first)
        let inMemorySettledBet = try XCTUnwrap(inMemorySettled.first)
        XCTAssertNotNil(coreDataSettledBet.settledAt, "settling should set settledAt")
        XCTAssertNotNil(inMemorySettledBet.settledAt, "settling should set settledAt")

        try await coreDataRepo.updateResult(id: TestFixtures.pendingBet.id, to: .pending)
        try await inMemoryRepo.updateResult(id: TestFixtures.pendingBet.id, to: .pending)

        let coreDataReverted = try await coreDataRepo.fetchAll()
        let inMemoryReverted = try await inMemoryRepo.fetchAll()
        XCTAssertNil(coreDataReverted.first?.settledAt)
        XCTAssertNil(inMemoryReverted.first?.settledAt)
        XCTAssertEqual(coreDataReverted, inMemoryReverted)
    }

    /// `delete` parity.
    func testParityDelete() async throws {
        let coreDataRepo = try makeCoreDataRepository()
        let inMemoryRepo = InMemoryBetRepository()

        try await coreDataRepo.save(TestFixtures.lostBet)
        try await inMemoryRepo.save(TestFixtures.lostBet)

        try await coreDataRepo.delete(id: TestFixtures.lostBet.id)
        try await inMemoryRepo.delete(id: TestFixtures.lostBet.id)

        let coreDataAll = try await coreDataRepo.fetchAll()
        let inMemoryAll = try await inMemoryRepo.fetchAll()
        XCTAssertTrue(coreDataAll.isEmpty)
        XCTAssertTrue(inMemoryAll.isEmpty)
    }

    /// Empty-store `fetchAll` parity (Attack 7).
    func testParityEmptyStoreFetchReturnsEmptyArrayBothImpls() async throws {
        let coreDataRepo = try makeCoreDataRepository()
        let inMemoryRepo = InMemoryBetRepository()

        let coreDataAll = try await coreDataRepo.fetchAll()
        let inMemoryAll = try await inMemoryRepo.fetchAll()

        XCTAssertEqual(coreDataAll, [])
        XCTAssertEqual(inMemoryAll, [])
    }

    // MARK: - Attack 3: no-op semantics on a missing id, against a NON-EMPTY store

    /// `updateResult` for a missing id is documented as a no-op
    /// (`BetRepository.swift`). The shipped suite only proves this against
    /// an EMPTY store (`testUpdateResultForMissingIDIsNoOp`), which can't
    /// distinguish "true no-op" from "silently corrupts/clobbers whatever
    /// else is in the store." This asserts the existing row survives
    /// byte-for-byte unchanged.
    func testCoreDataUpdateResultForMissingIDLeavesExistingStoreUntouched() async throws {
        let repo = try makeCoreDataRepository()
        try await repo.save(TestFixtures.wonBet)
        let before = try await repo.fetchAll()

        try await repo.updateResult(id: UUID(), to: .lost)

        let after = try await repo.fetchAll()
        XCTAssertEqual(before, after)
    }

    /// Same attack for `delete`.
    func testCoreDataDeleteForMissingIDLeavesExistingStoreUntouched() async throws {
        let repo = try makeCoreDataRepository()
        try await repo.save(TestFixtures.wonBet)
        let before = try await repo.fetchAll()

        try await repo.delete(id: UUID())

        let after = try await repo.fetchAll()
        XCTAssertEqual(before, after)
    }

    /// `InMemoryBetRepository` companion to both no-op attacks above.
    func testInMemoryMissingIDNoOpsLeaveExistingStoreUntouched() async throws {
        let repo = InMemoryBetRepository()
        try await repo.save(TestFixtures.wonBet)

        try await repo.updateResult(id: UUID(), to: .lost)
        try await repo.delete(id: UUID())

        let after = try await repo.fetchAll()
        XCTAssertEqual(after, [TestFixtures.wonBet])
    }

    // MARK: - Attack 4: unknown `result` raw value soft-falls-back to `.pending`

    /// `Bet.init(entity:)` maps an unrecognized `result` string to
    /// `.pending` rather than crashing (`CoreDataBetRepository.swift`:
    /// `result: entity.result.flatMap(BetResult.init(rawValue:)) ?? .pending`).
    /// `BetResult`'s own API can never produce a malformed raw value, so
    /// the only way to reach this path is a hand-edited/legacy store —
    /// modeled here by writing a raw `BetEntity` with a bogus `result`
    /// string directly into the SAME in-memory container the repository
    /// under test reads from, then exercising the fallback through the
    /// public `fetchAll()` API. No production code touched.
    func testFetchAllMapsUnknownResultRawValueToPendingRatherThanCrashing() async throws {
        let container = try makeInMemoryContainer()
        let repo = CoreDataBetRepository(context: container.viewContext)

        let entity = BetEntity(context: container.viewContext)
        entity.id = TestFixtures.pendingBetID
        entity.event = TestFixtures.pendingBet.event
        entity.selection = TestFixtures.pendingBet.selection
        entity.decimalOdds = TestFixtures.pendingBet.decimalOdds
        entity.estimatedWinProbability = TestFixtures.pendingBet.estimatedWinProbability
        entity.stake = TestFixtures.pendingBet.stake
        entity.placedAt = TestFixtures.pendingBet.placedAt
        entity.result = "voided" // not a BetResult case — legacy/hand-edited value
        entity.settledAt = nil
        try container.viewContext.save()

        let fetched = try await repo.fetchAll()

        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet.result, .pending, "an unrecognized result raw value must soft-fall-back to .pending, not crash or propagate garbage")
        XCTAssertEqual(bet.event, TestFixtures.pendingBet.event, "the fallback must only affect `result`, not corrupt sibling fields")
        XCTAssertNil(bet.settledAt)
    }

    // MARK: - Attack 5: write concurrency

    /// Fires many concurrent `save()` calls at `CoreDataBetRepository` for
    /// the SAME id, each with distinguishable, internally-consistent field
    /// values, and asserts (a) no crash/thrown error under real
    /// contention, (b) the store collapses to exactly one row for that id
    /// (the `@unchecked Sendable` / perform-confinement promise documented
    /// in `CoreDataBetRepository`'s file header), and (c) the surviving
    /// row's fields are internally consistent with ONE of the attempted
    /// writes — no field-level tearing where one write's `stake` ends up
    /// alongside a different write's `event`.
    func testConcurrentSavesForSameIDCollapseToOneRowWithNoFieldTearing() async throws {
        let repo = try makeCoreDataRepository()
        let id = UUID()
        let attempts = 25

        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<attempts {
                let bet = Bet(
                    id: id,
                    event: "race-\(i)",
                    selection: TestFixtures.pendingBet.selection,
                    decimalOdds: TestFixtures.pendingBet.decimalOdds,
                    estimatedWinProbability: TestFixtures.pendingBet.estimatedWinProbability,
                    stake: Double(i),
                    placedAt: TestFixtures.placedAt,
                    result: .pending,
                    settledAt: nil
                )
                group.addTask { try await repo.save(bet) }
            }
            try await group.waitForAll()
        }

        let all = try await repo.fetchAll()
        XCTAssertEqual(all.count, 1, "concurrent same-id saves must collapse to exactly one row")
        let survivor = try XCTUnwrap(all.first)
        XCTAssertEqual(
            survivor.event,
            "race-\(Int(survivor.stake))",
            "event and stake must come from the SAME write attempt — a mismatch means a torn/interleaved write"
        )
    }

    /// Fires many concurrent `save()` calls at DISTINCT ids and asserts all
    /// of them land — no crash, no dropped writes under contention.
    func testConcurrentSavesForDistinctIDsAllPersist() async throws {
        let repo = try makeCoreDataRepository()
        let count = 25
        let ids = (0..<count).map { _ in UUID() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for (i, id) in ids.enumerated() {
                let bet = Bet(
                    id: id,
                    event: "concurrent-\(i)",
                    selection: TestFixtures.pendingBet.selection,
                    decimalOdds: TestFixtures.pendingBet.decimalOdds,
                    estimatedWinProbability: TestFixtures.pendingBet.estimatedWinProbability,
                    stake: Double(i),
                    placedAt: TestFixtures.placedAt,
                    result: .pending,
                    settledAt: nil
                )
                group.addTask { try await repo.save(bet) }
            }
            try await group.waitForAll()
        }

        let all = try await repo.fetchAll()
        XCTAssertEqual(Set(all.map(\.id)), Set(ids), "every concurrently-saved distinct id must be persisted, none dropped, none duplicated")
        XCTAssertEqual(all.count, count)
    }

    /// Races `updateResult` against `delete` for the SAME id (save first,
    /// then fire both concurrently, 10x each). Whichever wins the race,
    /// the final state must be coherent — either the bet is gone, or it
    /// exists with consistent `.won`/`settledAt` fields — never a crash, a
    /// thrown error, or a duplicated/corrupted row.
    func testConcurrentUpdateResultAndDeleteForSameIDDoesNotCrashAndLeavesCoherentState() async throws {
        let repo = try makeCoreDataRepository()
        try await repo.save(TestFixtures.pendingBet)
        let id = TestFixtures.pendingBet.id

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask { try await repo.updateResult(id: id, to: .won) }
                group.addTask { try await repo.delete(id: id) }
            }
            try await group.waitForAll()
        }

        let all = try await repo.fetchAll()
        XCTAssertLessThanOrEqual(all.count, 1, "the same id must never end up duplicated by racing writes")
        if let survivor = all.first {
            XCTAssertEqual(survivor.id, id)
            if survivor.result == .won {
                XCTAssertNotNil(survivor.settledAt, "a surviving .won row must have settledAt set — no half-applied update")
            }
        }
    }

    // MARK: - Attack 6: settledAt == nil round-trip fidelity (pending bet)

    /// The shipped round-trip test (`testSaveFetchRoundTripPreservesAllFields`
    /// in `CoreDataBetRepositoryTests`) only exercises a SETTLED bet
    /// (`settledAt != nil`). `settledAt` is the one optional, nil-able
    /// persisted field (`KellyCalculator.xcdatamodel`: `optional="YES"`
    /// only on `settledAt`) — this closes that gap for the `nil` case,
    /// which is the actual production default for every newly placed bet.
    func testSaveFetchRoundTripPreservesAllNineFieldsForPendingBetWithNilSettledAt() async throws {
        let repo = try makeCoreDataRepository()
        try await repo.save(TestFixtures.pendingBet)

        let fetched = try await repo.fetchAll()

        XCTAssertEqual(fetched.count, 1)
        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet, TestFixtures.pendingBet)
        XCTAssertNil(bet.settledAt)
    }
}
