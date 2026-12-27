import Foundation

/// Each clip's hologram as a small JSON file (`<clip id>.json`), kept out of SwiftData so the schema stays as it is.
public struct HologramStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Application Support/Holograms: not shown in Files, removed with the app.
    public static func appDefault() -> HologramStore {
        HologramStore(directory: URL.applicationSupportDirectory.appending(path: "Holograms", directoryHint: .isDirectory))
    }

    /// The clip's hologram, unless there's none, it can't be read, or it came from another start frame
    /// (the clip was trimmed since you picked).
    public func load(clipID: UUID, start: Double) -> Hologram? {
        guard let data = try? Data(contentsOf: file(for: clipID)),
              let hologram = try? JSONDecoder().decode(Hologram.self, from: data),
              abs(hologram.frameTime - start) <= 0.01 else { return nil }
        return hologram
    }

    public func save(_ hologram: Hologram, clipID: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(hologram).write(to: file(for: clipID), options: .atomic)
    }

    public func remove(clipID: UUID) {
        try? FileManager.default.removeItem(at: file(for: clipID))
    }

    /// Removes the holograms of clips that no longer exist; anything else in the folder is left alone. Nothing goes if
    /// more would go than stay (see `OrphanRule`).
    public func sweep(keeping clipIDs: Set<UUID>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let ids = names.filter { $0.hasSuffix(".json") }.compactMap { UUID(uuidString: String($0.dropLast(5))) }
        let orphans = ids.filter { !clipIDs.contains($0) }.map(\.uuidString)
        for id in OrphanRule.deletable(orphans, keeping: ids.count - orphans.count) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent("\(id).json"))
        }
    }

    private func file(for clipID: UUID) -> URL {
        directory.appendingPathComponent("\(clipID.uuidString).json")
    }
}
