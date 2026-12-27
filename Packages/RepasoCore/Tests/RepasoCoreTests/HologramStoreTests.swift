import CoreGraphics
import Foundation
import Testing
@testable import RepasoCore

struct HologramStoreTests {
    private let outline = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.4, y: 0.2), CGPoint(x: 0.4, y: 0.8)]

    @Test func roundTrip() throws {
        let store = HologramStore(directory: try TestVideo.tempDir())
        let id = UUID()
        var h = Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline])
        h.scale = 1.3
        h.offset = CGPoint(x: 0.1, y: 0)
        h.showOnCamera = false
        try store.save(h, clipID: id)
        #expect(store.load(clipID: id, start: 30) == h)
    }

    @Test func startChangedForgets() throws {
        let store = HologramStore(directory: try TestVideo.tempDir())
        let id = UUID()
        try store.save(Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline]), clipID: id)
        #expect(store.load(clipID: id, start: 31) == nil)
        #expect(store.load(clipID: id, start: 30.005) != nil)
    }

    @Test func removeForgets() throws {
        let store = HologramStore(directory: try TestVideo.tempDir())
        let id = UUID()
        try store.save(Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline]), clipID: id)
        store.remove(clipID: id)
        #expect(store.load(clipID: id, start: 30) == nil)
    }

    @Test func sweepKeepsOnlyKnown() throws {
        let dir = try TestVideo.tempDir()
        let store = HologramStore(directory: dir)
        let (a, b) = (UUID(), UUID())
        try store.save(Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline]), clipID: a)
        try store.save(Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline]), clipID: b)
        let stray = dir.appendingPathComponent("notes.txt")
        try "keep me".write(to: stray, atomically: true, encoding: .utf8)
        store.sweep(keeping: [a])
        #expect(store.load(clipID: a, start: 30) != nil)
        #expect(store.load(clipID: b, start: 30) == nil)
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }

    @Test func emptyLibraryKeepsHolograms() throws {
        let store = HologramStore(directory: try TestVideo.tempDir())
        let id = UUID()
        try store.save(Hologram(frameTime: 30, frameAspect: 0.5625, outlines: [outline]), clipID: id)
        store.sweep(keeping: [])
        #expect(store.load(clipID: id, start: 30) != nil)
    }

    @Test func unreadableFileIsNone() throws {
        let dir = try TestVideo.tempDir()
        let id = UUID()
        try "nonsense".write(to: dir.appendingPathComponent("\(id.uuidString).json"), atomically: true, encoding: .utf8)
        #expect(HologramStore(directory: dir).load(clipID: id, start: 30) == nil)
    }
}
