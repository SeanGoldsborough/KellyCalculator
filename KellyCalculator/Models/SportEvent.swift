//
//  SportEvent.swift
//  KellyCalculator
//
//  What: An upcoming or live sporting event with its wagerable markets.
//  Why: Consumed by the event picker and market picker in the Calculator
//  tab; produced by `OddsServiceProtocol` implementations (mock or live).
//  `league` is modeled as `String`, not an enum, so a future live odds
//  provider can never fail to decode on an unrecognized league value.
//

import Foundation

/// An upcoming sporting event, e.g. "Eagles @ Cowboys", with its offered
/// markets.
struct SportEvent: Identifiable, Codable, Equatable, Hashable {
    /// Stable identity.
    let id: UUID
    /// League name, e.g. "NFL" or "NBA". String (not enum) so decoding an
    /// unrecognized league from a live provider never throws.
    var league: String
    /// Home team display name.
    var homeTeam: String
    /// Away team display name.
    var awayTeam: String
    /// Scheduled start time.
    var startTime: Date
    /// Markets offered for this event (moneyline, spread, total, ...).
    var markets: [Market]

    /// Human-readable title in "Away @ Home" convention, matching how
    /// sportsbooks display matchups.
    var title: String {
        "\(awayTeam) @ \(homeTeam)"
    }
}
