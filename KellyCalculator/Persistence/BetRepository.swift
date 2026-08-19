//
//  BetRepository.swift
//  KellyCalculator
//
//  What: Storage-agnostic contract for persisting and retrieving `Bet`s.
//  Why: ViewModels (Track D) depend on this protocol only, never on Core
//  Data directly, so the concrete backing store is swappable via
//  constructor injection at `@main` — `CoreDataBetRepository` in the app,
//  `InMemoryBetRepository` for tests and SwiftUI previews.
//

import Foundation

/// Persists and retrieves `Bet`s. All methods are `async throws`.
///
/// This is the STABLE CONTRACT downstream tracks build against — changing a
/// method signature here is a breaking change for every conformer and
/// caller.
protocol BetRepository: Sendable {
    /// Inserts or updates the given bet, keyed on `bet.id` (UPSERT — there
    /// is no separate insert-only path). If a bet with the same `id`
    /// already exists, every field is overwritten with `bet`'s values;
    /// otherwise a new bet is created.
    func save(_ bet: Bet) async throws

    /// Returns all persisted bets, sorted by `placedAt` descending (most
    /// recently placed first).
    func fetchAll() async throws -> [Bet]

    /// Updates the result of the bet with the given `id`.
    ///
    /// Moving to `.won`, `.lost`, or `.push` sets `settledAt` to the current
    /// date. Moving back to `.pending` clears `settledAt` to `nil`. If no
    /// bet exists with the given `id`, this is a no-op (mirrors
    /// `delete(id:)`'s "if it exists" semantics — neither method treats a
    /// missing id as an error condition).
    func updateResult(id: UUID, to result: BetResult) async throws

    /// Deletes the bet with the given `id`, if it exists. A missing `id` is
    /// not an error.
    func delete(id: UUID) async throws
}
