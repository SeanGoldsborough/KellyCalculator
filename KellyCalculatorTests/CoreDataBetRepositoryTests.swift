//
//  CoreDataBetRepositoryTests.swift
//  KellyCalculatorTests
//
//  What: Save/fetch round-trip, UPSERT, updateResult, delete, and
//  sort-order coverage for `CoreDataBetRepository`, against a fresh
//  in-memory Core Data store per test.
//  Why: `BetRepository` is the stable contract downstream ViewModels build
//  on — this suite is the regression guard for it, plus an empirical check
//  of the in-memory store's uniqueness-constraint behavior on this
//  toolchain.
//

import CoreData
import XCTest
@testable import KellyCalculator

final class CoreDataBetRepositoryTests: XCTestCase {
    private var container: NSPersistentContainer!
    private var repository: CoreDataBetRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()

        // Reuses `CoreDataStack.model` — the one model instance loaded from
        // the bundle — rather than loading a second copy. Loading a second
        // `NSManagedObjectModel` for the same `.momd` is what triggers Core
        // Data's "Multiple NSEntityDescriptions claim the NSManagedObject
        // subclass" crash/warning. See `CoreDataStack.swift`.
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
        XCTAssertNil(loadError, "failed to load in-memory store: \(String(describing: loadError))")

