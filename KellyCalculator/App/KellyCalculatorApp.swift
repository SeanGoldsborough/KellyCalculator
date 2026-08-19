//
//  KellyCalculatorApp.swift
//  KellyCalculator
//
//  What: The `@main` entry point for the app. Composes dependencies at the
//  root (constructor injection, no singletons except the Core Data stack) and
//  hands them to `RootView`.
//  Why: HANDOFF §5.4 mandates composition-at-entry-point DI — exactly ONE
//  `MockOddsService` and ONE `CoreDataBetRepository` (sharing
//  `CoreDataStack.shared.viewContext`) are built here and passed down, so
//  every ViewModel that touches bet data reads/writes through the same
//  repository instance (see `RootView`'s doc comment for why that matters).
//

import SwiftUI

@main
struct KellyCalculatorApp: App {
    let oddsService: OddsServiceProtocol
    let betRepository: BetRepository

    init() {
        let stack = CoreDataStack.shared
        self.oddsService = MockOddsService()
        self.betRepository = CoreDataBetRepository(context: stack.viewContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView(oddsService: oddsService, betRepository: betRepository)
        }
    }
}
