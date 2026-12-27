import SwiftUI
import SwiftData
import RepasoCore

/// Portrait only (the Info.plist lists every orientation for iOS 26's multitasking checks).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .portrait
    }
}

@main
struct RepasoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Held for the app's lifetime: a ModelContext traps once its container is gone. Nil while the store can't open.
    @State private var container: ModelContainer?
    @State private var openError: String?
    /// UI tests use an in-memory store that knows none of the real files, so they never run the clean-up.
    private let uiTesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")
    @State private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            if uiTesting {
                UserDefaults.standard.removeObject(forKey: "import.lastFolderID")   // each test starts with no remembered folder
            } else {
                RepasoSchema.removeLegacyStore()   // clips-only model: the old store isn't migrated
            }
            _env = State(initialValue: try AppEnvironment())
        } catch {
            fatalError("Repaso storage unavailable: \(error)")   // no writable Documents folder: unrecoverable
        }
        let (container, error) = Self.openStore(inMemory: uiTesting)
        _container = State(initialValue: container)
        _openError = State(initialValue: error)
    }

    /// Opens the library. A failure is shown on a recovery screen; the store is never deleted automatically.
    private static func openStore(inMemory: Bool) -> (ModelContainer?, String?) {
        do {
            return (try RepasoSchema.makeContainer(inMemory: inMemory), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                library(container)
            } else {
                StoreRecoveryView(message: openError ?? "", videos: env.videos) {
                    (container, openError) = Self.openStore(inMemory: uiTesting)
                }
                .preferredColorScheme(.dark)
            }
        }
    }

    private func library(_ container: ModelContainer) -> some View {
        HomeView()
            .environment(env)
            .preferredColorScheme(.dark)
            .tint(Theme.accent)
            .task {
                #if DEBUG
                await DemoSeed.runIfRequested(container.mainContext, env: env)
                #endif
                if !uiTesting {
                    env.sweepOrphans(container.mainContext)   // keeps files under 10 min old
                    if !VoiceController.isTesting { VoiceTestLog.removeAll() }   // earlier versions kept what they heard
                }
                ShareSheet.clearExports()
            }
            // Videos shared from Photos land in the App Group inbox; the extension opens repaso://inbox.
            .onOpenURL { _ in importShared() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { importShared() }
            }
            .modelContainer(container)
    }

    private func importShared() {
        guard !uiTesting, let container else { return }
        env.importShared(context: container.mainContext)
    }
}
