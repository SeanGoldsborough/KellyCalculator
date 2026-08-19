//
//  InMemoryBetRepository.swift
//  KellyCalculator
//
//  What: In-memory `BetRepository` backed by a `[UUID: Bet]` dictionary.
//  Why: For unit tests that don't need Core Data and for SwiftUI previews —
//  no store to load, no `.momd`, instant reset per test/preview.
//

import Foundation

/// In-memory `BetRepository`, backed by a `[UUID: Bet]` dictionary.
///
/// An `actor` rather than a class with locking: all storage access is
/// already actor-isolated by construction, and there is no Core Data
/// context to route work through. Mirrors `CoreDataBetRepository`'s UPSERT,
/// sort, and `settledAt` semantics exactly so it is a drop-in substitute in
/// tests and previews.
actor InMemoryBetRepository: BetRepository {
    private var betsByID: [UUID: Bet] = [:]

    /// Creates an empty repository, optionally seeded with bets (useful for
    /// SwiftUI previews).
    init(seed: [Bet] = []) {
        for bet in seed {
            betsByID[bet.id] = bet
        }
    }

    /// Inserts or overwrites (UPSERT, keyed on `bet.id`).
    func save(_ bet: Bet) async throws {
        betsByID[bet.id] = bet
    }

    /// Returns all bets sorted by `placedAt` descending, with a
    /// deterministic secondary tie-break on `id.uuidString` ascending for
    /// bets that share an identical `placedAt`.
    ///
    /// `betsByID.values` iteration order is unspecified
    /// (https://developer.apple.com/documentation/swift/dictionary) and, per
    /// `CoreDataBetRepositoryAdversarialTests.testInMemoryFetchAllTieBreakOrderIsInsertionOrderIndependentWithinOneProcess`,
    /// empirically tracks insertion history on this toolchain, not just key
    /// hashes — so `placedAt` alone left tied bets in a non-deterministic
    /// order here too. `fetchAllOrder` (bottom of this file) is the literal
    /// same comparator `CoreDataBetRepository.fetchAll()` uses, so the two
    /// backing stores agree on tie order — the documented "drop-in
    /// substitute" contract above.
    func fetchAll() async throws -> [Bet] {
        betsByID.values.sorted(by: fetchAllOrder)
    }

    /// Updates the result of the bet with the given `id`, applying the same
    /// `settledAt` rule as `CoreDataBetRepository`: set to now for
    /// `.won`/`.lost`/`.push`, cleared to `nil` for `.pending`. No-op if no
    /// bet with that `id` exists.
    func updateResult(id: UUID, to result: BetResult) async throws {
        guard var bet = betsByID[id] else { return }
        bet.result = result
        bet.settledAt = result == .pending ? nil : Date()
        betsByID[id] = bet
    }

    /// Removes the bet with the given `id`. No-op if no bet with that `id`
    /// exists.
    func delete(id: UUID) async throws {
        betsByID.removeValue(forKey: id)
    }
}

/// `fetchAll()`'s ordering: `placedAt` descending, then `id.uuidString`
/// ascending as a deterministic tie-break.
///
/// Declared `fileprivate` and defined with the LITERAL SAME body as the
/// function of the same name in `CoreDataBetRepository.swift` (rather than
/// shared via one symbol) so the two independent `fetchAll()`
/// implementations can never drift apart — this is what guarantees
/// CoreData/InMemory parity for tied `placedAt` values.
fileprivate func fetchAllOrder(_ lhs: Bet, _ rhs: Bet) -> Bool {
    if lhs.placedAt != rhs.placedAt {
        return lhs.placedAt > rhs.placedAt
    }
    return lhs.id.uuidString < rhs.id.uuidString
}
