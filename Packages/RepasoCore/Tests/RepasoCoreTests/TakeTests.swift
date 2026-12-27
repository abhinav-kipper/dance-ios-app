import Foundation
import SwiftData
import Testing
@testable import RepasoCore

@MainActor
struct TakeTests {
    @Test func preTakeStoreOpens() throws {
        let dir = try TestVideo.tempDir()
        for suffix in ["", "-shm", "-wal"] {
            let src = try #require(Bundle.module.url(forResource: "pre-take.store\(suffix)", withExtension: nil, subdirectory: "Fixtures"))
            try FileManager.default.copyItem(at: src, to: dir.appendingPathComponent("lib.store\(suffix)"))
        }
        let container = try RepasoSchema.makeContainer(at: dir.appendingPathComponent("lib.store"))
        TestContainers.retained.append(container)
        let ctx = container.mainContext
        #expect(try ctx.fetchCount(FetchDescriptor<Folder>()) == 2)
        #expect(try ctx.fetchCount(FetchDescriptor<Clip>()) == 3)
        let clips = try ctx.fetch(FetchDescriptor<Clip>())
        #expect(clips.contains { $0.isFavorite })
        #expect(clips.contains { $0.note != nil })
        #expect(clips.allSatisfy { $0.takes.isEmpty })
        // Filing survives too: the nested folder still holds its clip, and the recording is filed.
        let nested = try #require(try ctx.fetch(FetchDescriptor<Folder>()).first { $0.parent != nil })
        #expect(nested.clips.map(\.name) == ["Hammerlock exit"])
        #expect(clips.allSatisfy { $0.isFiled })
        // Arrange's saved order and links (what broke when the schema was versioned) survive.
        let top = try #require(nested.parent)
        #expect(FolderContents.folderClips(in: top, sort: .manual, hideLearned: false).map(\.name)
                == ["Dip", "Wrap", "Hammerlock exit"])
        #expect(FolderContents.isLinked(try #require(nested.clips.first), in: top))
    }

    @Test func addAndDeleteTake() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let clip = try makeFiledClip(lib)
        let take = try lib.addTake(to: clip, fileName: "t1.mov", duration: 12, recordedSpeed: 0.5)
        #expect(clip.takes.map(\.id) == [take.id])
        #expect(take.recordedSpeed == 0.5)
        #expect(take.mirrorTake && take.mirrorTeacher, "the camera screen mirrors both sides by default")
        try lib.deleteTake(take)
        #expect(clip.takes.isEmpty)
        #expect(removed.files == ["t1.mov"])
    }

    /// Compare opens a take the way it was seen while recording: both sides mirrored, or neither.
    @Test func takeRemembersHowItWasSeen() throws {
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx)
        let clip = try makeFiledClip(lib)
        let plain = try lib.addTake(to: clip, fileName: "p.mov", duration: 5, recordedSpeed: 1, mirrored: false)
        #expect(!plain.mirrorTake && !plain.mirrorTeacher)
        let mirrored = try lib.addTake(to: clip, fileName: "m.mov", duration: 5, recordedSpeed: 1, mirrored: true)
        #expect(mirrored.mirrorTake && mirrored.mirrorTeacher)
    }

    @Test func deletingClipRemovesTakeFiles() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let clip = try makeFiledClip(lib)
        _ = try lib.addTake(to: clip, fileName: "a.mov", duration: 5, recordedSpeed: 1)
        _ = try lib.addTake(to: clip, fileName: "b.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteClip(clip)
        #expect(try ctx.fetchCount(FetchDescriptor<Take>()) == 0)
        #expect(Set(removed.files) == ["a.mov", "b.mov"])
    }

    /// Files go only once the deletion is saved, so a failed save never leaves a take without its video.
    @Test func takeFilesRemovedAfterSave() throws {
        let ctx = try makeContext()
        var unsavedAtCleanup: [Bool] = []
        let lib = LibraryService(context: ctx, takeCleanup: { _ in unsavedAtCleanup.append(ctx.hasChanges) })
        let clip = try makeFiledClip(lib)
        let take = try lib.addTake(to: clip, fileName: "a.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteTake(take)
        _ = try lib.addTake(to: clip, fileName: "b.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteClip(clip)
        #expect(unsavedAtCleanup == [false, false])
    }

    @Test func deletingFolderWithContentsRemovesTakeFiles() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let clip = try makeFiledClip(lib)
        _ = try lib.addTake(to: clip, fileName: "a.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteFolder(try #require(clip.folder), mode: .deleteContents)
        #expect(try ctx.fetchCount(FetchDescriptor<Take>()) == 0)
        #expect(removed.files == ["a.mov"])
    }

    @Test func deletingWholeClipRemovesItsTakeFiles() throws {
        let removed = Box()
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx, takeCleanup: { removed.files += $0 })
        let folder = try lib.createFolder(named: "Turns", in: nil)
        let rec = try lib.addRecording(fileName: "r.mov", duration: 60, recordedAt: nil, photosAssetID: nil)
        let whole = try lib.addWholeClip(to: rec, name: "Class", instructors: [])
        try lib.finish(rec, folders: [whole.id: folder])
        _ = try lib.addTake(to: whole, fileName: "w.mov", duration: 5, recordedSpeed: 1)
        try lib.deleteWholeClip(whole, siblingsMovedTo: [])
        #expect(try ctx.fetchCount(FetchDescriptor<Take>()) == 0)
        #expect(removed.files == ["w.mov"])
    }

    /// Trimming the clip's start moves where the clip begins, not the moment you were dancing to.
    @Test(arguments: [1.0, 0.5])
    func trimmingTheStartKeepsTakesInSync(speed: Double) throws {
        let lib = LibraryService(context: try makeContext())
        let clip = try makeFiledClip(lib)   // 10–20
        let take = try lib.addTake(to: clip, fileName: "t.mov", duration: 20, recordedSpeed: speed)
        func moment(_ takeTime: Double) -> Double { TakeTimeline(take, of: clip).clipTime(atTakeTime: takeTime) }
        let before = moment(8)
        try lib.updateRange(clip, start: 12, end: 20)
        #expect(moment(8) == before, "trimmed shorter")
        try lib.updateRange(clip, start: 7, end: 19)
        #expect(moment(8) == before, "and made longer")
        #expect(moment(0) == 10, "the take still begins where it was recorded")
        try lib.updateRange(clip, start: 10, end: 20)
        #expect(take.clipOffset == 0, "back to where it was")
    }

    @Test func trimmingPastTheEdgeUsesTheRealStart() throws {
        let lib = LibraryService(context: try makeContext())
        let clip = try makeFiledClip(lib)
        let take = try lib.addTake(to: clip, fileName: "t.mov", duration: 10, recordedSpeed: 1)
        try lib.updateRange(clip, start: -5, end: 20)
        #expect(clip.start == 0 && take.clipOffset == -10)
    }

    @Test func setTakeMirrorsRemembersBothSides() throws {
        let lib = LibraryService(context: try makeContext())
        let take = try lib.addTake(to: try makeFiledClip(lib), fileName: "t.mov", duration: 5, recordedSpeed: 1)
        try lib.setTakeMirrors(take, take: false, teacher: true)
        #expect(!take.mirrorTake && take.mirrorTeacher)
    }

    @Test func takesListNewestFirst() throws {
        let lib = LibraryService(context: try makeContext())
        let clip = try makeFiledClip(lib)
        let a = try lib.addTake(to: clip, fileName: "a.mov", duration: 5, recordedSpeed: 1)
        let b = try lib.addTake(to: clip, fileName: "b.mov", duration: 5, recordedSpeed: 1)
        a.createdAt = .now.addingTimeInterval(-60)
        #expect(clip.takesNewestFirst.map(\.id) == [b.id, a.id])
    }
}

final class Box { var files: [String] = [] }

@MainActor
func makeFiledClip(_ lib: LibraryService) throws -> Clip {
    let folder = try lib.createFolder(named: "Turns", in: nil)
    let rec = try lib.addRecording(fileName: "r.mov", duration: 60, recordedAt: nil, photosAssetID: nil)
    let clip = try lib.addClip(to: rec, name: "Wrap", instructors: [], start: 10, end: 20)
    try lib.finish(rec, folders: [clip.id: folder])
    return clip
}
