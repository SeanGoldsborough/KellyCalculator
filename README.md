# Kelly Calculator

Native iOS Kelly Criterion bet-sizing calculator (SwiftUI + MVVM + Core Data + async/await + Swift Charts). See `CLAUDE.md` for the agent working agreement and build/test commands.

## Build & test

```
xcodebuild -project KellyCalculator.xcodeproj -scheme KellyCalculator -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project KellyCalculator.xcodeproj -scheme KellyCalculator -destination 'platform=iOS Simulator,name=iPhone 17' test
```
