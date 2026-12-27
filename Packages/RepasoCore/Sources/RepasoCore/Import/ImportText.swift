import Foundation

public enum PhotosCleanupText {
    public static func prompt(count: Int) -> String {
        count == 1 ? "Delete this video from Photos?" : "Delete \(count) videos from Photos?"
    }
    /// What's left once they're gone. `clipsOnly` of the videos were cut up and not kept in full ("Delete it"), so
    /// Photos has the last full copy of those.
    public static func detail(count: Int, clipsOnly: Int) -> String {
        guard clipsOnly > 0 else {
            return count == 1 ? "It'll also leave iCloud Photos, so Repaso will have the only copy."
                              : "They'll also leave iCloud Photos, so Repaso will have the only copies."
        }
        let kept = clipsOnly == count ? "Repaso only kept your clips. The" : "For \(clipsOnly) of them, Repaso only kept your clips. \(clipsOnly == 1 ? "That" : "Those")"
        return "\(kept) full \(clipsOnly == 1 ? "video" : "videos") will be gone, from iCloud Photos too."
    }
    public static let removed = "Removed from Photos"
    public static let kept = "Kept in Photos"
    public static let failed = "Couldn't remove from Photos"
    public static let needsAccess = "Allow full Photos access in Settings to delete"
}
