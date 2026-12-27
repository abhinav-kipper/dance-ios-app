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
        for url in [fresh, old, root.appendingPathComponent("class.mov")] { try Data([0]).write(to: url) }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: old.path)
        let removed = store.sweepOrphans(keeping: ["class.mov"], olderThan: 600)
        #expect(removed == ["stale.mov"])
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }

    /// A library that opened empty (reset, renamed or unreadable) says nothing about which videos are wanted.
    @Test func emptyLibraryDeletesNoVideos() throws {
        let store = VideoStore(directory: try TestVideo.tempDir())
        let names = ["a.mov", "b.mov", "c.mov"]
        for name in names { try Data([0]).write(to: store.url(for: name)) }
        #expect(store.sweepOrphans(keeping: [], olderThan: 0).isEmpty)
        #expect(names.allSatisfy { store.fileSize($0) != nil })
    }

    /// The same library a launch later, once a new video has been imported into it.
    @Test func nothingGoesWhenMoreWouldGoThanStay() throws {
        let store = VideoStore(directory: try TestVideo.tempDir())
        for name in ["new.mov", "old1.mov", "old2.mov"] { try Data([0]).write(to: store.url(for: name)) }
        #expect(store.sweepOrphans(keeping: ["new.mov"], olderThan: 0).isEmpty)
        #expect(store.sweepOrphans(keeping: ["new.mov", "gone1.mov", "gone2.mov"], olderThan: 0).isEmpty,
                "videos the library lists but that aren't here don't count as staying")
        #expect(store.sweepOrphans(keeping: ["new.mov", "old1.mov"], olderThan: 0) == ["old2.mov"])
    }

    @MainActor
    @Test func filesInUseCoversVideosTakesAndClips() throws {
        let lib = LibraryService(context: try makeContext())
        let clip = try makeFiledClip(lib)
        _ = try lib.addTake(to: clip, fileName: "take.mov", duration: 5, recordedSpeed: 1)
        _ = try lib.addRecording(fileName: "waiting.mov", duration: 60, recordedAt: nil, photosAssetID: nil)
        let inUse = try lib.filesInUse()
        #expect(inUse.videos == ["r.mov", "waiting.mov"], "a video waiting in Unsorted is in use too")
        #expect(inUse.takes == ["take.mov"])
        #expect(inUse.clipIDs == [clip.id])
    }
}
