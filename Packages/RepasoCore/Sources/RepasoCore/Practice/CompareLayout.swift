import Foundation

/// How Compare arranges the teacher's clip and your take.
public enum CompareLayout: String, Hashable, Sendable, CaseIterable {
    /// Teacher | you, both full height (stacked on the phone without a TV).
    case sideBySide
    /// You full size, the teacher on top, see-through.
    case overlay
    /// Your take alone.
    case takeOnly

    public var title: String {
        switch self {
        case .sideBySide: "Side by side"
        case .overlay: "Overlay"
        case .takeOnly: "You only"
        }
    }
}
