//
//  CalculatorView.swift
//  KellyCalculator
//
//  What: The Calculator tab (HANDOFF §7.1) — event picker, market picker,
//  bankroll input, win-probability slider, Kelly multiplier picker, result
//  card, "Place Bet", and "Show Simulation". Binds directly to the
//  long-lived `CalculatorViewModel` owned by `RootView`.
//  Why: Dumb view over `CalculatorViewModel` per HANDOFF §5.2 — no domain
//  math lives here. Visibility and gate order are spec-mandated (see the
//  inline comments below): the event-picker button and bankroll field are
//  always visible; everything else (market/slider/multiplier/result/place/
//  simulation) is hidden until an event is selected, and the result area
//  never shows "No edge" before an event is chosen.
//

import SwiftUI

struct CalculatorView: View {
    @Bindable var vm: CalculatorViewModel
    /// Retained only to build the sheet-local `EventListViewModel` inside
    /// `EventListView` — this view performs no odds fetching itself.
    let oddsService: OddsServiceProtocol

    @State private var showingEventPicker = false
    @State private var showingConfirmation = false

    init(vm: CalculatorViewModel, oddsService: OddsServiceProtocol) {
        self.vm = vm
        self.oddsService = oddsService
    }

    var body: some View {
        Form {
            eventPickerRow

            if vm.selectedEvent != nil {
                marketPickerRow
            }

            bankrollRow

            if vm.selectedEvent != nil {
                probabilityRow
                multiplierRow
            }

            resultRow

            if vm.selectedEvent != nil {
                placeBetRow
                simulationRow
            }
        }
        .navigationTitle("Calculator")
        .sheet(isPresented: $showingEventPicker) {
            EventListView(oddsService: oddsService) { event in
                vm.selectEvent(event)
                showingEventPicker = false
            }
        }
        .onChange(of: vm.lastPlacedBetID) { _, newValue in
            guard newValue != nil else { return }
            withAnimation {
                showingConfirmation = true
            }
            Task {
                try? await Task.sleep(for: .seconds(2))
                withAnimation {
                    showingConfirmation = false
                }
            }
        }
        .alert("Something went wrong", isPresented: errorAlertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.errorMessage ?? "")
        }
        .overlay(alignment: .bottom) {
            if showingConfirmation {
                confirmationToast
            }
        }
    }

    // MARK: - Rows (top-to-bottom per HANDOFF §7.1)

    /// 1. Event picker — opens `EventListView` as a sheet. Always visible.
    private var eventPickerRow: some View {
        Button {
            showingEventPicker = true
        } label: {
            HStack {
                Text("Event")
                    .foregroundStyle(.primary)
                Spacer()
                Text(vm.selectedEvent?.title ?? "Choose an event")
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("eventPickerButton")
    }

    /// 2. Market picker — hidden until an event is selected. `Market?`
    /// requires tagging each row with the Optional type, not the bare
    /// `Market`, or the selection binding silently never matches.
    private var marketPickerRow: some View {
        Picker("Market", selection: $vm.selectedMarket) {
            ForEach(vm.availableMarkets) { market in
                Text(market.name).tag(market as Market?)
            }
        }
        .accessibilityIdentifier("marketPicker")
    }

    /// 3. Bankroll input — always visible, even before an event is chosen.
    private var bankrollRow: some View {
        OddsInputField(value: $vm.bankroll, title: "Bankroll")
    }

    /// 4. Win-probability slider + implied probability + signed edge —
    /// hidden until an event is selected.
    private var probabilityRow: some View {
        ProbabilitySlider(
            probability: $vm.winProbability,
            impliedProbability: vm.impliedProbability,
            edge: vm.edge
        )
    }

    /// 5. Kelly multiplier segmented picker — hidden until an event is
    /// selected.
    private var multiplierRow: some View {
        Picker("Kelly Multiplier", selection: $vm.multiplier) {
            ForEach(KellyMultiplier.allCases) { multiplier in
                Text(multiplier.label).tag(multiplier)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("kellyMultiplierPicker")
    }

    /// 6. Result area. Gate order is mandatory: no event selected shows a
    /// friendly prompt (never "No edge" on a fresh launch); once an event is
    /// selected, `KellyResultCard` itself renders either the stake
    /// recommendation or the red "No edge" state based on `vm.noEdge`.
    @ViewBuilder
    private var resultRow: some View {
        if vm.selectedEvent == nil {
            emptyStatePrompt
        } else {
            KellyResultCard(
                recommendedStake: vm.recommendedStake,
                fractionOfBankroll: vm.fractionOfBankrollPercent,
                expectedValuePerDollar: vm.expectedValuePerDollar,
                noEdge: vm.noEdge
            )
        }
    }

    /// Friendly empty-state prompt shown before any event is selected.
    private var emptyStatePrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose an event to size your first bet.")
                .font(.headline)
            Text("The Kelly Criterion tells you what fraction of your bankroll to stake so it grows fastest over many bets, without risking ruin.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    /// 7. Place Bet — hidden until an event is selected; disabled whenever
    /// `canPlaceBet` is false (e.g. the default zero-edge selection).
    private var placeBetRow: some View {
        Button("Place Bet") {
            Task { await vm.placeBet() }
        }
        .disabled(!vm.canPlaceBet)
        .accessibilityIdentifier("placeBetButton")
    }

    /// 8. Show Simulation — hidden until a market (and therefore decimal
    /// odds) is selected; pushes `BankrollChartView` via `NavigationLink`.
    @ViewBuilder
    private var simulationRow: some View {
        if vm.selectedMarket != nil, let odds = vm.decimalOdds {
            NavigationLink {
                BankrollChartView(
                    startingBankroll: vm.bankroll,
                    betFraction: vm.fractionOfBankrollPercent,
                    probability: vm.winProbability,
                    decimalOdds: odds
                )
            } label: {
                Text("Show Simulation")
            }
            .accessibilityIdentifier("showSimulationButton")
        }
    }

    /// Transient success confirmation shown after a successful `placeBet()`.
    private var confirmationToast: some View {
        Text("Bet placed")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.thinMaterial, in: Capsule())
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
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

#Preview("Fresh") {
    NavigationStack {
        CalculatorView(
            vm: CalculatorViewModel(oddsService: MockOddsService(), repository: InMemoryBetRepository()),
            oddsService: MockOddsService()
        )
    }
}

#Preview("Event Selected") {
    let vm = CalculatorViewModel(oddsService: MockOddsService(), repository: InMemoryBetRepository())
    let event = SportEvent(
        id: UUID(),
        league: "NFL",
        homeTeam: "Eagles",
        awayTeam: "Chiefs",
        startTime: .now,
        markets: [Market(id: UUID(), name: "Eagles ML", type: .moneyline, decimalOdds: 2.0)]
    )
    vm.selectEvent(event)
    vm.winProbability = 0.7
    return NavigationStack {
        CalculatorView(vm: vm, oddsService: MockOddsService())
    }
}