        self.container = container
        self.repository = CoreDataBetRepository(context: container.viewContext)
    }

    override func tearDownWithError() throws {
        container = nil
        repository = nil
        try super.tearDownWithError()
    }

    // MARK: - Save / fetch round-trip

    /// Saving a bet and fetching it back preserves all 9 persisted fields.
    func testSaveFetchRoundTripPreservesAllFields() async throws {
        try await repository.save(TestFixtures.wonBet)

        let fetched = try await repository.fetchAll()

        XCTAssertEqual(fetched.count, 1)
        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet.id, TestFixtures.wonBet.id)
        XCTAssertEqual(bet.event, TestFixtures.wonBet.event)
        XCTAssertEqual(bet.selection, TestFixtures.wonBet.selection)
        XCTAssertEqual(bet.decimalOdds, TestFixtures.wonBet.decimalOdds)
        XCTAssertEqual(bet.estimatedWinProbability, TestFixtures.wonBet.estimatedWinProbability)
        XCTAssertEqual(bet.stake, TestFixtures.wonBet.stake)
        XCTAssertEqual(bet.placedAt, TestFixtures.wonBet.placedAt)
        XCTAssertEqual(bet.result, TestFixtures.wonBet.result)
        XCTAssertEqual(bet.settledAt, TestFixtures.wonBet.settledAt)
    }

    // MARK: - UPSERT

    /// Saving the same `id` twice overwrites in place: exactly one row
    /// remains, holding the second save's field values. This is the
    /// uniqueness test the architect spec asks for.
    func testSaveTwiceWithSameIDUpserts() async throws {
        try await repository.save(TestFixtures.pendingBet)

        var updated = TestFixtures.pendingBet
        updated.event = "Updated Event"
        updated.stake = 999
        updated.result = .won
        updated.settledAt = TestFixtures.settledAt
        try await repository.save(updated)

        let fetched = try await repository.fetchAll()

        XCTAssertEqual(fetched.count, 1, "duplicate-id save must overwrite, not insert a second row")
        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet.event, "Updated Event")
        XCTAssertEqual(bet.stake, 999)
        XCTAssertEqual(bet.result, .won)
        XCTAssertEqual(bet.settledAt, TestFixtures.settledAt)
    }

    /// Empirical check backing the comments in `CoreDataBetRepository`: on
    /// this toolchain's `NSInMemoryStoreType`, does the `id` uniqueness
    /// constraint reject a duplicate at the store level? Bypasses the
    /// repository's fetch-then-update UPSERT path entirely and inserts two
    /// distinct `BetEntity` objects with the same `id` directly, to observe
    /// the store's raw behavior under the context's default merge policy
    /// (`NSErrorMergePolicy`, same as `container.viewContext` out of the
    /// box).
    ///
    /// Result on this toolchain (Xcode 26 / iOS 26 SDK): the constraint IS
    /// enforced — `save()` throws `NSManagedObjectConstraintMergeError`
    /// (`NSCocoaErrorDomain` code 133021, "merge policy failed - unable to
    /// complete merging due to multiple conflicting constraint
    /// violations"). This contradicts the common assumption that
    /// `NSInMemoryStoreType` doesn't enforce uniqueness constraints — on
    /// this toolchain it does, but only resolves the conflict if the
    /// context's merge policy knows how; the default policy does not, so
    /// it surfaces the conflict as an error instead. See
    /// `testDuplicateIDRawInsertWithObjectTrumpMergePolicyDoesNotThrow`
    /// below for what happens with the merge policy `CoreDataBetRepository`
    /// actually configures on its write context.
    func testDuplicateIDRawInsertWithDefaultMergePolicyThrows() throws {
        let context = container.viewContext
        let bet = TestFixtures.pendingBet
        for _ in 0..<2 {
            let entity = BetEntity(context: context)
            entity.id = bet.id
            entity.event = bet.event
            entity.selection = bet.selection
            entity.decimalOdds = bet.decimalOdds
            entity.estimatedWinProbability = bet.estimatedWinProbability
            entity.stake = bet.stake
            entity.placedAt = bet.placedAt
            entity.result = bet.result.rawValue
            entity.settledAt = bet.settledAt
        }

        XCTAssertThrowsError(try context.save()) { error in
            let nsError = error as NSError
            XCTAssertEqual(nsError.domain, NSCocoaErrorDomain)
            XCTAssertEqual(nsError.code, 133021, "expected NSManagedObjectConstraintMergeError")
        }
    }

    /// Companion to the test above: with the SAME raw duplicate-`id`
    /// insert, but the context's `mergePolicy` set to
    /// `.mergeByPropertyObjectTrumpMergePolicyType` — exactly what
    /// `CoreDataBetRepository`'s write context uses (see its `init`) —
    /// `save()` does NOT throw, and the store collapses the conflict to a
    /// single row. This is the empirical justification for that merge
    /// policy choice: it is what makes a duplicate-`id` save resilient
    /// even if the repository's own fetch-before-create UPSERT logic were
    /// ever bypassed.
    func testDuplicateIDRawInsertWithObjectTrumpMergePolicyDoesNotThrow() throws {
        let context = container.viewContext
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        let bet = TestFixtures.pendingBet
        for _ in 0..<2 {
            let entity = BetEntity(context: context)
            entity.id = bet.id
            entity.event = bet.event
            entity.selection = bet.selection
            entity.decimalOdds = bet.decimalOdds
            entity.estimatedWinProbability = bet.estimatedWinProbability
            entity.stake = bet.stake
            entity.placedAt = bet.placedAt
            entity.result = bet.result.rawValue
            entity.settledAt = bet.settledAt
        }

        XCTAssertNoThrow(try context.save())

        let rows = try context.fetch(BetEntity.fetchRequest())
        XCTAssertEqual(rows.count, 1, "object-trump merge policy should collapse the duplicate-id conflict to one row")
    }

    // MARK: - updateResult

    /// Settling a bet sets `settledAt` to a non-nil value (never asserts
    /// the exact timestamp, per architect spec).
    func testUpdateResultToSettledSetsSettledAt() async throws {
        try await repository.save(TestFixtures.pendingBet)

        try await repository.updateResult(id: TestFixtures.pendingBet.id, to: .won)

        let fetched = try await repository.fetchAll()
        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet.result, .won)
        XCTAssertNotNil(bet.settledAt)
    }

    /// Returning a settled bet to `.pending` clears `settledAt`.
    func testUpdateResultBackToPendingClearsSettledAt() async throws {
        try await repository.save(TestFixtures.wonBet)

        try await repository.updateResult(id: TestFixtures.wonBet.id, to: .pending)

        let fetched = try await repository.fetchAll()
        let bet = try XCTUnwrap(fetched.first)
        XCTAssertEqual(bet.result, .pending)
        XCTAssertNil(bet.settledAt)
    }

    /// Updating a nonexistent id is a no-op, not an error.
    func testUpdateResultForMissingIDIsNoOp() async throws {
        try await repository.updateResult(id: UUID(), to: .won)

        let all = try await repository.fetchAll()
        XCTAssertTrue(all.isEmpty)
    }

    // MARK: - delete

    /// Deleting a persisted bet removes it.
    func testDeleteRemovesBet() async throws {
        try await repository.save(TestFixtures.lostBet)

        try await repository.delete(id: TestFixtures.lostBet.id)

        let all = try await repository.fetchAll()
        XCTAssertTrue(all.isEmpty)
    }

    /// Deleting a nonexistent id is a no-op, not an error.
    func testDeleteForMissingIDIsNoOp() async throws {
        try await repository.delete(id: UUID())
        // Reaching here without a thrown error is the assertion.
    }

    // MARK: - sort order

    /// `fetchAll` returns bets sorted by `placedAt` descending.
    func testFetchAllSortsByPlacedAtDescending() async throws {
        let earlier = TestFixtures.pendingBet // placedAt == TestFixtures.placedAt
        var later = TestFixtures.lostBet
        later.placedAt = TestFixtures.settledAt // one day after `placedAt`

        try await repository.save(earlier)
        try await repository.save(later)

        let fetched = try await repository.fetchAll()

        XCTAssertEqual(fetched.map(\.id), [later.id, earlier.id])
    }
}
