//
//  LiveOddsService.swift
//  KellyCalculator
//
//  What: A URLSession-backed `OddsServiceProtocol` implementation targeting
//  a provider shaped like The Odds API (https://the-odds-api.com) — GET
//  /v4/sports/{sport}/odds with an apiKey query parameter and decimal odds.
//  Why: Demonstrates async/await networking, protocol-based service design,
//  and a testable network layer per HANDOFF §10.2, without requiring a real
//  API key, network access, or rate-limit risk during the interview demo
//  (HANDOFF §10.3 — mock-only). To activate: construct `LiveOddsService`
//  with a real API key and pass it as `oddsService` at `@main` instead of
//  `MockOddsService()`. Not wired up anywhere in the app.
//

import CryptoKit
import Foundation
import os

/// `OddsServiceProtocol` implementation that calls a real odds provider
/// over HTTPS. Structured to compile and be unit-testable but is not
/// currently constructed or called anywhere in the app — see the
/// activation note above.
struct LiveOddsService: OddsServiceProtocol {
    /// Provider API key. Supplied by the caller at construction time —
    /// never hardcoded here.
    let apiKey: String
    /// The `URLSession` used for requests. Has no property default so it is
    /// not silently dropped from the memberwise initializer; `init` below
    /// gives it an explicit `.shared` default while still accepting an
    /// injected session (e.g. one configured with a mock `URLProtocol`) for
    /// testing.
    let session: URLSession
    /// The provider's base URL, e.g. `https://api.the-odds-api.com`.
    let baseURL: URL

    private let logger = Logger(subsystem: "com.kellycalculator.app", category: "LiveOddsService")

    /// Creates a `LiveOddsService`.
    /// - Parameters:
    ///   - apiKey: Provider API key, supplied by the caller.
    ///   - baseURL: The provider's base URL.
    ///   - session: The `URLSession` to issue requests on. Defaults to
    ///     `.shared`; pass a session backed by a mock `URLProtocol` in tests
    ///     to avoid real network access.
    init(apiKey: String, baseURL: URL, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.session = session
    }

    /// Fetches upcoming events across the supported sports (NFL, then NBA —
    /// matching `OddsServiceProtocol`'s documented stable order) and maps
    /// each provider event to a domain `SportEvent`.
    func fetchUpcomingEvents() async throws -> [SportEvent] {
        var events: [SportEvent] = []
        for sport in ["americanfootball_nfl", "basketball_nba"] {
            let dtos = try await fetchEventDTOs(sport: sport)
            events.append(contentsOf: dtos.map(Self.mapEvent))
        }
        return events
    }

    /// Fetches all upcoming events and filters to the one matching
    /// `eventID`. The provider has no single-event-by-id endpoint, so this
    /// is fetch-all-then-filter.
    /// - Throws: `OddsServiceError.eventNotFound` if no fetched event maps
    ///   to `eventID`.
    func fetchMarkets(for eventID: UUID) async throws -> [Market] {
        let events = try await fetchUpcomingEvents()
        guard let event = events.first(where: { $0.id == eventID }) else {
            throw OddsServiceError.eventNotFound
        }
        return event.markets
    }

