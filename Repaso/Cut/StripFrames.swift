import AVFoundation
import RepasoCore

/// Pictures for the Cut strip. The tiles on screen come first, then a quick overview of the whole video, so the strip
/// has a picture everywhere, however fast it's moved: a tile whose own frame isn't ready shows the nearest one.
@MainActor
final class StripFrames {
    /// New pictures are ready to show.
    var onNewFrames: (() -> Void)?

    private let asset: AVURLAsset
    private var shelf = FrameShelf<CGImage>()
    private var overview: [Double]
    private let overviewSlack: Double
    /// Tile times still to decode, nearest the playhead first; replaced as the strip moves.
    private var wanted: [Double] = []
    private var wantedSlack = 0.0
    /// Tile times already tried, so a frame that can't be decoded isn't asked for again and again.
    private var tried: Set<Double> = []
    private var center = 0.0
    private var worker: Task<Void, Never>?

    private static let overviewCount = 100
    private static let looseLimit = 200   // with the overview, about 40 MB at most

    init(url: URL, duration: Double) {
        asset = AVURLAsset(url: url)
        overview = CutStrip.overviewTimes(duration: duration, count: Self.overviewCount)
        overviewSlack = min(0.5, duration / Double(Self.overviewCount) / 2)
    }

    func image(near time: Double) -> CGImage? { shelf.nearest(to: time)?.frame }

    /// Asks for the frames of the tiles at `times` (`span` seconds each) around `center`.
    func want(_ times: [Double], span: Double, around center: Double) {
        self.center = center
        wantedSlack = min(0.5, span / 4)
        wanted = times
            .filter { !tried.contains($0) && (shelf.nearest(to: $0)?.distance ?? .infinity) > wantedSlack }
            .sorted { abs($0 - center) < abs($1 - center) }
        work()
    }

    func stop() {
        worker?.cancel()
        onNewFrames = nil
    }

    /// One small batch at a time, so the newest wishes are never far down a queue and the player keeps the decoder.
    private func work() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while !Task.isCancelled, let batch = self?.nextBatch(), let asset = self?.asset {
                let frames = await Self.decode(asset, at: batch.times, slack: batch.slack)
                self?.store(frames, keep: batch.keep)
            }
            self?.worker = nil
        }
    }

    private func nextBatch() -> (times: [Double], slack: Double, keep: Bool)? {
        if !wanted.isEmpty {
            let times = Array(wanted.prefix(3))
            wanted.removeFirst(times.count)
            tried.formUnion(times)
            return (times, wantedSlack, false)
        }
        guard !overview.isEmpty else { return nil }
        let times = Array(overview.prefix(6))
        overview.removeFirst(times.count)
        return (times, overviewSlack, true)
    }

    private func store(_ frames: [(time: Double, image: CGImage)], keep: Bool) {
        guard !frames.isEmpty else { return }
        for frame in frames { shelf.insert(frame.image, at: frame.time, keep: keep) }
        if shelf.count > Self.overviewCount + Self.looseLimit {
            shelf.trim(toLoose: Self.looseLimit / 2, around: center)
            tried.removeAll()
        }
        onNewFrames?()
    }

    nonisolated private static func decode(_ asset: AVURLAsset, at times: [Double], slack: Double) async -> [(time: Double, image: CGImage)] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 256, height: 256)   // a tile at 3x
        generator.requestedTimeToleranceBefore = CMTime(seconds: slack, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: slack, preferredTimescale: 600)
        var frames: [(time: Double, image: CGImage)] = []
        for await result in generator.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            if case .success(let requested, let image, _) = result { frames.append((requested.seconds, image)) }
        }
        return frames
    }
}
