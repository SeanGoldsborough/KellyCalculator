//
//  CoreDataBetRepository.swift
//  KellyCalculator
//
//  What: Core Data-backed `BetRepository`. Persists `Bet`s as `BetEntity`
//  rows and maps back to the `Bet` value type on every read. Also owns the
//  `Bet <-> BetEntity` mapping (there is no separate mapping file — this is
//  the only place it is used).
//  Why: Track B's concrete production repository, injected at `@main` as
//  `CoreDataBetRepository(context: CoreDataStack.shared.viewContext)`.
//

import CoreData
import Foundation

/// Core Data-backed `BetRepository`.
///
/// `@unchecked Sendable`: this class holds two `NSManagedObjectContext`s,
/// neither of which is `Sendable`. Every access to either context — reads
/// on `readContext`, writes on `writeContext` — happens inside that
/// context's own `perform(schedule:_:)` closure, which serializes the work
/// onto the context's private queue
/// (https://developer.apple.com/documentation/coredata/nsmanagedobjectcontext/perform(schedule:_:)).
/// `BetEntity` (not `Sendable`) never leaves a `perform` closure — mapping
/// to the `Sendable` `Bet` value type happens inside the closure, and only
/// `Bet`/`[Bet]`/`Void` cross back out. There is no other mutable state on
/// this type, so there is no data race for the compiler to miss.
final class CoreDataBetRepository: BetRepository, @unchecked Sendable {
    /// Context supplied by the caller (`CoreDataStack.shared.viewContext`
    /// in production) — used for reads only.
    private let readContext: NSManagedObjectContext

    /// Private-queue context used for all writes. Built from the injected
    /// context's persistent store coordinator — NOT as a parent/child of
    /// `readContext` — so this repository depends only on the context it
    /// was given, never on `CoreDataStack.shared` directly.
    private let writeContext: NSManagedObjectContext

    /// - Parameter context: the context to read from (main-queue
    ///   `viewContext` in production, an in-memory `viewContext` in tests).
    ///   A private-queue write context sharing `context`'s persistent store
    ///   coordinator is derived internally, so writes never run on the
    ///   caller's queue.
    init(context: NSManagedObjectContext) {
        self.readContext = context
        let writeContext = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        writeContext.persistentStoreCoordinator = context.persistentStoreCoordinator
        // A duplicate-`id` save should overwrite rather than throw if the
        // store-level uniqueness constraint is ever exercised (in practice
        // `save(_:)` fetches-before-creating, so the constraint is a safety
        // net, not the primary UPSERT mechanism). Empirically (see
        // `save(_:)` below and `CoreDataBetRepositoryTests`), this
        // toolchain's `NSInMemoryStoreType` DOES enforce the uniqueness
        // constraint at save time; without this merge policy a raw
        // duplicate-`id` save throws `NSManagedObjectConstraintMergeError`
        // instead of resolving.
        //
        // Constructed via `NSMergePolicy(merge:)` rather than referencing
        // the `NSMergeByPropertyObjectTrumpMergePolicy` global directly:
        // that global is imported as a non-`Sendable` mutable `var`
        // (`COREDATA_EXTERN id`), which Swift 6 strict concurrency flags as
        // unsafe shared state. `NSMergePolicy(merge:)` builds an equivalent
        // policy instance without touching the global.
        writeContext.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        self.writeContext = writeContext
    }

