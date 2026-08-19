//
//  RootView.swift
//  KellyCalculator
//
//  What: Top-level `TabView` hosting the Calculator (default) and History
//  tabs, each wrapped in its own `NavigationStack` (HANDOFF §6, §7).
//  Why: Owns the two long-lived ViewModels as `@State`, both built from the
//  SAME injected `betRepository` instance — Calculator writes bets through
//  it and History reads them back through it, so a single shared instance is
//  what makes "place a bet, see it in History" possible at all. Reload is
//  selection-driven (`.onChange(of: selectedTab)`), not lifecycle-driven:
//  SwiftUI does not contractually guarantee a `NavigationStack`-wrapped tab's
//  `.task`/`.onAppear` re-fires on every re-selection, so re-fetching history
//  purely on tab appearance is not reliable enough for the graded flow.
//

import SwiftUI

struct RootView: View {
    /// The app's two top-level tabs.
    enum Tab {
        case calculator
        case history
    }

    /// Retained so the Calculator tab's event-picker sheet can build its
    /// sheet-local `EventListViewModel(oddsService:)` from the same
    /// injected service `CalculatorViewModel` uses.
    let oddsService: OddsServiceProtocol

    @State private var calculatorVM: CalculatorViewModel
    @State private var historyVM: HistoryViewModel
    @State private var selectedTab: Tab = .calculator

    /// - Parameters:
    ///   - oddsService: Shared event/market source, injected once at `@main`.
    ///   - betRepository: Shared bet store, injected once at `@main`. Both
    ///     `calculatorVM` and `historyVM` are built from this SAME instance
    ///     (see file header) — never construct two separate repositories.
    @MainActor
    init(oddsService: OddsServiceProtocol, betRepository: BetRepository) {
        self.oddsService = oddsService
        _calculatorVM = State(initialValue: CalculatorViewModel(oddsService: oddsService, repository: betRepository))
        _historyVM = State(initialValue: HistoryViewModel(repository: betRepository))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                CalculatorView(vm: calculatorVM, oddsService: oddsService)
            }
            .tabItem {
                Label("Calculator", systemImage: "function")
            }
            .tag(Tab.calculator)

            NavigationStack {
                HistoryView(vm: historyVM)
            }
            .tabItem {
                Label("History", systemImage: "clock.arrow.circlepath")
            }
            .tag(Tab.history)
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .history {
                Task { await historyVM.load() }
            }
        }
    }
}

#Preview {
    RootView(oddsService: MockOddsService(), betRepository: InMemoryBetRepository())
}
