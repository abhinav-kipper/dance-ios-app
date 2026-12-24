import Foundation
import SwiftData

/// A recording of you dancing a clip, made in sync with it (camera practice). Its video lives in `Documents/Takes`.
@Model
public final class Take {
    @Attribute(.unique) public var id: UUID
    public var fileName: String
    public var createdAt: Date
    /// Seconds of video.
    public var duration: Double
    /// Seconds into the take where the clip's start plays. 0 for a take started on the clip's first frame.
    public var clipOffset: Double = 0
    /// The teacher's speed while this was recorded (0.5, 0.75 or 1). You are always recorded in real time.
    public var recordedSpeed: Double = 1
    /// Compare shows the take mirrored, like the live preview you watched.
    public var mirrorTake: Bool = true
    public var mirrorTeacher: Bool = false
    public var clip: Clip?

    public init(fileName: String, duration: Double, recordedSpeed: Double, clip: Clip, createdAt: Date = .now) {
        self.id = UUID()
        self.fileName = fileName
        self.duration = duration
        self.recordedSpeed = recordedSpeed
        self.clip = clip
        self.createdAt = createdAt
    }
}
