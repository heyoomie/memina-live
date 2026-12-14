import CryptoKit
import Foundation
import Synchronization
import UIKit

/// The saved shape of a people library.
/// Version 1 kept person photos inline. Version 2 stores each photo once in a separate file,
/// so editing a name no longer rewrites every photo in the library.
nonisolated struct PeopleStoreSnapshot: Codable, Sendable {
    static let currentVersion = 2
    static let supportedVersions = 1...2
    static let photoFolder = "PeoplePhotos"

    var version = PeopleStoreSnapshot.currentVersion
    var people: [PersonProfile]
    var voices: [UnassignedVoice]
    var nextVoiceNumber: Int
    // Optional for compatibility with saved profiles from before conversation metrics
    var conversationMetrics: [ConversationMetric]?
    var groups: [PersonGroup]?
    var profileTalks: [ProfileTalk]?
    var profilePlans: [ProfilePlan]?
    var achievementHistory: MeminaMilestoneHistory?
    var accountVoicePeople: [PersonProfile]?
    /// Local viewing metadata, independent of incoming server results. Nil means a pre-feature library.
    var viewedTalkIDs: [UUID]?
    // Person ID string to a file name inside the photo folder, version 2 only
    var photoFiles: [String: String]?

    static func fileURL(in directory: URL) -> URL {
        directory.appendingPathComponent("people-store.json")
    }

    /// A completed, validated opening attempt, tied to the actual file the store will use.
    struct Opened: Sendable {
        let url: URL
        let snapshot: Result<PeopleStoreSnapshot?, Error>

        init(url: URL, writer: PeopleStoreWriter = .shared) {
            self.url = url
            // Read after any pending write from another store using the same file.
            writer.flush(url)
            snapshot = Result {
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                return try PeopleStoreSnapshot.load(from: url)
            }
        }
    }

    /// Reads and validates a saved library, then restores its photos and background access.
    /// A missing photo file leaves that person without a photo, the rest of the library still loads.
    static func load(from url: URL) throws -> PeopleStoreSnapshot {
        var snapshot = try JSONDecoder().decode(PeopleStoreSnapshot.self, from: Data(contentsOf: url))
        guard PeopleStore.validSnapshot(snapshot) else { throw CocoaError(.fileReadCorruptFile) }
        if let files = snapshot.photoFiles, !files.isEmpty {
            let folder = url.deletingLastPathComponent().appending(path: photoFolder, directoryHint: .isDirectory)
            func attach(_ people: inout [PersonProfile]) {
                for index in people.indices {
                    guard let name = files[people[index].id.uuidString], isPhotoName(name),
                          let data = try? Data(contentsOf: folder.appending(path: name)) else { continue }
                    people[index].photoData = data
                }
            }
            attach(&snapshot.people)
            if var owners = snapshot.accountVoicePeople {
                attach(&owners)
                snapshot.accountVoicePeople = owners
            }
        }
        snapshot.photoFiles = nil
        try? allowBackgroundAccess(at: url)
        return snapshot
    }

    /// Existing libraries also need to reopen while locked after the first unlock.
    private static func allowBackgroundAccess(at url: URL) throws {
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try FileManager.default.setAttributes(attributes, ofItemAtPath: url.path)
        let folder = url.deletingLastPathComponent().appending(path: photoFolder)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where isPhotoName(name) {
            try FileManager.default.setAttributes(attributes, ofItemAtPath: folder.appending(path: name).path)
        }
    }

    /// Writes photos first, then the library file, then removes photos nobody references.
    func write(to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        let folder = directory.appending(path: Self.photoFolder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var stored = self
        var files: [String: String] = [:]
        func detach(_ people: inout [PersonProfile]) throws {
            for index in people.indices {
                guard let data = people[index].photoData else { continue }
                let name = Self.photoName(for: data)
                let target = folder.appending(path: name)
                if !FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                }
                files[people[index].id.uuidString] = name
                people[index].photoData = nil
            }
        }
        try detach(&stored.people)
        if var owners = stored.accountVoicePeople {
            try detach(&owners)
            stored.accountVoicePeople = owners
        }
        stored.version = Self.currentVersion
        stored.photoFiles = files.isEmpty ? nil : files
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(stored).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let referenced = Set(files.values)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where Self.isPhotoName(name) && !referenced.contains(name) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// Content addressed, so an unchanged photo is never rewritten.
    static func photoName(for data: Data) -> String {
        "photo-" + SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func isPhotoName(_ name: String) -> Bool {
        name.hasPrefix("photo-") && name.count == 38 && name.dropFirst(6).allSatisfy(\.isHexDigit)
    }

}

/// Saves people libraries away from the main thread.
/// Changes arriving within a short window are coalesced into one write of the latest state.
/// Pending writes are finished before the app moves to the background or terminates,
/// and before another store opens the same file.
nonisolated final class PeopleStoreWriter: Sendable {
    static let shared = PeopleStoreWriter()

    typealias Report = @Sendable (Bool) -> Void
    private struct Job: Sendable {
        var snapshot: PeopleStoreSnapshot
        var report: Report
    }
    private struct State: Sendable {
        var jobs: [URL: Job] = [:]
        var scheduled: Set<URL> = []
    }

    private let queue = DispatchQueue(label: "app.memina.people-store-writer", qos: .utility)
    private let state = Mutex(State())
    private let delay: DispatchTimeInterval

    init(delay: DispatchTimeInterval = .milliseconds(300), observesLifecycle: Bool = true) {
        self.delay = delay
        guard observesLifecycle else { return }
        let center = NotificationCenter.default
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.flushAll() }
        }
    }

    /// Replaces any pending snapshot for this file. The report runs on the writer queue.
    func schedule(_ snapshot: PeopleStoreSnapshot, to url: URL, report: @escaping Report) {
        let start = state.withLock { state -> Bool in
            state.jobs[url] = Job(snapshot: snapshot, report: report)
            return state.scheduled.insert(url).inserted
        }
        guard start else { return }
        queue.asyncAfter(deadline: .now() + delay) { [self] in drain(url) }
    }

    /// Writes this snapshot before returning, replacing anything pending. For the few changes that must be
    /// on disk before the caller continues, such as a voice the server already enrolled or a confirmed deletion.
    func writeNow(_ snapshot: PeopleStoreSnapshot, to url: URL) -> Bool {
        queue.sync {
            let pending = state.withLock { $0.jobs.removeValue(forKey: url) }
            do {
                try snapshot.write(to: url)
                return true
            } catch {
                // The older pending state stays queued, so a later write still reaches the disk
                if let pending { state.withLock { if $0.jobs[url] == nil { $0.jobs[url] = pending } } }
                return false
            }
        }
    }

    /// Blocks until this file holds the latest scheduled snapshot.
    func flush(_ url: URL) {
        queue.sync { drain(url) }
    }

    func flushAll() {
        queue.sync {
            for url in state.withLock({ Array($0.jobs.keys) }) { drain(url) }
        }
    }

    func hasPendingWrite(for url: URL) -> Bool {
        state.withLock { $0.jobs[url] != nil }
    }

    private func drain(_ url: URL) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let job = state.withLock({ state -> Job? in
            state.scheduled.remove(url)
            return state.jobs.removeValue(forKey: url)
        }) else { return }
        do {
            try job.snapshot.write(to: url)
            job.report(true)
        } catch {
            // Keep the snapshot for the next flush unless a newer one already replaced it
            state.withLock { state in
                if state.jobs[url] == nil { state.jobs[url] = job }
            }
            job.report(false)
        }
    }
}
