//
//  KellyCalculatorApp.swift
//  KellyCalculator
//
//  What: The `@main` entry point for the app. Composes dependencies at the
//  root (constructor injection, no singletons except the Core Data stack) and
//  hands them to `RootView`.
//  Why: HANDOFF §5.4 mandates composition-at-entry-point DI. Track 0 provides a
//  minimal-but-buildable shell; downstream tracks wire in real services.
//

import SwiftUI

@main
struct KellyCalculatorApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
