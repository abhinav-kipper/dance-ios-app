import SwiftUI

#if DEBUG
/// `-tvPreview` (UI tests, the simulator): a small copy of what a mirrored TV would show, laid over the phone screen,
/// so the TV layouts appear in test screenshots without an external display. Touches pass through it.
struct TVPreviewInset: View {
    static let enabled = ProcessInfo.processInfo.arguments.contains("-tvPreview")

    var body: some View {
        if Self.enabled {
            TVRouterView()
                .frame(width: 1920, height: 1080)
                .scaleEffect(0.18)
                .frame(width: 346, height: 195)
                .clipped()
                .overlay { Rectangle().strokeBorder(.white.opacity(0.7), lineWidth: 1) }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
#else
struct TVPreviewInset: View {
    var body: some View { EmptyView() }
}
#endif
