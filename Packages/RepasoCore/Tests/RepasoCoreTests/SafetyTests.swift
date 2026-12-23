import Testing
import Foundation
import SwiftData
@testable import RepasoCore

@MainActor
struct SchemaMigrationTests {
    /// The owner's iPhone opened its library once with a versioned schema (build of 2026-12-23); the plain
    /// schema must still open that store with its data.
    @Test func storeOpenedAsVersionedReopensPlain() throws {
        let url = try TestVideo.tempDir().appendingPathComponent("lib.store")
        do {
            let versioned = try ModelContainer(for: Schema(versionedSchema: LegacyV1.self),
                                               migrationPlan: LegacyPlan.self, configurations: ModelConfiguration(url: url))
            versioned.mainContext.insert(Folder(name: "Turns", sortIndex: 0))
            try versioned.mainContext.save()
        }
        let reopened = try RepasoSchema.makeContainer(at: url)
        TestContainers.retained.append(reopened)
        #expect(try reopened.mainContext.fetch(FetchDescriptor<Folder>()).map(\.name) == ["Turns"])
    }

    @Test func storeReopens() throws {
        let url = try TestVideo.tempDir().appendingPathComponent("lib.store")
        do {
            let first = try RepasoSchema.makeContainer(at: url)
            first.mainContext.insert(Folder(name: "Footwork", sortIndex: 0))
            try first.mainContext.save()
        }
        let second = try RepasoSchema.makeContainer(at: url)
        TestContainers.retained.append(second)
        #expect(try second.mainContext.fetchCount(FetchDescriptor<Folder>()) == 1)
    }

    @Test func corruptStoreThrowsInsteadOfCrashing() throws {
        let url = try TestVideo.tempDir().appendingPathComponent("lib.store")
        try Data("not a database".utf8).write(to: url)
        #expect(throws: (any Error).self) { _ = try RepasoSchema.makeContainer(at: url) }
        // The bad file is left alone for the user to export or retry.
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}

private enum LegacyV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { RepasoSchema.models }
}

private enum LegacyPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LegacyV1.self] }
    static var stages: [MigrationStage] { [] }
}

struct SafeSweepTests {
    @Test func freshOrphanSurvivesOldOneGoes() throws {
        let root = try TestVideo.tempDir()
        let store = VideoStore(directory: root)
        let fresh = root.appendingPathComponent("importing.mov")
        let old = root.appendingPathComponent("stale.mov")
        try Data([0]).write(to: fresh)
        try Data([0]).write(to: old)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: old.path)
        let removed = store.sweepOrphans(keeping: [], olderThan: 600)
        #expect(removed == ["stale.mov"])
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }
}
