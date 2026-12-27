import AVFoundation

/// Writes a take and its clip side by side to one .mp4 in the chosen layout: the teacher on the left, you on the
/// right, each mirrored as chosen in Compare. The video runs as long as the take; the class video's sound plays
/// with it (slowed for a slow take, as you heard it while recording). The teacher waits on their first frame if the take
/// begins before the clip does, and holds their last if it runs on.
public enum SideBySideExporter {
    public enum ExportError: Error { case noVideo, unavailable }

    public static func export(take: URL, teacher: URL, timeline: TakeTimeline, takeDuration: Double,
                              layout: SideBySideExport.Layout, mirrorTake: Bool, mirrorTeacher: Bool,
                              teacherFraming: SideBySideExport.Framing = .auto, takeFraming: SideBySideExport.Framing = .auto,
                              to destination: URL,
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

        let (takeSize, takeTurn) = try await takeVideo.load(.naturalSize, .preferredTransform)
        let (teacherSize, teacherTurn) = try await teacherVideo.load(.naturalSize, .preferredTransform)
        let frame = SideBySideExport.frame(
            layout,
            teacher: SideBySideExport.uprightSize(naturalSize: teacherSize, preferredTransform: teacherTurn),
            take: SideBySideExport.uprightSize(naturalSize: takeSize, preferredTransform: takeTurn))
        // Framing is for phones only: whole videos always show everything.
        let phone = layout == .phone
        let youLayer = layer(you.trackID, naturalSize: takeSize, turn: takeTurn, in: frame.take,
                             mirrored: mirrorTake, fill: phone, framing: phone ? takeFraming : .auto)
        let themLayer = layer(them.trackID, naturalSize: teacherSize, turn: teacherTurn, in: frame.teacher,
                              mirrored: mirrorTeacher, fill: phone, framing: phone ? teacherFraming : .auto)
        let instruction = AVVideoCompositionInstruction(configuration: .init(
            backgroundColor: CGColor(gray: 0, alpha: 1),
            layerInstructions: [AVVideoCompositionLayerInstruction(configuration: youLayer),
                                AVVideoCompositionLayerInstruction(configuration: themLayer)],
            timeRange: range(0, length)))
        let video = AVVideoComposition(configuration: .init(frameDuration: CMTime(value: 1, timescale: 30),
                                                            instructions: [instruction],
                                                            renderSize: frame.size))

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

    /// One side: the track turned, placed and mirrored, cropped to its own half.
    private static func layer(_ trackID: CMPersistentTrackID, naturalSize: CGSize, turn: CGAffineTransform, in rect: CGRect,
                              mirrored: Bool, fill: Bool, framing: SideBySideExport.Framing)
        -> AVVideoCompositionLayerInstruction.Configuration {
        let placement = SideBySideExport.placement(naturalSize: naturalSize, preferredTransform: turn, in: rect,
                                                   mirrored: mirrored, fill: fill, framing: framing)
        var layer = AVVideoCompositionLayerInstruction.Configuration(trackID: trackID)
        layer.setTransform(placement, at: .zero)
        layer.setCropRectangle(SideBySideExport.crop(rect, placedBy: placement, naturalSize: naturalSize), at: .zero)
        return layer
    }

    /// The clip's part of `track`, stretched to the take's time; with `holdingUntil`, its first frame fills the time
    /// before it and its last frame stays after it.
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
        guard let end else { return }
        let frame = min(1.0 / 30, segment.clipEnd - segment.clipStart)
        if end - segment.takeEnd > 0.05 {
            try hold(range(segment.clipEnd - frame, segment.clipEnd), of: track, in: target, from: segment.takeEnd, to: end)
        }
        if segment.takeStart > 0 {
            // The empty time before the clip is already in the track, so it's replaced, not pushed along.
            target.removeTimeRange(range(0, segment.takeStart))
            try hold(range(segment.clipStart, segment.clipStart + frame), of: track, in: target, from: 0, to: segment.takeStart)
        }
    }

    /// Inserts one frame, stretched to fill `from`–`to`.
    private static func hold(_ frame: CMTimeRange, of track: AVAssetTrack, in target: AVMutableCompositionTrack,
                             from: Double, to: Double) throws {
        try target.insertTimeRange(frame, of: track, at: time(from))
        target.scaleTimeRange(CMTimeRange(start: time(from), duration: frame.duration), toDuration: time(to) - time(from))
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
    private static func range(_ from: Double, _ to: Double) -> CMTimeRange {
        CMTimeRange(start: time(from), end: time(to))
    }
}
