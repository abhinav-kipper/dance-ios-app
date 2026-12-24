import Testing
@testable import RepasoCore

struct SeekChainTests {
    @Test func oneSeekAtATimeAndTheNewestWins() {
        var chain = SeekChain()
        #expect(chain.request(1, tolerance: 0) == .init(time: 1, tolerance: 0))
        #expect(chain.isSeeking)
        #expect(chain.request(2, tolerance: 0) == nil)   // the first is still on its way
        #expect(chain.request(3, tolerance: 0) == nil)
        #expect(chain.finished() == .init(time: 3, tolerance: 0))   // 2 is old news
        #expect(chain.finished() == nil)
        #expect(!chain.isSeeking)
    }

    @Test func aLooseSeekWithNothingAfterItNeedsSettling() {
        var chain = SeekChain()
        _ = chain.request(5, tolerance: 0.2)
        #expect(!chain.needsSettling)   // still on its way
        #expect(chain.finished() == nil)
        #expect(chain.needsSettling)
        #expect(chain.request(5, tolerance: 0) == .init(time: 5, tolerance: 0))
        #expect(!chain.needsSettling)
        #expect(chain.finished() == nil)
        #expect(!chain.needsSettling)   // exact now
    }

    @Test func noSettlingWhileTheFingerKeepsMoving() {
        var chain = SeekChain()
        _ = chain.request(5, tolerance: 0.2)
        _ = chain.request(6, tolerance: 0.2)
        #expect(chain.finished() == .init(time: 6, tolerance: 0.2))
        #expect(!chain.needsSettling)
        #expect(chain.finished() == nil)
        #expect(chain.needsSettling)
    }
}
