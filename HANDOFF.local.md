# HANDOFF.local — KellyCalculator (do not commit)

## 2026-08-19 — Track 0 (setup & scaffold) — iOS architect

**Delivered:** Buildable 3-target Xcode project (app + unit + UI tests), Core
Data model with `BetEntity`, root CLAUDE.md, .gitignore, README. One commit
`chore: project scaffold`. Build + test both green on iPhone 17. NOT pushed.

**Key decisions / deviations (interview talking points):**
- objectVersion 77 + `PBXFileSystemSynchronizedRootGroup` (three synced roots,
  one per target). Sources build phases are empty; the synced group feeds them.
  This is what lets parallel tracks add files without touching project.pbxproj.
  Verified with a throwaway `_SyncProbe.swift` that compiled into the target via
  the group alone, then removed.
- iPhone 17 sim (no iPhone 15 on Xcode 26). Deployment target held at iOS 17.0.
- `SWIFT_VERSION = 6.0` — Swift 6 strict concurrency complete-checking on.
- `BetEntity` codegen = "Class Definition" (Xcode generates the class).
  **Rejected** hand-writing the NSManagedObject subclass — would duplicate
  symbols against the generated one. Persistence track must map struct<->entity
  only, never declare `class BetEntity`.
- `GENERATE_INFOPLIST_FILE = YES` — no hand-authored Info.plist; portrait-lock
  set via INFOPLIST_KEY build settings.

**Rejected alternatives:** xcodegen/tuist (banned — must be clone-and-Run with
Apple tooling only); old-style PBXGroup file lists (would force pbxproj edits on
every file add, causing merge conflicts across parallel tracks).

**Deferred to downstream:** all domain/persistence/service/VM/UI logic. Empty
source subfolders (Models/, Domain/, Services/, ViewModels/, Views/, Utilities/)
are not git-tracked (empty) but the synced group picks up files on drop.
