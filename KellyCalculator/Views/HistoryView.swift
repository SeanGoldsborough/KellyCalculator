//
//  HistoryView.swift
//  KellyCalculator
//
//  What: The History tab (HANDOFF §7.3) — summary stats header, list of
//  placed bets (newest first) with swipe-to-settle actions, and an empty
//  state. Binds to the long-lived `HistoryViewModel` owned by `RootView`.
//  Why: Dumb view over `HistoryViewModel` per HANDOFF §5.2. `.task { await
//  vm.load() }` here is belt-and-suspenders for first paint only — the
//  PRIMARY reload trigger is `RootView`'s `.onChange(of: selectedTab)`,
//  since `bets` is a plain snapshot (not `@FetchRequest`) that does not
//  auto-update when `CalculatorView` places a bet through the same
//  repository.
//

import SwiftUI

struct HistoryView: View {
    @Bindable var vm: HistoryViewModel

    init(vm: HistoryViewModel) {
        self.vm = vm
    }

    var body: some View {
        List {
            if vm.totalBets > 0 {
                Section("Summary") {
                    summaryStats
                }
            }

            if vm.bets.isEmpty {
                ContentUnavailableView(
                    "No bets recorded yet",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Head to Calculator to size your first bet.")
                )
            } else {
                Section("Bets") {
                    ForEach(vm.bets) { bet in
                        BetRow(bet: bet)
                            .accessibilityIdentifier("historyBetRow")
                            .swipeActions {
                                Button("Won") {
                                    Task { await vm.settle(betID: bet.id, to: .won) }
                                }
                                .tint(.green)
                                Button("Lost") {
                                    Task { await vm.settle(betID: bet.id, to: .lost) }
                                }
                                .tint(.red)
                                Button("Push") {
                                    Task { await vm.settle(betID: bet.id, to: .push) }
                                }
                                .tint(.gray)
                            }
                    }
                }
            }
        }
        .navigationTitle("History")
        .task { await vm.load() }
        .alert("Something went wrong", isPresented: errorAlertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
    }

    /// Header stats: total bets, win rate, ROI, calibration. Each renders
    /// "—" for `nil` (no data yet) rather than a misleading `0%`.
    private var summaryStats: some View {
        VStack(alignment: .leading, spacing: 6) {
            statRow("Total bets", "\(vm.totalBets)")
            statRow("Win rate", vm.winRate.map { NumberFormatting.percent($0) } ?? "—")
            statRow("ROI", vm.roi.map { NumberFormatting.signedPercent($0) } ?? "—")
            if let calibration = vm.calibration {
                statRow(
                    "Calibration (est / actual)",
                    "\(NumberFormatting.percent(calibration.estimated)) / \(NumberFormatting.percent(calibration.actual))"
                )
            } else {
                statRow("Calibration (est / actual)", "—")
            }
        }
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.semibold)
        }
        .font(.subheadline)
    }

    /// Bridges `vm.errorMessage: String?` to the `Binding<Bool>` `.alert`
    /// expects, clearing the underlying message when the alert is dismissed.
    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { vm.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    vm.errorMessage = nil
                }
            }
        )
    }
}

/// A single History row: event, selection, stake/odds, and a color-coded
/// result badge. `selection` is rendered as a plain `Text` so it is
/// queryable as static text by UI tests independent of the row's shared
/// `historyBetRow` accessibility identifier.
private struct BetRow: View {
    let bet: Bet

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(bet.event)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                Text(bet.selection)
                    .font(.headline)
                Spacer()
                resultBadge
            }
            HStack(spacing: 12) {
                Text(NumberFormatting.currency(bet.stake))
                Text(String(format: "@ %.2f", bet.decimalOdds))
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
        .padding(.vertical, 4)
    }

    private var resultBadge: some View {
        Text(bet.result.rawValue.capitalized)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(badgeColor.opacity(0.15), in: Capsule())
            .foregroundStyle(badgeColor)
    }

    private var badgeColor: Color {
        switch bet.result {
        case .pending: .orange
        case .won: .green
        case .lost: .red
        case .push: .gray
        }
    }
}

#Preview("Seeded") {
    let wonBet = Bet(
        id: UUID(),
        event: "Chiefs @ Eagles",
        selection: "Eagles ML",
        decimalOdds: 2.0,
        estimatedWinProbability: 0.6,
        stake: 50,
        placedAt: .now.addingTimeInterval(-3600),
        result: .won,
        settledAt: .now
    )
    let pendingBet = Bet(
        id: UUID(),
        event: "Lakers @ Celtics",
        selection: "Celtics ML",
        decimalOdds: 1.9,
        estimatedWinProbability: 0.55,
        stake: 30,
        placedAt: .now,
        result: .pending,
        settledAt: nil
    )
    return NavigationStack {
        HistoryView(vm: HistoryViewModel(repository: InMemoryBetRepository(seed: [wonBet, pendingBet])))
    }
}

#Preview("Empty") {
    NavigationStack {
        HistoryView(vm: HistoryViewModel(repository: InMemoryBetRepository()))
    }
}