    /// UPSERT keyed on `bet.id`: fetches the existing `BetEntity` with this
    /// `id` (fetch limit 1) and overwrites every field, or creates a new
    /// entity if none exists.
    ///
    /// Empirical note (Xcode 26 / iOS 26 SDK toolchain, `NSInMemoryStoreType`
    /// used by `CoreDataBetRepositoryTests`): the entity's uniqueness
    /// constraint on `id` IS enforced by the in-memory store, contrary to
    /// the common assumption that unique constraints are a SQLite-only
    /// mechanism. Directly inserting two distinct `BetEntity` objects with
    /// the same `id` in one context and saving throws
    /// `NSManagedObjectConstraintMergeError` (`NSCocoaErrorDomain` code
    /// 133021) under that context's default merge policy — see
    /// `testDuplicateIDRawInsertWithDefaultMergePolicyThrows` in
    /// `CoreDataBetRepositoryTests`. With the object-trump merge policy
    /// this repository's write context uses (see `init`), the same raw
    /// duplicate insert does NOT throw and collapses to one row instead —
    /// see `testDuplicateIDRawInsertWithObjectTrumpMergePolicyDoesNotThrow`.
    /// `save(_:)` still never *relies* on the constraint/merge-policy to
    /// reject or collapse a duplicate: it always fetches by `id` first and
    /// updates in place, so the "exactly one row per id" guarantee comes
    /// primarily from this method's own logic, with the merge policy as a
    /// defense-in-depth backstop.
    func save(_ bet: Bet) async throws {
        try await writeContext.perform {
            let request = BetEntity.fetchRequest()
            request.predicate = NSPredicate(format: "id == %@", bet.id as CVarArg)
            request.fetchLimit = 1
            let entity = try self.writeContext.fetch(request).first ?? BetEntity(context: self.writeContext)
            bet.apply(to: entity)
            try self.writeContext.save()
        }
    }

    /// Fetches every persisted bet, sorted `placedAt` descending with a
    /// deterministic secondary tie-break on `id.uuidString` ascending for
    /// bets that share an identical `placedAt` (batch/seeded data, or two
    /// "Place Bet" taps landing in the same instant).
    ///
    /// The `NSSortDescriptor` below gives the fetch a `placedAt` ordering
    /// hint, but per Apple's docs "the order of objects is not otherwise
    /// guaranteed" for rows a fetch's sort descriptors don't fully
    /// distinguish
    /// (https://developer.apple.com/documentation/coredata/nsfetchrequest/sortdescriptors) —
    /// confirmed empirically by
    /// `CoreDataBetRepositoryAdversarialTests.testFetchAllTieBreakOrderDependsOnInsertionOrderNotOnData`,
    /// which showed the tie order tracked insertion history, not the bets'
    /// own data. A second `NSSortDescriptor` on `id` was rejected: `UUID`
    /// bridges to `NSUUID`, which documents no `compare:` ordering, and
    /// nothing guarantees a store-level UUID sort agrees with Swift's
    /// `String.<` order on `id.uuidString` — the exact comparator
    /// `InMemoryBetRepository.fetchAll()` uses for its own tie-break. To
    /// guarantee the two repositories are byte-identical for ties (the
    /// documented "drop-in substitute" contract in
    /// `InMemoryBetRepository.swift`), the tie-break runs here in Swift,
    /// over the already-mapped `[Bet]` array, using the literal same
    /// two-key comparator (`fetchAllOrder`, bottom of this file) both
    /// repositories share — not any store-level ordering guarantee.
    func fetchAll() async throws -> [Bet] {
        try await readContext.perform {
            let request = BetEntity.fetchRequest()
            request.sortDescriptors = [NSSortDescriptor(keyPath: \BetEntity.placedAt, ascending: false)]
            let bets = try self.readContext.fetch(request).map(Bet.init(entity:))
            return bets.sorted(by: fetchAllOrder)
        }
    }

    /// Updates the result (and `settledAt`, per the protocol's rule) of the
    /// bet with the given `id`. No-op if no bet with that `id` exists.
    func updateResult(id: UUID, to result: BetResult) async throws {
        try await writeContext.perform {
            let request = BetEntity.fetchRequest()
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            request.fetchLimit = 1
            guard let entity = try self.writeContext.fetch(request).first else { return }
            entity.result = result.rawValue
            entity.settledAt = result == .pending ? nil : Date()
            try self.writeContext.save()
        }
    }

