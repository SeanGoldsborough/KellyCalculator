//
//  OddsServiceProtocol.swift
//  KellyCalculator
//
//  What: The contract for fetching upcoming sporting events and their
//  wagerable markets, independent of where the data comes from.
//  Why: Both `MockOddsService` (seeded, offline demo data) and
//  `LiveOddsService` (real provider, not wired up — see HANDOFF §10.3)
//  conform to this single protocol, so the app entry point can swap
//  implementations with a one-line change and every consumer (ViewModels,
//  previews, tests) stays untouched.
//

import Foundation

/// Fetches upcoming sporting events and per-event markets. Conforming types
/// must be `Sendable` since they are constructed once at `@main` and shared
/// across `@MainActor`-isolated ViewModels.
protocol OddsServiceProtocol: Sendable {
    /// Fetches upcoming events in stable, documented order: NFL events
    /// first, then NBA events. Implementations must not reorder events
    /// between calls.
    /// - Returns: The list of upcoming `SportEvent`s.
    /// - Throws: An `OddsServiceError` (or a networking error, for
    ///   `LiveOddsService`) if the fetch fails.
    func fetchUpcomingEvents() async throws -> [SportEvent]

    /// Fetches the markets offered for a single event.
    /// - Parameter eventID: The `SportEvent.id` to look up.
    /// - Returns: The markets for that event.
    /// - Throws: `OddsServiceError.eventNotFound` if `eventID` does not
    ///   match any known event.
    func fetchMarkets(for eventID: UUID) async throws -> [Market]
}

/// Errors an `OddsServiceProtocol` implementation can surface.
enum OddsServiceError: Error, Sendable, Equatable {
    /// `fetchMarkets(for:)` was called with an `eventID` that doesn't match
    /// any known event.
    case eventNotFound
    /// The provider response could not be interpreted (e.g. unexpected
    /// shape after successful decoding).
    case invalidResponse
    /// The HTTP response was not in the 2xx range. Carries the status code.
    case badStatus(Int)
    /// The response body failed to decode into the expected DTO shape.
    case decodingFailed
}