    /// Issues the GET request for one sport's odds and decodes the response
    /// body into `EventDTO`s.
    private func fetchEventDTOs(sport: String) async throws -> [EventDTO] {
        guard var components = URLComponents(url: baseURL.appendingPathComponent("v4/sports/\(sport)/odds"), resolvingAgainstBaseURL: false) else {
            throw OddsServiceError.invalidResponse
        }
        components.queryItems = [
            URLQueryItem(name: "apiKey", value: apiKey),
            URLQueryItem(name: "oddsFormat", value: "decimal"),
            URLQueryItem(name: "markets", value: "h2h,spreads,totals")
        ]
        guard let url = components.url else {
            throw OddsServiceError.invalidResponse
        }

        let (data, response) = try await session.data(from: url)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OddsServiceError.invalidResponse
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            logger.error("Odds fetch for \(sport, privacy: .public) failed with status \(httpResponse.statusCode, privacy: .public)")
            throw OddsServiceError.badStatus(httpResponse.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([EventDTO].self, from: data)
        } catch {
            logger.error("Odds decode for \(sport, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            throw OddsServiceError.decodingFailed
        }
    }

    /// Maps a provider `EventDTO` to the domain `SportEvent`, taking the
    /// first bookmaker's prices (simplification for the demo — a
    /// production build would let the user pick a book or shop the best
    /// line across all returned bookmakers).
    private static func mapEvent(_ dto: EventDTO) -> SportEvent {
        let markets = dto.bookmakers.first?.markets.flatMap { mapMarkets($0, eventID: dto.id) } ?? []
        return SportEvent(
            id: deterministicUUID(from: dto.id),
            league: dto.sport_title,
            homeTeam: dto.home_team,
            awayTeam: dto.away_team,
            startTime: dto.commence_time,
            markets: markets
        )
    }

    /// Maps one provider `MarketDTO` to zero or more domain `Market`s (one
    /// per outcome), composing the spread/total point into the display
    /// name (e.g. "Eagles -3.5", "Over 47.5") since `Market.name` embeds
    /// the line rather than exposing a structured field. `eventID` (the
    /// provider's event id string) is folded into each outcome's id seed
    /// so market ids are unique across the whole catalog, not just within
    /// one event — two different games can otherwise offer an
    /// identically-keyed market (e.g. both "totals|Over|47.5").
    private static func mapMarkets(_ dto: MarketDTO, eventID: String) -> [Market] {
        guard let type = marketType(for: dto.key) else { return [] }
        return dto.outcomes.map { outcome in
            let name: String
            if let point = outcome.point {
                let sign = point > 0 ? "+" : ""
                name = "\(outcome.name) \(sign)\(point)"
            } else {
                name = "\(outcome.name) ML"
            }
            let pointComponent = outcome.point.map { String($0) } ?? ""
            let idSeed = "\(eventID)|\(dto.key)|\(outcome.name)|\(pointComponent)"
            return Market(
                id: deterministicUUID(from: idSeed),
                name: name,
                type: type,
                decimalOdds: outcome.price
            )
        }
    }

    /// Maps a provider market key (`h2h`, `spreads`, `totals`) to the
    /// domain `MarketType`. Returns `nil` for an unrecognized key so
    /// unexpected provider markets are silently skipped rather than
    /// throwing.
    private static func marketType(for key: String) -> MarketType? {
        switch key {
        case "h2h": .moneyline
        case "spreads": .spread
        case "totals": .total
        default: nil
        }
    }

    /// Derives a stable `UUID` deterministically from a provider-supplied
    /// string identifier, so repeated fetches of the same provider entity
    /// always produce the same domain `id` (never `UUID()`). Hashes the
    /// *entire* seed with SHA-256 (CryptoKit) and takes the first 16 bytes
    /// of the digest to build the UUID via the `UUID(uuid:)` byte-tuple
    /// initializer — unlike truncating the seed itself to 16 bytes, this
    /// ensures distinct seeds that merely share a long common prefix (e.g.
    /// two market seeds differing only in their trailing team name) still
    /// hash to distinct ids.
    private static func deterministicUUID(from seed: String) -> UUID {
        let digest = SHA256.hash(data: Array(seed.utf8))
        let bytes = Array(digest.prefix(16))
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: tuple)
    }
}

/// Wire shape for one event from the provider's `/v4/sports/{sport}/odds`
/// endpoint. Field names match the provider's JSON keys (snake_case) since
/// this is a private DTO used only at the decoding boundary.
private struct EventDTO: Codable {
    let id: String
    let sport_title: String
    let commence_time: Date
    let home_team: String
    let away_team: String
    let bookmakers: [BookmakerDTO]
}

/// Wire shape for one bookmaker's offered markets within an `EventDTO`.
private struct BookmakerDTO: Codable {
    let key: String
    let markets: [MarketDTO]
}

/// Wire shape for one market (`h2h`, `spreads`, or `totals`) within a
/// `BookmakerDTO`.
private struct MarketDTO: Codable {
    let key: String
    let outcomes: [OutcomeDTO]
}

/// Wire shape for one priced outcome within a `MarketDTO`. `point` is
/// present for `spreads`/`totals` and absent for `h2h`.
private struct OutcomeDTO: Codable {
    let name: String
    let price: Double
    let point: Double?
}
