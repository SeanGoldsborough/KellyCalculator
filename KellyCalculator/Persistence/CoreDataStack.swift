//
//  CoreDataStack.swift
//  KellyCalculator
//
//  What: Owns the app's single Core Data stack — the compiled object model,
//  the persistent container, and context factories for readers/writers.
//  Why: `CoreDataStack.shared` is the one singleton this codebase permits
//  (CLAUDE.md / HANDOFF §13): the SQLite store backing the app is
//  process-wide — only one `NSPersistentContainer` may own it — so a shared
//  instance is the correct shape here, not a workaround. The composition
//  root reads `CoreDataStack.shared.viewContext` exactly once at `@main` and
//  passes it into `CoreDataBetRepository(context:)`; every other type in the
//  app is constructor-injected.
//
//  `CoreDataStack.model` is loaded exactly once and reused by every
//  `NSPersistentContainer` this process builds — including the in-memory
//  container `CoreDataBetRepositoryTests` builds for its test host — so
//  Core Data never registers two distinct `NSEntityDescription`s for
//  `BetEntity`. Passing two separately-loaded models around (even if
//  byte-identical on disk) is exactly what triggers Core Data's "Multiple
//  NSEntityDescriptions claim the NSManagedObject subclass" crash/warning;
//  see https://developer.apple.com/documentation/coredata/nspersistentcontainer.
//

import CoreData
import os

/// Owns the app's single Core Data stack.
///
/// `@unchecked Sendable`: this class is only ever mutated during `init`
/// (all stored properties are `let`, assigned once); after that every
/// property is read-only. `NSPersistentContainer.viewContext` and
/// `.newBackgroundContext()` are themselves safe to call from any thread by
/// Apple's own design (the container just vends contexts; it does not do
/// unsynchronized mutable work outside that). There is no other mutable
/// state for the compiler to miss a race on.
final class CoreDataStack: @unchecked Sendable {
    private static let logger = Logger(subsystem: "com.kellycalculator.app", category: "CoreDataStack")

    /// The app's process-wide Core Data stack. See file header for why this
    /// is the one singleton the codebase permits.
    static let shared = CoreDataStack()

    /// The compiled object model, loaded exactly once from
    /// `KellyCalculator.momd` in the main bundle. `nonisolated(unsafe)`:
    /// the value is computed once at first access and never mutated after
    /// — `NSManagedObjectModel` itself is not `Sendable`-audited by the SDK,
    /// but an effectively-immutable, already-fully-initialized model is
    /// safe to hand to any context/container regardless of isolation
    /// domain. Every container this app builds (including the test
    /// target's in-memory container) MUST reuse this exact instance rather
    /// than loading its own copy — see file header.
    nonisolated(unsafe) static let model: NSManagedObjectModel = {
        guard
            let url = Bundle.main.url(forResource: "KellyCalculator", withExtension: "momd"),
            let model = NSManagedObjectModel(contentsOf: url)
        else {
            // The compiled model ships inside the app bundle; its absence
            // is a packaging error, not a condition callers can recover
            // from at runtime. Matches Apple's own Core Data template.
            fatalError("KellyCalculator.momd not found in the main bundle.")
        }
        return model
    }()

    private let container: NSPersistentContainer

    /// Builds and synchronously loads the persistent container. Private —
    /// use `CoreDataStack.shared`.
    private init() {
        let container = NSPersistentContainer(name: "KellyCalculator", managedObjectModel: Self.model)
        if let description = container.persistentStoreDescriptions.first {
            description.shouldMigrateStoreAutomatically = true
            description.shouldInferMappingModelAutomatically = true
        }
        container.loadPersistentStores { storeDescription, error in
            if let error {
                Self.logger.fault("Failed to load persistent store \(storeDescription.url?.lastPathComponent ?? "?", privacy: .public): \(error, privacy: .public)")
                // Store loading failure at launch (disk corruption, out of
                // space, migration failure) is unrecoverable — matches
                // Apple's own Core Data template.
                fatalError("Failed to load persistent store: \(error)")
            }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
        self.container = container
    }

    /// The main-queue context for UI reads. Automatically merges changes
    /// saved by background write contexts — required, otherwise views can
    /// read stale data after a background write completes.
    var viewContext: NSManagedObjectContext {
        container.viewContext
    }

    /// Creates a new private-queue background context sharing this stack's
    /// persistent store coordinator, for writers.
    func newBackgroundContext() -> NSManagedObjectContext {
        container.newBackgroundContext()
    }
}
