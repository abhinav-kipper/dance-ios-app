import Testing
@testable import RepasoCore

struct FrameShelfTests {
    @Test func givesTheNearestFrame() {
        var shelf = FrameShelf<String>()
        #expect(shelf.nearest(to: 3) == nil)
        shelf.insert("b", at: 10)
        shelf.insert("a", at: 2)
        shelf.insert("c", at: 20)
        #expect(shelf.nearest(to: -5)?.frame == "a")
        #expect(shelf.nearest(to: 5.9)?.frame == "a")
        #expect(shelf.nearest(to: 6.1)?.frame == "b")
        #expect(shelf.nearest(to: 99)?.frame == "c")
        #expect(shelf.nearest(to: 12)?.distance == 2)
    }

    @Test func aFrameAtTheSameTimeIsReplaced() {
        var shelf = FrameShelf<String>()
        shelf.insert("old", at: 4)
        shelf.insert("new", at: 4)
        #expect(shelf.count == 1)
        #expect(shelf.nearest(to: 4)?.frame == "new")
    }

    @Test func trimmingDropsTheFarthestButKeepsTheOverview() {
        var shelf = FrameShelf<Int>()
        for t in [0, 50, 100] { shelf.insert(t, at: Double(t), keep: true) }
        for t in 1...9 { shelf.insert(t, at: Double(t)) }
        shelf.trim(toLoose: 3, around: 9)
        #expect(shelf.count == 6)
        #expect(shelf.nearest(to: 100)?.frame == 100)
        #expect(shelf.nearest(to: 7)?.frame == 7)
        #expect(shelf.nearest(to: 5)?.frame == 7)   // 1–6 are gone; 7 is nearer than 0
    }
}
