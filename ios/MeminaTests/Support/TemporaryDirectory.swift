import Foundation

/// A unique folder under the test temporary directory, created at once. Call `remove()` in a `defer`.
nonisolated struct TemporaryDirectory: Sendable {
    let url: URL

    init(_ prefix: String = "memina-test") throws {
        url = Self.unique(prefix)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// A unique location that does not exist yet, for code that must create its own folder.
    /// Remove it in a `defer` with `FileManager.default.removeItem(at:)`.
    static func unique(_ prefix: String = "memina-test") -> URL {
        FileManager.default.temporaryDirectory.appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    func file(_ name: String) -> URL { url.appending(path: name) }

    func remove() { try? FileManager.default.removeItem(at: url) }
}
