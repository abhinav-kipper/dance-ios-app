import SwiftUI
import AVFoundation
import SwiftData
import PhotosUI
import RepasoCore

struct ToastState: Identifiable {
    let id = UUID()
    let text: String
    let undo: (() -> Void)?
    var actionTitle = "Undo"
}

/// What the mirrored TV shows.
enum TVMode {
    case player
    case camera(CameraPracticeModel)
    case compare(CompareModel)
}

/// App-lifetime services shared through the SwiftUI environment.
@Observable @MainActor
final class AppEnvironment {
    let videos: VideoStore
    /// Camera practice takes (Documents/Takes).
    let takes: VideoStore
    /// The dancers picked for each clip's hologram (Application Support/Holograms).
    let holograms = HologramStore.appDefault()
    let thumbnails: ThumbnailStore
    let importer = ImportCoordinator()
    let previews = PreviewCoordinator()
    let voice = VoiceController()
    /// What a mirrored TV shows: the open Player's AVPlayer and a caption. Nil when no Player is open.
    var tvPlayer: AVPlayer?
    var tvCaption = ""
    /// What the TV is laid out for: the Player's video, camera practice (teacher | you) or Compare.
    var tvMode: TVMode = .player
    /// A mirrored TV scene is connected (set by `TVSceneDelegate`).
    var tvConnected = false
    /// For the TV scene, which SwiftUI's environment doesn't reach.
    nonisolated(unsafe) static weak var current: AppEnvironment?
    /// Set by a toast's Open button; Home navigates there.
    var pendingRoute: [Route]?
    var toast: ToastState?
    /// Full-video clips whose other clips are being saved to their own files before it's deleted.
    var deletingClipIDs: Set<UUID> = []
    /// The import guide, while it's open (presented from Home, so it covers every screen).
    var guide: ImportGuideModel?
    private var toastTask: Task<Void, Never>?

    init() throws {
        videos = try VideoStore.appDefault()
        takes = try VideoStore.appTakes()
        thumbnails = try ThumbnailStore.appDefault(videos: videos)
        Self.current = self
    }

    func library(_ ctx: ModelContext) -> LibraryService {
        let videos = videos
        let thumbnails = thumbnails
        let takes = takes
        return LibraryService(context: ctx, cleanup: { files, ids in
            files.forEach(videos.remove(fileName:))
            Task { await thumbnails.remove(ids: ids) }
        }, takeCleanup: { names in names.forEach(takes.remove(fileName:)) })
    }

    /// Starts copying picked videos and opens the guide on them. From a folder screen, that folder is offered first.
    func startImport(_ picks: [PhotosPickerItem], from folder: Folder?, context: ModelContext) {
        guard !picks.isEmpty else { return }
        if let folder { ImportGuideModel.suggest(folder) }
        let ids = importer.start(picks, context: context, env: self)
        guide = ImportGuideModel(picks: ids, env: self, context: context)
    }

    /// Imports videos the Share extension left in the App Group inbox and opens the guide on them (or adds them to
    /// the guide already open).
    func importShared(context: ModelContext) {
        guard let inbox = ShareInbox.appGroup() else { return }
        let files = inbox.drain(into: FileManager.default.temporaryDirectory.appendingPathComponent("Shared", isDirectory: true))
        guard !files.isEmpty else { return }
        let ids = importer.start(files: files, context: context, env: self)
        if let guide, !guide.isClosed {
            guide.append(picks: ids)
        } else {
            guide = ImportGuideModel(picks: ids, env: self, context: context)
        }
    }

    /// Opens the guide on a video waiting in Unsorted.
    func resume(_ recording: Recording, context: ModelContext) {
        guide = ImportGuideModel(resuming: [recording], env: self, context: context)
    }

    func showToast(_ text: String, actionTitle: String = "Undo", undo: (() -> Void)? = nil, seconds: Double = 3.8) {
        toast = ToastState(text: text, undo: undo, actionTitle: actionTitle)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    /// Runs a library mutation; on failure shows "Couldn't save" (LibraryService already rolled back).
    func perform(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            showToast("Couldn't save", seconds: 2.2)
        }
    }

    func sweepOrphans(_ ctx: ModelContext) {
        let referenced = Set(((try? ctx.fetch(FetchDescriptor<Recording>())) ?? []).map(\.fileName))
        let takeFiles = Set(((try? ctx.fetch(FetchDescriptor<Take>())) ?? []).map(\.fileName))
        let clipIDs = Set(((try? ctx.fetch(FetchDescriptor<Clip>())) ?? []).map(\.id))
        let videos = videos
        let takes = takes
        let holograms = holograms
        Task.detached(priority: .background) {
            videos.sweepOrphans(keeping: referenced)
            takes.sweepOrphans(keeping: takeFiles)   // same 10-minute window: a take may be saving right now
            holograms.sweep(keeping: clipIDs)
        }
    }
}
