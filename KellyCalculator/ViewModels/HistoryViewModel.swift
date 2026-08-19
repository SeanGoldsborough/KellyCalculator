//
//  HistoryViewModel.swift
//  KellyCalculator
//
//  What: Loads placed bets for the History tab and derives the summary
//  header stats (total bets, win rate, ROI, calibration) described in
//  HANDOFF §7.3.
//  Why: The push (tie) result creates a real asymmetry in these stats —
//  centralizing the math here, with one deliberate rule per statistic,
//  keeps the View from having to reason about `BetResult` cases at all.
//

import Foundation
import Observation

/// ViewModel for the History tab.
@Observable
@MainActor
final class HistoryViewModel {

    private let repository: BetRepository

    /// Placed bets, as returned by the repository (already sorted
    /// `placedAt` descending — newest first). Empty until `load()`
    /// succeeds at least once.
    var bets: [Bet] = []
    /// `true` while a `load()` fetch is in flight.
    var isLoading = false
    /// Set when `load()` or `settle(betID:to:)` fails; cleared at the start
    /// of the next `load()` call.
    var errorMessage: String?

    /// - Parameter repository: Source of and sink for placed bets.
    init(repository: BetRepository) {
        self.repository = repository
    }

    // MARK: - Summary stats
    //
    // All three intentionally return `Double?` (or `Int` for a plain count)
    // rather than defaulting to `0` — `nil` means "no data for this stat
    // yet" and the View renders it as "—", which is a different message
    // than "0%".

    /// Total number of placed bets, of any result.
    var totalBets: Int { bets.count }

    /// Bets that have been settled — any result other than `.pending`.
    private var settled: [Bet] { bets.filter { $0.result != .pending } }

    /// Settled bets with a decisive outcome — `.won` or `.lost`, excluding
    /// `.push`. This is the denominator for `winRate` and `calibration`,
    /// deliberately narrower than `settled` (see the push-asymmetry note
    /// below).
    private var decisive: [Bet] { bets.filter { $0.result == .won || $0.result == .lost } }

    /// Fraction of decisive bets that were won. `nil` if no bet has a
    /// decisive result yet.
    ///
    /// PUSH ASYMMETRY (intentional — do not "fix"): a push is a tie, not a
    /// win or a loss, so it is EXCLUDED from both the numerator and
    /// denominator here. It IS included in `roi`'s denominator (a push
    /// still returns the stake, so it's a real trade with a real $0
    /// outcome). Pending bets are excluded from both.
    var winRate: Double? {
        guard !decisive.isEmpty else { return nil }
        let wins = decisive.filter { $0.result == .won }.count
        return Double(wins) / Double(decisive.count)
    }

    /// Return on investment over all settled bets (`.won`, `.lost`, and
    /// `.push`): total profit/loss divided by total staked. `nil` if there
    /// are no settled bets or the total staked is `0`.
    ///
    /// Pushes ARE included here (see the push-asymmetry note on `winRate`):
    /// a push contributes its stake to the denominator and `0` to the
    /// numerator, correctly diluting ROI toward zero rather than being
    /// dropped as if it never happened.
    var roi: Double? {
        let stakeSum = settled.reduce(0) { $0 + $1.stake }
        guard !settled.isEmpty, stakeSum != 0 else { return nil }
        let profitSum = settled.reduce(0) { $0 + $1.profitLoss }
        return profitSum / stakeSum
    }

    /// Average estimated win probability vs. actual win rate, both computed
    /// over the SAME decisive (`.won`/`.lost`) set as `winRate` — pushes and
    /// pending bets excluded from both sides for a fair comparison. `nil` if
    /// there is no decisive bet yet.
    var calibration: (estimated: Double, actual: Double)? {
        guard !decisive.isEmpty else { return nil }
        let estimatedSum = decisive.reduce(0) { $0 + $1.estimatedWinProbability }
        let estimated = estimatedSum / Double(decisive.count)
        // `decisive` is non-empty here, so `winRate` cannot be `nil`;
        // recomputed directly rather than force-unwrapping `winRate`.
        let wins = decisive.filter { $0.result == .won }.count
        let actual = Double(wins) / Double(decisive.count)
        return (estimated: estimated, actual: actual)
    }

    // MARK: - Methods

    /// Fetches all bets from the repository.
    ///
    /// Never throws: on failure, `bets` is left as-is (not cleared) and
    /// `errorMessage` is set, so a transient fetch failure doesn't blank
    /// out a screen that already had data on it.
    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            bets = try await repository.fetchAll()
        } catch {
            errorMessage = "Couldn't load bet history: \(error.localizedDescription)"
        }
    }

    /// Settles the bet with `betID` to `result` (e.g. from a History row's
    /// swipe action), then reloads `bets` so the list and summary stats
    /// reflect the change.
    ///
    /// - Parameters:
    ///   - betID: The `Bet.id` to update.
    ///   - result: The new settlement result.
    ///
    /// Never throws: on failure, `bets` is left unchanged and
    /// `errorMessage` is set.
    func settle(betID: UUID, to result: BetResult) async {
        do {
            try await repository.updateResult(id: betID, to: result)
            await load()
        } catch {
            errorMessage = "Couldn't update bet: \(error.localizedDescription)"
        }
    }
}
