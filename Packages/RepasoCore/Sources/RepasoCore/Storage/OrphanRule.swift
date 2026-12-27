import Foundation

/// When a clean-up may delete files the library doesn't list. A library that was reset, renamed or half read lists few
/// of the files that are here; then it's the library that's wrong, and those files are someone's videos.
enum OrphanRule {
    /// `unlisted`, unless more would go than stay: then nothing goes.
    static func deletable(_ unlisted: [String], keeping kept: Int) -> [String] {
        unlisted.count <= kept ? unlisted : []
    }
}
