//
//  CalculatorViewModel.swift
//  KellyCalculator
//
//  What: Drives the Calculator tab — event/market selection, win-probability
//  and Kelly-multiplier inputs, and the derived stake/edge/EV outputs. Also
//  owns bankroll persistence (a UserDefaults preference, not a Core Data
//  domain entity per HANDOFF §7.1) and bet placement.
//  Why: Isolates all Kelly-sizing UI state and math wiring from SwiftUI so
//  it is unit-testable with `InMemoryBetRepository` + `MockOddsService` and
//  reusable if the UI layer changes.
//

import Foundation
import Observation

/// Fractional-Kelly risk-control multiplier offered to the user.
///
/// Raw values are the actual multiplier applied to the raw Kelly fraction
/// (see `KellyCalculator.fractionalKelly`). Default is `.quarter`, matching
/// practitioner norms (HANDOFF §10.6) — Full Kelly's variance is unsuitable
/// as a default.
enum KellyMultiplier: Double, CaseIterable, Identifiable, Sendable {
    case quarter = 0.25
    case half = 0.5
    case full = 1.0

    var id: Double { rawValue }

    /// Human-readable label for segmented-control display.
    var label: String {
        switch self {
        case .quarter: "Quarter"
        case .half: "Half"
        case .full: "Full"
        }
    }
}

/// ViewModel for the Calculator tab.
///
/// All mutable state is `@MainActor`-isolated (via the class-level
/// `@MainActor` annotation) so SwiftUI reads/writes never race with the
/// `async` `placeBet()` call. Computed properties are intentionally NOT
/// cached — each access recomputes from the current stored state, trading
/// (cheap) redundant arithmetic for trivial reasoning about staleness.
@Observable
@MainActor
final class CalculatorViewModel {

    /// UserDefaults key bankroll is persisted under. Changing this string is
    /// a breaking change for any user with a saved bankroll.
    private static let bankrollDefaultsKey = "com.kellycalculator.bankroll"

    /// Fallback bankroll when nothing has been saved yet.
    private static let defaultBankroll: Double = 1000.0

    private let oddsService: OddsServiceProtocol
    private let repository: BetRepository
    private let defaults: UserDefaults

    // MARK: - Stored state (sources of truth)

    /// The event the user picked from the event list, if any.
    var selectedEvent: SportEvent?
    /// The market within `selectedEvent` the user picked, if any.
    var selectedMarket: Market?

    /// The user's bankroll in dollars. Persisted to `defaults` on every
    /// change.
    var bankroll: Double {
        didSet {
            defaults.set(bankroll, forKey: Self.bankrollDefaultsKey)
        }
    }

    /// The user's estimated win probability for `selectedMarket`, `0...1`.
    var winProbability: Double = 0.5
    /// The fractional-Kelly risk-control multiplier applied to the raw
    /// Kelly fraction. Defaults to `.quarter`.
    var multiplier: KellyMultiplier = .quarter
    /// Set when `placeBet()` fails; cleared on the next successful call.
    var errorMessage: String?
    /// The `id` of the most recently successfully placed bet — a success
    /// signal the View layer can use to drive a toast/confirmation without
    /// this ViewModel importing SwiftUI.
    var lastPlacedBetID: UUID?

    /// - Parameters:
    ///   - oddsService: Injected per the ViewModel construction contract.
    ///     Currently UNUSED by this ViewModel: `availableMarkets` is derived
    ///     synchronously from `selectedEvent.markets` (already fetched by
    ///     `EventListViewModel`), so there is no async market refresh here.
    ///     Flagged rather than silently dropped — either accept this as a
    ///     dead seam kept for DI symmetry, or wire a `fetchMarkets` refresh
    ///     in a future pass.
    ///   - repository: Where `placeBet()` persists the placed `Bet`.
    ///   - defaults: Where `bankroll` is persisted. Defaults to `.standard`;
    ///     tests inject an isolated suite.
    init(oddsService: OddsServiceProtocol, repository: BetRepository, defaults: UserDefaults = .standard) {
        self.oddsService = oddsService
        self.repository = repository
        self.defaults = defaults
        // Establishing a stored property's initial value in `init` does not
        // invoke `didSet` (Swift only calls property observers on
        // *subsequent* assignments), so this does not redundantly
        // re-persist the value it just loaded.
        self.bankroll = Self.loadBankroll(from: defaults)
    }

    /// Loads the persisted bankroll, distinguishing "never saved" from
    /// "saved as 0" by checking `object(forKey:)` rather than
    /// `double(forKey:)` (which returns `0` for both an unset key and a
    /// saved `0`).
    private static func loadBankroll(from defaults: UserDefaults) -> Double {
        (defaults.object(forKey: bankrollDefaultsKey) as? Double) ?? defaultBankroll
    }

