//
//  EventListViewModel.swift
//  KellyCalculator
//
//  What: Loads upcoming events from `OddsServiceProtocol` and groups them by
//  league for the event-picker sheet (HANDOFF §7.1).
//  Why: Keeps the fetch/loading/error lifecycle and the grouping transform
//  out of SwiftUI so both are independently unit-testable.
//

import Foundation
import Observation

/// One league's events, in the order the league was first encountered in
/// the source list (e.g. NFL group before NBA group, matching
/// `OddsServiceProtocol.fetchUpcomingEvents()`'s documented NFL-then-NBA
/// order).
struct LeagueGroup: Identifiable, Sendable {
    /// League name, e.g. "NFL".
    let league: String
    /// This league's events, in source order.
    let events: [SportEvent]

    /// Stable identity for `ForEach` — the league name is unique per group.
    var id: String { league }
}

/// ViewModel for the event-picker sheet on the Calculator tab.
@Observable
@MainActor
final class EventListViewModel {

    private let oddsService: OddsServiceProtocol

    /// Loaded events, grouped by league in first-appearance order. Empty
    /// until `load()` succeeds at least once.
    var groupedEvents: [LeagueGroup] = []
    /// `true` while `load()`'s fetch is in flight.
    var isLoading = false
    /// Set when `load()`'s fetch fails; cleared at the start of the next
    /// `load()` call.
    var errorMessage: String?

    /// - Parameter oddsService: Source of upcoming events.
    init(oddsService: OddsServiceProtocol) {
        self.oddsService = oddsService
    }

    /// Fetches upcoming events and regroups them by league.
    ///
    /// On failure, clears `groupedEvents` (rather than leaving stale data
    /// on screen alongside an error message) and sets `errorMessage`. Never
    /// throws: callers observe the outcome via `groupedEvents` /
    /// `errorMessage`, not a thrown error.
    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let events = try await oddsService.fetchUpcomingEvents()
            groupedEvents = Self.group(events)
        } catch {
            errorMessage = "Couldn't load events: \(error.localizedDescription)"
            groupedEvents = []
        }
    }

    /// Groups events by `league`, preserving FIRST-APPEARANCE order of both
    /// the leagues and the events within each league.
    ///
    /// Deliberately does NOT use `Dictionary(grouping:)` — dictionary
    /// iteration order is unspecified
    /// (https://developer.apple.com/documentation/swift/dictionary), which
    /// would silently scramble the documented NFL-then-NBA event order.
    /// Instead this iterates the source list once, tracking an ordered list
    /// of league keys alongside an accumulator dictionary.
    ///
    /// - Parameter events: Source events, in the order they should be
    ///   grouped.
    /// - Returns: One `LeagueGroup` per distinct league, in the order each
    ///   league first appeared in `events`.
    static func group(_ events: [SportEvent]) -> [LeagueGroup] {
        var order: [String] = []
        var eventsByLeague: [String: [SportEvent]] = [:]

        for event in events {
            if eventsByLeague[event.league] == nil {
                order.append(event.league)
                eventsByLeague[event.league] = [event]
            } else {
                eventsByLeague[event.league]?.append(event)
            }
        }

        return order.map { league in
            LeagueGroup(league: league, events: eventsByLeague[league] ?? [])
        }
    }
}
