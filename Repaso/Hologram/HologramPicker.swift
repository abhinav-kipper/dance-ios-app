import AVFoundation
import CoreGraphics
import Observation
import os
import RepasoCore

/// Picking the teacher's dancers for a clip's hologram: the clip's first frame, everyone Vision finds in it, and
/// which one or two you tapped. `-fakePeople` (UI tests) stands in for Vision with two dancers.
@MainActor @Observable
final class HologramPicker {
    enum State: Equatable { case loading, ready, nobody, failed(String) }

    struct Person: Identifiable, Equatable {
        /// Vision's label for this person.
        let id: Int
        /// Normalized 0...1, top-left origin.
        let outline: [CGPoint]
        let box: CGRect
    }

    static let maxPicks = 2

    private(set) var state: State = .loading
    private(set) var frame: CGImage?
    private(set) var frameAspect: Double = 9.0 / 16.0
    /// Left to right.
    private(set) var people: [Person] = []
    /// Labels, in the order you picked them.
    private(set) var picked: [Int] = []
    private(set) var hint: String?

    @ObservationIgnored private var labels: LabelGrid?
    @ObservationIgnored private let start: Double
    @ObservationIgnored private let teacherURL: URL
    @ObservationIgnored private let existing: Hologram?
    @ObservationIgnored private let fake = ProcessInfo.processInfo.arguments.contains("-fakePeople")
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "hologram")

    init(clip: Clip, teacherURL: URL, existing: Hologram?) {
        start = clip.start
        self.teacherURL = teacherURL
        self.existing = existing
    }

    func load() async {
        state = .loading
        do {
            let image = try await Self.firstFrame(of: teacherURL, at: start)
            frame = image
            frameAspect = Double(image.width) / Double(max(image.height, 1))
            let found: FoundPeople
            if fake {
                found = Self.fakePeople(aspect: frameAspect)
            } else {
                found = try await Task.detached(priority: .userInitiated) { try PersonOutliner.find(in: image) }.value
            }
            labels = found.labels
            people = found.outlines
                .map { Person(id: $0.key, outline: $0.value, box: HologramGeometry.boundingBox($0.value)) }
                .sorted { $0.box.midX < $1.box.midX }
            picked = restoredPicks()
            state = people.isEmpty ? .nobody : .ready
        } catch is CancellationError {
            return
        } catch {
            Self.log.error("couldn't look for dancers: \(error.localizedDescription)")
            state = .failed("Couldn't look for dancers in this clip")
        }
    }

    /// A tap on the frame (normalized, top-left): the person under it, or the nearest one close by.
    func tap(at point: CGPoint) {
        guard let label = labels?.label(at: point, radius: 0.04),
              let person = people.first(where: { $0.id == label }) else { return }
        toggle(person)
    }

    func toggle(_ person: Person) {
        if let i = picked.firstIndex(of: person.id) {
            picked.remove(at: i)
            hint = nil
        } else if picked.count >= Self.maxPicks {
            hint = "Two at most: tap one to remove it"
        } else {
            picked.append(person.id)
            hint = nil
        }
    }

    /// The hologram to save, or nil when no one is picked. Keeps the old one's size, position and Show on camera.
    func makeHologram(keeping old: Hologram?) -> Hologram? {
        let outlines = picked.compactMap { id in people.first { $0.id == id }?.outline }
        guard !outlines.isEmpty else { return nil }
        var hologram = Hologram(frameTime: start, frameAspect: frameAspect, outlines: outlines)
        if let old {
            hologram.scale = old.scale
            hologram.offset = old.offset
            hologram.showOnCamera = old.showOnCamera
        }
        return hologram
    }

    /// The saved outlines matched back to the people found again (the same frame finds the same people).
    private func restoredPicks() -> [Int] {
        guard let existing, let labels else { return [] }
        var picks: [Int] = []
        for outline in existing.outlines {
            let box = HologramGeometry.boundingBox(outline)
            if let label = labels.label(at: CGPoint(x: box.midX, y: box.midY), radius: 0.04),
               people.contains(where: { $0.id == label }), !picks.contains(label) {
                picks.append(label)
            }
        }
        return Array(picks.prefix(Self.maxPicks))
    }

    private static func firstFrame(of url: URL, at seconds: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.maximumSize = CGSize(width: 1080, height: 1080)
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    /// Two standing dancers, for UI tests.
    private static func fakePeople(aspect: Double) -> FoundPeople {
        let boxes = [1: CGRect(x: 0.30, y: 0.25, width: 0.18, height: 0.60),
                     2: CGRect(x: 0.55, y: 0.28, width: 0.16, height: 0.55)]
        let size = 64
        var cells = [UInt8](repeating: 0, count: size * size)
        for y in 0..<size {
            for x in 0..<size {
                let p = CGPoint(x: (Double(x) + 0.5) / Double(size), y: (Double(y) + 0.5) / Double(size))
                if let label = boxes.first(where: { $0.value.contains(p) })?.key { cells[y * size + x] = UInt8(label) }
            }
        }
        let outlines = boxes.mapValues { b in
            [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.minX, y: b.maxY)]
        }
        return FoundPeople(frameAspect: aspect, outlines: outlines,
                           labels: LabelGrid(width: size, height: size, labels: cells))
    }
}