    // MARK: - Computed (derived every access, never cached)

    /// Markets offered for `selectedEvent`, or empty if no event is selected.
    var availableMarkets: [Market] {
        selectedEvent?.markets ?? []
    }

    /// Decimal odds of `selectedMarket`, if any.
    var decimalOdds: Double? {
        selectedMarket?.decimalOdds
    }

    /// The market-implied win probability for `selectedMarket`, if any.
    var impliedProbability: Double? {
        selectedMarket.map { KellyCalculator.impliedProbability(decimalOdds: $0.decimalOdds) }
    }

    /// The user's edge over the market: `winProbability - impliedProbability`.
    /// Signed — positive means the user believes they have an advantage.
    var edge: Double? {
        impliedProbability.map { winProbability - $0 }
    }

    /// The raw Kelly fraction scaled by `multiplier`, UNCLAMPED (may be
    /// negative on negative edge). `nil` when no market is selected.
    var scaledFraction: Double? {
        decimalOdds.map {
            KellyCalculator.fractionalKelly(probability: winProbability, decimalOdds: $0, multiplier: multiplier.rawValue)
        }
    }

    /// The non-negative stake fraction actually recommended: the
    /// multiplier-scaled Kelly fraction, floored at zero.
    ///
    /// Deliberately NOT `KellyCalculator.recommendedFraction` — that
    /// function ignores `multiplier` entirely, so using it here would
    /// silently ship full-Kelly-sized stakes even when the user has chosen
    /// Quarter Kelly.
    var stakeFraction: Double {
        max(0, scaledFraction ?? 0)
    }

    /// The dollar amount recommended to stake: `bankroll * stakeFraction`.
    var recommendedStake: Double {
        bankroll * stakeFraction
    }

    /// `stakeFraction` expressed as the "fraction of bankroll" the Result
    /// card displays. Identical to `stakeFraction` — kept as a distinct
    /// name so the View's intent at the call site is self-documenting.
    var fractionOfBankrollPercent: Double {
        stakeFraction
    }

    /// Expected profit per dollar staked at `winProbability` and the
    /// selected market's odds. Shown as a per-dollar RATE (not
    /// `recommendedStake * rate` dollars) — a dollar figure would collapse
    /// to `0` at `noEdge`, hiding the negative edge exactly when the user
    /// most needs to see it.
    var expectedValuePerDollar: Double? {
        decimalOdds.map { KellyCalculator.expectedValue(probability: winProbability, decimalOdds: $0) }
    }

    /// `true` when there is no positive, multiplier-scaled edge to bet —
    /// either no market is selected, or the scaled Kelly fraction is
    /// `<= 0`. Drives the "No edge — do not bet" card state (HANDOFF §7.1).
    var noEdge: Bool {
        (scaledFraction ?? 0) <= 0
    }

    /// `true` when the "Place Bet" button should be enabled: an event and
    /// market are selected, the bankroll is positive, and there is a
    /// positive edge to bet.
    var canPlaceBet: Bool {
        selectedEvent != nil && selectedMarket != nil && bankroll > 0 && !noEdge
    }

    // MARK: - Methods

    /// Selects `event` and resets `selectedMarket` to that event's first
    /// market (or `nil` if it has none) — a stale market from the
    /// previously selected event must never carry over.
    ///
    /// - Parameter event: The newly selected event.
    func selectEvent(_ event: SportEvent) {
        selectedEvent = event
        selectedMarket = event.markets.first
    }

    /// Places a bet at the current recommended stake, if `canPlaceBet`.
    ///
    /// Builds the `Bet` on the main actor BEFORE the `await`, so its fields
    /// (`stake`, `estimatedWinProbability`, etc.) capture the exact values
    /// shown to the user at the moment they tapped "Place Bet" — not
    /// whatever the state happens to be when `repository.save` resumes.
    /// `settledAt` is always `nil` and `result` is always `.pending`: this
    /// ViewModel never settles a bet (that's
    /// `HistoryViewModel.settle(betID:to:)`).
    ///
    /// Never throws: persistence failures are surfaced via `errorMessage`
    /// instead, so a failed save cannot crash or propagate to a caller that
    /// isn't expecting to handle it.
    func placeBet() async {
        guard canPlaceBet, let event = selectedEvent, let market = selectedMarket else { return }

        let bet = Bet(
            id: UUID(),
            event: event.title,
            selection: market.name,
            decimalOdds: market.decimalOdds,
            estimatedWinProbability: winProbability,
            stake: recommendedStake,
            placedAt: Date(),
            result: .pending,
            settledAt: nil
        )

        do {
            try await repository.save(bet)
            lastPlacedBetID = bet.id
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't place bet: \(error.localizedDescription)"
        }
    }
}
