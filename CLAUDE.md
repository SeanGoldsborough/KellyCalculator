# KellyCalculator — Agent Working Agreement

Native iOS Kelly Criterion bet-sizing calculator. Interview project. See
`HANDOFF.md` (in the author's Downloads, the canonical spec) for full context:
architecture (§5), directory layout (§6), data model (§8), testing (§9),
decisions log (§10), agent rules (§13).

## Toolchain (this machine — differs from HANDOFF §4/§11)

- **Xcode 26.0.1**, **Swift 6.2 toolchain**, iOS 26 SDK.
- **No iPhone 15 simulator exists.** Build and test on **iPhone 17**.
- **Deployment target stays iOS 17.0.**
- Project uses **objectVersion 77** with **file-system synchronized groups**
  (`PBXFileSystemSynchronizedRootGroup`). Files dropped into `KellyCalculator/`,
  `KellyCalculatorTests/`, or `KellyCalculatorUITests/` are auto-compiled into
  the matching target — **do NOT edit `project.pbxproj` to add files.**

## Build & test commands (use these exactly)

```
# Build
xcodebuild -project KellyCalculator.xcodeproj -scheme KellyCalculator \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# Test (runs both KellyCalculatorTests and KellyCalculatorUITests)
xcodebuild -project KellyCalculator.xcodeproj -scheme KellyCalculator \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Cloning the repo and hitting Run in Xcode must Just Work — no API keys, no env
vars, no setup scripts, no dependency resolution.

## Conventions

- **Swift 6 strict concurrency** (`SWIFT_VERSION = 6.0`, complete checking). All
  new code must compile warning-clean under it.
- **SwiftUI + MVVM.** Views are dumb and bind to ViewModels. ViewModels are
  `@Observable` (Observation framework, not `ObservableObject`/Combine) and
  `@MainActor`-isolated. ViewModels never import SwiftUI.
- **async/await** for all networking and Core Data batch work. No explicit
  Combine except what SwiftUI uses internally.
- **Constructor injection** everywhere. Composition happens at `@main`. No
  singletons except `CoreDataStack.shared` (justify in a comment).
- **Protocol-first services** (`OddsServiceProtocol`, `BetRepository`) with
  concrete + mock/in-memory impls.
- **Pure domain math** lives in the `KellyCalculator` enum namespace — no state,
  no dependencies, trivially unit-testable.
- **`BetEntity` is Core Data codegen "Class Definition"** — Xcode generates the
  class. Do NOT hand-write a `BetEntity` class or you get duplicate symbols.

## House rules (HANDOFF §13.2)

- Every new file gets a top-of-file doc comment (what it does and why).
- Every non-trivial function gets a doc comment (params, return, behavior).
- **No force-unwraps (`!`) outside tests.** Use `guard` / `if let`.
- **No `TODO` / `FIXME`.** Implement it or write a described ticket comment.
- **No `print()`.** Use `os.Logger` with a proper subsystem.
- **Test before commit.** Behavior changes require covering tests; a failing
  test blocks the commit.

## Out of scope (do NOT build)

- No third-party dependencies (no CocoaPods / Carthage / SPM packages /
  xcodegen / tuist). Apple frameworks only.
- No cloud sync / CloudKit, no user accounts or sign-in.
- No real-money integration or live sportsbook API auth (mock odds only).
- No analytics SDKs, no push notifications, no WidgetKit / App Intents.

## Approval gate

Every agent contribution requires the author's explicit human review before
merge. No auto-commits, no auto-push.
