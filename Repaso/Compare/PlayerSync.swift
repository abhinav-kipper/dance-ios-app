import AVFoundation

/// Small helpers for starting players together on the host clock.
enum PlayerSync {
    static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// A host-clock moment `seconds` from now: both players are told to start on it.
    static func hostTime(after seconds: Double) -> CMTime {
        CMTimeAdd(CMClockGetTime(CMClockGetHostTimeClock()), time(seconds))
    }

    /// Waits until `item` can play (or failed, or `timeout` passed). `setRate(_:time:atHostTime:)` needs ready items.
    @MainActor
    static func waitUntilReady(_ item: AVPlayerItem, timeout: Double = 5) async {
        let deadline = Date.now.addingTimeInterval(timeout)
        while item.status == .unknown, Date.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A player for synced playback: local files start at once, and on a mirrored TV our own scene shows the video.
    @MainActor
    static func makePlayer() -> AVPlayer {
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = false   // required by setRate(_:time:atHostTime:)
        // Never AirPlay video: the clip would play on the TV's own clock (no sync with the camera or the take) and
        // every seek would cross the network. The TV gets the split view through Screen Mirroring instead.
        player.allowsExternalPlayback = false
        player.usesExternalPlaybackWhileExternalScreenIsActive = false
        return player
    }
}
