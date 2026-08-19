//
//  EventListView.swift
//  KellyCalculator
//
//  What: The event-picker sheet presented from `CalculatorView` (HANDOFF
//  §7.1 step 1) — lists upcoming events grouped by league via
//  `EventListViewModel.groupedEvents`. Selecting a row hands the chosen
//  `SportEvent` back to the caller via `onSelect`.
//  Why: Owns a sheet-local `EventListViewModel`, built from the SAME
//  `oddsService` instance `CalculatorViewModel` uses (both trace back to the
//  one `MockOddsService` composed at `@main`) — a fresh VM per presentation
//  keeps this screen stateless between sheet appearances, per the architect
//  spec (see `HANDOFF.local.md`).
//

import SwiftUI

/// Event-picker sheet: loads and displays upcoming events grouped by league.
struct EventListView: View {
    @State private var vm: EventListViewModel
    /// Invoked with the chosen event when the user taps a row. The caller
    /// (`CalculatorView`) is responsible for dismissing the sheet.
    let onSelect: (SportEvent) -> Void

    /// - Parameters:
    ///   - oddsService: Source of upcoming events for this sheet's
    ///     sheet-local `EventListViewModel`.
    ///   - onSelect: Called with the tapped event.
    @MainActor
    init(oddsService: OddsServiceProtocol, onSelect: @escaping (SportEvent) -> Void) {
        _vm = State(initialValue: EventListViewModel(oddsService: oddsService))
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Choose an Event")
                .navigationBarTitleDisplayMode(.inline)
                .task { await vm.load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.groupedEvents.isEmpty {
            ProgressView()
        } else if let errorMessage = vm.errorMessage {
            ContentUnavailableView(
                "Couldn't load events",
                systemImage: "wifi.slash",
                description: Text(errorMessage)
            )
        } else if vm.groupedEvents.isEmpty {
            ContentUnavailableView(
                "No upcoming events",
                systemImage: "calendar"
            )
        } else {
            List {
                ForEach(vm.groupedEvents) { group in
                    Section(group.league) {
                        ForEach(group.events) { event in
                            Button {
                                onSelect(event)
                            } label: {
                                eventRow(event)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("eventRow_\(event.title)")
                        }
                    }
                }
            }
        }
    }

    /// Row content for a single event: matchup title plus league caption.
    private func eventRow(_ event: SportEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(event.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(event.league)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    EventListView(oddsService: MockOddsService()) { _ in }
}
