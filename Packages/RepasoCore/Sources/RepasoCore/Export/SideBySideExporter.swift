import AVFoundation

/// Writes a take and its clip side by side to one .mp4: the teacher on the left, you on the right, each mirrored
/// as chosen in Compare. The video runs as long as the take; the class video's sound plays with it (slowed for
/// a slow take, as you heard it while recording), and the teacher holds their last frame if the take runs on.
public enum SideBySideExporter {
    public enum ExportError: Error { case noVideo, unavailable }

    public static func export(take: URL, teacher: URL, timeline: TakeTimeline, takeDuration: Double,
                              mirrorTake: Bool, mirrorTeacher: Bool, to destination: URL,
                              progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: destination)
        let takeAsset = AVURLAsset(url: take)
        let teacherAsset = AVURLAsset(url: teacher)
        guard let takeVideo = try await takeAsset.loadTracks(withMediaType: .video).first,
              let teacherVideo = try await teacherAsset.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideo
        }
        let teacherAudio = try await teacherAsset.loadTracks(withMediaType: .audio).first
        let takeRange = try await takeVideo.load(.timeRange)
        let length = min(takeDuration, takeRange.end.seconds)
        let segment = SideBySideExport.teacherSegment(timeline, takeDuration: length)

        let composition = AVMutableComposition()
        guard let you = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let them = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.unavailable
        }
        try you.insertTimeRange(range(0, length), of: takeVideo, at: .zero)
        try place(segment, of: teacherVideo, in: them, holdingUntil: length)
        if let teacherAudio,
           let sound = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try place(segment, of: teacherAudio, in: sound, holdingUntil: nil)
        }

        let (left, right) = SideBySideExport.halves()
        let (takeSize, takeTurn) = try await takeVideo.load(.naturalSize, .preferredTransform)
        let (teacherSize, teacherTurn) = try await teacherVideo.load(.naturalSize, .preferredTransform)
        var youLayer = AVVideoCompositionLayerInstruction.Configuration(trackID: you.trackID)
        youLayer.setTransform(SideBySideExport.placement(naturalSize: takeSize, preferredTransform: takeTurn, in: right,
                                                         mirrored: mirrorTake), at: .zero)
        var themLayer = AVVideoCompositionLayerInstruction.Configuration(trackID: them.trackID)
        themLayer.setTransform(SideBySideExport.placement(naturalSize: teacherSize, preferredTransform: teacherTurn, in: left,
                                                          mirrored: mirrorTeacher), at: .zero)
        let instruction = AVVideoCompositionInstruction(configuration: .init(
            backgroundColor: CGColor(gray: 0, alpha: 1),
            layerInstructions: [AVVideoCompositionLayerInstruction(configuration: youLayer),
                                AVVideoCompositionLayerInstruction(configuration: themLayer)],
            timeRange: range(0, length)))
        let video = AVVideoComposition(configuration: .init(frameDuration: CMTime(value: 1, timescale: 30),
                                                            instructions: [instruction],
                                                            renderSize: SideBySideExport.renderSize))

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.unavailable
        }
        session.videoComposition = video
        session.audioTimePitchAlgorithm = .spectral
        // The session isn't Sendable, but observing its states while it exports is the API's intended use.
        nonisolated(unsafe) let observed = session
        let watcher = Task {
            for await state in observed.states(updateInterval: 0.1) {
                if case .exporting(let p) = state { progress(p.fractionCompleted) }
            }
        }
        defer { watcher.cancel() }
        do {
            try await session.export(to: destination, as: .mp4)
            progress(1)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// The clip's part of `track`, stretched to the take's time; with `holdingUntil`, its last frame then stays.
    private static func place(_ segment: SideBySideExport.Segment, of track: AVAssetTrack,
                              in target: AVMutableCompositionTrack, holdingUntil end: Double?) throws {
        let played = segment.takeEnd - segment.takeStart
        guard played > 0, segment.clipEnd > segment.clipStart else { return }
        let source = range(segment.clipStart, segment.clipEnd)
        try target.insertTimeRange(source, of: track, at: time(segment.takeStart))
        if abs(source.duration.seconds - played) > 0.001 {
            target.scaleTimeRange(CMTimeRange(start: time(segment.takeStart), duration: source.duration),
                                  toDuration: time(played))
        }
        guard let end, end - segment.takeEnd > 0.05 else { return }
        let lastFrame = range(max(segment.clipStart, segment.clipEnd - 1.0 / 30), segment.clipEnd)
        try target.insertTimeRange(lastFrame, of: track, at: time(segment.takeEnd))
        target.scaleTimeRange(CMTimeRange(start: time(segment.takeEnd), duration: lastFrame.duration),
                              toDuration: time(end - segment.takeEnd))
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
    private static func range(_ from: Double, _ to: Double) -> CMTimeRange {
        CMTimeRange(start: time(from), end: time(to))
    }
}