    /// Deletes the bet with the given `id`. No-op if no bet with that `id`
    /// exists.
    func delete(id: UUID) async throws {
        try await writeContext.perform {
            let request = BetEntity.fetchRequest()
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            request.fetchLimit = 1
            guard let entity = try self.writeContext.fetch(request).first else { return }
            self.writeContext.delete(entity)
            try self.writeContext.save()
        }
    }
}

// MARK: - Bet <-> BetEntity mapping

private extension Bet {
    /// Builds a `Bet` from a persisted `BetEntity`. Must run inside the
    /// owning context's `perform` closure (see `CoreDataBetRepository`
    /// file header) — `BetEntity` is not `Sendable` and must never cross an
    /// async/actor boundary itself.
    ///
    /// Guard-unwraps `id`/`event`/`selection`/`placedAt` rather than force
    /// unwrapping: every one of these attributes is `optional="NO"` in
    /// `KellyCalculator.xcdatamodel`, so Core Data itself refuses to save a
    /// `BetEntity` missing any of them — but Xcode's "Class Definition"
    /// codegen still types the generated Swift properties as `Optional`
    /// for every reference-type (`String`/`Date`/`UUID`) attribute
    /// regardless of the model's "Optional" flag (empirically confirmed on
    /// this toolchain — Xcode 26 / Swift 6.2 — by inspecting the generated
    /// `BetEntity+CoreDataProperties.swift`). A nil value here means the
    /// store itself is corrupted, not a recoverable runtime condition, so
    /// this fatal-errors rather than silently fabricating data — same
    /// reasoning as `CoreDataStack.model`'s guard-unwrap.
    ///
    /// `result` is handled separately with a soft fallback to `.pending`
    /// (never crashes): `BetEntity.result` is a plain `String` attribute,
    /// so an unrecognized raw value (hand-edited store, future case
    /// rename) is plausible without indicating corruption.
    init(entity: BetEntity) {
        guard
            let id = entity.id,
            let event = entity.event,
            let selection = entity.selection,
            let placedAt = entity.placedAt
        else {
            fatalError("BetEntity is missing a required, non-optional attribute; the store is corrupted.")
        }
        self.init(
            id: id,
            event: event,
            selection: selection,
            decimalOdds: entity.decimalOdds,
            estimatedWinProbability: entity.estimatedWinProbability,
            stake: entity.stake,
            placedAt: placedAt,
            result: entity.result.flatMap(BetResult.init(rawValue:)) ?? .pending,
            settledAt: entity.settledAt
        )
    }

    /// Writes every persisted field from `self` onto `entity`, in place.
    /// Used for both halves of `save(_:)`'s UPSERT — the caller decides
    /// whether `entity` was just fetched or freshly created.
    func apply(to entity: BetEntity) {
        entity.id = id
        entity.event = event
        entity.selection = selection
        entity.decimalOdds = decimalOdds
        entity.estimatedWinProbability = estimatedWinProbability
        entity.stake = stake
        entity.placedAt = placedAt
        entity.result = result.rawValue
        entity.settledAt = settledAt
    }
}

/// `fetchAll()`'s ordering: `placedAt` descending, then `id.uuidString`
/// ascending as a deterministic tie-break.
///
/// Declared `fileprivate` and defined with the LITERAL SAME body in both
/// `CoreDataBetRepository.swift` and `InMemoryBetRepository.swift` (rather
/// than shared via one symbol) so the two independent `fetchAll()`
/// implementations can never drift apart — this is what guarantees
/// CoreData/InMemory parity for tied `placedAt` values, not any Core Data
/// or `Dictionary` ordering guarantee (see `fetchAll()`'s doc comment
/// above for why a store-level secondary `NSSortDescriptor` on `id` was
/// rejected).
fileprivate func fetchAllOrder(_ lhs: Bet, _ rhs: Bet) -> Bool {
    if lhs.placedAt != rhs.placedAt {
        return lhs.placedAt > rhs.placedAt
    }
    return lhs.id.uuidString < rhs.id.uuidString
}
