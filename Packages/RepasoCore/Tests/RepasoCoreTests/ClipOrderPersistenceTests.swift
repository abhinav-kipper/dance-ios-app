import Testing
import Foundation
import SwiftData
@testable import RepasoCore

/// Guards Arrange's saved clip order: the demo library's Turns folder, reordered, read back through a fresh context.
/// (The UI test for this broke when the schema was versioned; at the core level the order held either way.)
@MainActor
struct ClipOrderPersistenceTests {
    @Test func reorderSurvivesFreshContext() throws {
        let container = try RepasoSchema.makeContainer(inMemory: true)
        TestContainers.retained.append(container)
        let ctx = container.mainContext
        let lib = LibraryService(context: ctx)
        let turns = try lib.createFolder(named: "Turns", in: nil)
        let thursday = try lib.addRecording(fileName: "t.mov", duration: 60, recordedAt: nil, photosAssetID: nil)
        let whole = try lib.addWholeClip(to: thursday, name: "Thursday class", instructors: [])
        let c1 = try lib.addClip(to: thursday, name: "Double turn prep", instructors: [], start: 18, end: 24)
        let c2 = try lib.addClip(to: thursday, name: "Wrap and unwrap", instructors: [], start: 30, end: 41)
        try lib.finish(thursday, folders: [whole.id: turns, c1.id: turns, c2.id: turns])

        let before = FolderContents.folderClips(in: turns, sort: .manual, hideLearned: false).map(\.name)
        let reordered = [c2] + FolderContents.folderClips(in: turns, sort: .manual, hideLearned: false).filter { $0.id != c2.id }
        try lib.setClipOrder(reordered, in: turns)
        #expect(FolderContents.folderClips(in: turns, sort: .manual, hideLearned: false).first?.name == "Wrap and unwrap")

        let fresh = ModelContext(container)
        let id = turns.id
        let reloaded = try #require(try fresh.fetch(FetchDescriptor<Folder>(predicate: #Predicate { $0.id == id })).first)
        let after = FolderContents.folderClips(in: reloaded, sort: .manual, hideLearned: false).map(\.name)
        #expect(after.first == "Wrap and unwrap", "order kept after reload (was \(before), now \(after))")
    }
}
