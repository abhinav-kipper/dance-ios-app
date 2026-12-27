import Testing
import Foundation
import SwiftData
@testable import RepasoCore

struct HelperTests {
    let a = UUID(), b = UUID(), c = UUID()

    @Test func movingForwardLandsAfterTarget() {
        #expect(FolderOrder.moving(a, onto: c, in: [a, b, c]) == [b, c, a])
    }
    @Test func movingBackwardLandsBeforeTarget() {
        #expect(FolderOrder.moving(c, onto: a, in: [a, b, c]) == [c, a, b])
    }
    @Test func movingOntoItselfOrUnknownIsUnchanged() {
        #expect(FolderOrder.moving(a, onto: a, in: [a, b]) == [a, b])
        #expect(FolderOrder.moving(UUID(), onto: a, in: [a, b]) == [a, b])
    }
    /// Two columns, as on a folder screen.
    private let places = [CGRect(x: 20, y: 426, width: 175, height: 219), CGRect(x: 207, y: 426, width: 175, height: 219),
                          CGRect(x: 20, y: 657, width: 175, height: 219)]

    /// A slow drag from the third place up into the first: one swap when the finger gets there, and it stays.
    @Test func draggingOverAPlaceSwapsOnce() {
        var order = [a, b, c]
        var changes = 0
        for y in stride(from: 763.0, through: 535, by: -4) {
            let next = FolderOrder.moving(c, over: CGPoint(x: 107, y: y), places: places, in: order)
            if next != order { changes += 1 }
            order = next
        }
        #expect(order == [c, a, b])
        #expect(changes == 1)
    }
    @Test func draggingOnThroughAndBackFollowsTheFinger() {
        var order = [a, b, c]
        order = FolderOrder.moving(c, over: CGPoint(x: 107, y: 535), places: places, in: order)
        #expect(order == [c, a, b])
        order = FolderOrder.moving(c, over: CGPoint(x: 290, y: 535), places: places, in: order)
        #expect(order == [a, c, b])
        order = FolderOrder.moving(c, over: CGPoint(x: 107, y: 763), places: places, in: order)
        #expect(order == [a, b, c])
    }
    @Test func draggingBetweenPlacesOrToAnUnseenOneIsUnchanged() {
        #expect(FolderOrder.moving(c, over: CGPoint(x: 201, y: 535), places: places, in: [a, b, c]) == [a, b, c])
        let unseen = [CGRect.null, places[1], places[2]]   // the first card is scrolled off, so its place isn't known
        #expect(FolderOrder.moving(c, over: CGPoint(x: 107, y: 535), places: unseen, in: [a, b, c]) == [a, b, c])
        #expect(FolderOrder.moving(UUID(), over: CGPoint(x: 107, y: 535), places: places, in: [a, b, c]) == [a, b, c])
    }
    @Test func photosPromptText() {
        #expect(PhotosCleanupText.prompt(count: 3) == "Delete 3 videos from Photos?")
        #expect(PhotosCleanupText.prompt(count: 1) == "Delete this video from Photos?")
    }
    /// It says what would be left, for whichever videos Repaso kept in full.
    @Test func photosDetailSaysWhatRepasoKept() {
        #expect(PhotosCleanupText.detail(count: 1, clipsOnly: 0)
                == "It'll also leave iCloud Photos, so Repaso will have the only copy.")
        #expect(PhotosCleanupText.detail(count: 3, clipsOnly: 0)
                == "They'll also leave iCloud Photos, so Repaso will have the only copies.")
        #expect(PhotosCleanupText.detail(count: 1, clipsOnly: 1)
                == "Repaso only kept your clips. The full video will be gone, from iCloud Photos too.")
        #expect(PhotosCleanupText.detail(count: 3, clipsOnly: 3)
                == "Repaso only kept your clips. The full videos will be gone, from iCloud Photos too.")
        #expect(PhotosCleanupText.detail(count: 3, clipsOnly: 1)
                == "For 1 of them, Repaso only kept your clips. That full video will be gone, from iCloud Photos too.")
        #expect(PhotosCleanupText.detail(count: 3, clipsOnly: 2)
                == "For 2 of them, Repaso only kept your clips. Those full videos will be gone, from iCloud Photos too.")
    }
}

@MainActor
struct TagTests {
    @Test func instructorsSplitTrimAndDedupe() {
        #expect(TagText.instructors(from: "marco, Marco ,, Sara ") == ["marco", "Sara"])
    }
    @Test func lastTokenAndCompletion() {
        #expect(TagText.lastToken(of: "Marco, At") == "At")
        #expect(TagText.completing("Marco, At", with: "Ataca & Alemana") == "Marco, Ataca & Alemana, ")
        #expect(TagText.completing("", with: "Sara") == "Sara, ")
    }
    @Test func suggestionsRankByUseThenRecency() throws {
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx)
        let turns = try lib.createFolder(named: "Turns", in: nil)
        let c1 = try lib.filedClip("1", in: turns, instructors: ["Marco & Sara"])
        _ = try lib.filedClip("2", in: turns, instructors: ["Marco & Sara", "Studio team"])
        _ = try lib.filedClip("3", in: turns, instructors: ["Ataca & Alemana"])
        c1.addedAt = Date(timeIntervalSince1970: 0)
        let all = try ctx.fetch(FetchDescriptor<Clip>())
        #expect(TagSuggestions.instructors(for: "", in: all).first == "Marco & Sara")
        #expect(TagSuggestions.instructors(for: "", in: all).count == 3)
    }
    @Test func suggestionsPreferPrefixThenSubstringAndExclude() throws {
        let ctx = try makeContext()
        let lib = LibraryService(context: ctx)
        let c = try lib.filedClip(in: try lib.createFolder(named: "Turns", in: nil),
                                  instructors: ["Sara Lee", "Ataca & Alemana", "Alex"])
        #expect(TagSuggestions.instructors(for: "al", in: [c]) == ["Alex", "Ataca & Alemana"])
        #expect(TagSuggestions.instructors(for: "a", excluding: ["Alex"], in: [c], limit: 1) == ["Ataca & Alemana"])
        #expect(TagSuggestions.instructors(for: "alex", in: [c]).isEmpty)
        #expect(TagSuggestions.instructors(for: "ee", in: [c]) == ["Sara Lee"])
    }
}
