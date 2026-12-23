import SwiftUI
import RepasoCore

/// Shown when the library database can't be opened. Nothing is deleted: the videos can be saved out first.
struct StoreRecoveryView: View {
    let message: String
    let videos: VideoStore
    let retry: () -> Void

    private var videoURLs: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: videos.directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34))
                .foregroundStyle(Theme.rose)
            Text("Repaso couldn't open your library")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text("Your videos are still on this iPhone. Try again, or save them somewhere safe first.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if !message.isEmpty {
                Text(message)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.textSecondary.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            PrimarySheetButton(title: "Try again", action: retry)
            if !videoURLs.isEmpty {
                ShareLink(items: videoURLs) {
                    Text("Save \(videoURLs.count) videos")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
    }
}
