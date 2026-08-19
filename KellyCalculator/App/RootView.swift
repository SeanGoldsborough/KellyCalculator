//
//  RootView.swift
//  KellyCalculator
//
//  What: Top-level view. Will become a `TabView` hosting the Calculator and
//  History tabs (HANDOFF §6, §7).
//  Why: Track 0 ships a trivial placeholder so the app target compiles and
//  launches. The UI track replaces the body with the real tab topology.
//

import SwiftUI

struct RootView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "function")
                .font(.largeTitle)
            Text("Kelly Calculator")
                .font(.title2.weight(.semibold))
            Text("Scaffold ready.")
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    RootView()
}
