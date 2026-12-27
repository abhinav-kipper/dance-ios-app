import Foundation
import SwiftData

public enum RepasoSchema {
    /// Unversioned on purpose: wrapping these in a `VersionedSchema` (tried 2026-12-23) made the app lose clip
    /// order saved in Arrange, for a reason not yet found. SwiftData still migrates simple additions (new optional
    /// or defaulted fields) on its own; add a `VersionedSchema` + migration plan with the first change that needs one.
    /// `Take` (2026-12-24) was a purely additive change; `TakeTests.preTakeStoreOpens` proves a store made before it
    /// still opens with everything intact.
    public static let models: [any PersistentModel.Type] = [Folder.self, Recording.self, Clip.self, Take.self]
    /// A fresh file for the clips-only model; the old `default.store` is not migrated (see `removeLegacyStore`).
    static let storeName = "Repaso-v2.store"

    public static var storeURL: URL { URL.applicationSupportDirectory.appending(path: storeName) }

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            return try ModelContainer(for: Schema(models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        return try makeContainer(at: storeURL)
    }

    /// Opens the store at `url`. Throws rather than deleting anything when it can't (the app then shows a
    /// recovery screen).
    public static func makeContainer(at url: URL) throws -> ModelContainer {
        try ModelContainer(for: Schema(models), configurations: ModelConfiguration(url: url))
    }

    /// Deletes the store from before clips were the only kind of thing. Its video files stay: the launch clean-up won't
    /// delete videos a new library doesn't know (see `OrphanRule`).
    public static func removeLegacyStore() {
        let fm = FileManager.default
        for suffix in ["", "-shm", "-wal"] {
            try? fm.removeItem(at: URL.applicationSupportDirectory.appending(path: "default.store\(suffix)"))
        }
    }
}
