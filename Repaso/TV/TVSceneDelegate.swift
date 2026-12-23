import SwiftUI
import UIKit

/// The scene iOS creates on a mirrored TV (Screen Mirroring). It shows only the video; the phone keeps the controls.
final class TVSceneDelegate: NSObject, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        MainActor.assumeIsolated {
            let window = UIWindow(windowScene: windowScene)
            window.rootViewController = UIHostingController(rootView: TVRootView())
            window.isHidden = false
            self.window = window
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
    }
}

private struct TVRootView: View {
    var body: some View {
        if let env = AppEnvironment.current {
            TVPlayerView().environment(env)
        } else {
            Color.black.ignoresSafeArea()
        }
    }
}
