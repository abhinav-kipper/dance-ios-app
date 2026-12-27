import Foundation
import os

/// Video files in Documents/Videos, named `<uuid>.<ext>`.
public struct VideoStore: Sendable {
    public let directory: URL
    private static let log = Logger(subsystem: "com.amudgal.repaso", category: "videos")

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public static func appDefault() throws -> VideoStore {
        try inDocuments("Videos")
    }

    /// Camera practice takes, in Documents/Takes.
    public static func appTakes() throws -> VideoStore {
        try inDocuments("Takes")
    }

    private static func inDocuments(_ folder: String) throws -> VideoStore {
        let docs = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return VideoStore(directory: docs.appendingPathComponent(folder, isDirectory: true))
    }

    public func url(for fileName: String) -> URL { directory.appendingPathComponent(fileName) }

    /// Moves (or copies, if moving fails) `source` into the store under a fresh UUID name.
    public func adopt(fileAt source: URL) throws -> String {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        let dest = url(for: name)
        do {
            try FileManager.default.moveItem(at: source, to: dest)
        } catch {
            try FileManager.default.copyItem(at: source, to: dest)
        }
        return name
    }

    public func remove(fileName: String) {
        do {
            try FileManager.default.removeItem(at: url(for: fileName))
        } catch {
            Self.log.error("remove \(fileName) failed: \(error.localizedDescription)")
        }
    }

    /// Deletes unreferenced files. Files newer than `olderThan` seconds are kept: they may belong to an import whose
    /// library row isn't saved yet. Nothing goes if more would go than stay (see `OrphanRule`).
    @discardableResult
    public func sweepOrphans(keeping referenced: Set<String>, olderThan minAge: TimeInterval = 600) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let cutoff = Date(timeIntervalSinceNow: -minAge)
        let orphans = names.filter { name in
            guard !referenced.contains(name), !name.hasPrefix(".") else { return false }
            let modified = (try? FileManager.default.attributesOfItem(atPath: url(for: name).path)[.modificationDate]) as? Date
            return (modified ?? .distantPast) < cutoff
        }.sorted()
        let removed = OrphanRule.deletable(orphans, keeping: names.count(where: referenced.contains))
        if removed.count < orphans.count {
            Self.log.error("sweep skipped: \(orphans.count) of \(names.count) files aren't in the library")
        }
        removed.forEach(remove(fileName:))
        return removed
    }

    public func fileSize(_ fileName: String) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url(for: fileName).path)[.size] as? NSNumber)?.int64Value
    }
}
