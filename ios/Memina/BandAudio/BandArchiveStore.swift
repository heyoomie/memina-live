import Foundation
import CryptoKit

/// Durable, contiguous downloads. A band ACK is allowed only after the WAV and manifest are synced.
/// No pairing keys or audio leave this phone until the existing upload pipeline sends the conversation.
@MainActor
final class BandArchiveStore {
    struct Entry: Codable, Equatable {
        let id: UInt32
        let frames: UInt32
        let unix: UInt32
        let end: UInt32
        let boot: UInt32
        let up: UInt32
        var duration: Double { Double(frames) * 472 / 16_000 }
        init?(_ fields: [UInt32]) {
            guard fields.count >= 3, fields[0] > 0, fields[1] > 0, fields[1] <= 25_000 else { return nil }
            id = fields[0]; frames = fields[1]; unix = fields[2]
            end = fields.count > 3 ? fields[3] : 0
            boot = fields.count > 4 ? fields[4] : 0
            up = fields.count > 5 ? fields[5] : 0
        }
        func key(band: UUID) -> String {
            let value = "\(band.uuidString):\(boot):\(id):\(up):\(frames)"
            return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }
    struct Piece: Codable {
        let key: String
        let band: UUID
        let entry: Entry
        let receivedAt: Date
        var startedAt: Date?
        var complete = false
        var conversation: UUID?
    }
    struct Conversation: Codable, Identifiable {
        let id: UUID
        let keys: [String]
        let filename: String
        let duration: Double
        let startedAt: Date
        let timeEstimated: Bool
        var delivered = false
    }
    private struct Manifest: Codable {
        var pieces: [String: Piece] = [:]
        var conversations: [Conversation] = []
        var boots: [String: Double] = [:]
    }
    private let directory: URL
    private let recordings: URL
    private var manifest: Manifest
    private var handle: FileHandle?
    private var currentKey: String?
    private(set) var receivedFrames: UInt32 = 0
    var pendingConversations: [Conversation] { manifest.conversations.filter { !$0.delivered } }

    init(directory: URL, recordings: URL) throws {
        self.directory = directory; self.recordings = recordings
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        try FileManager.default.createDirectory(at: recordings, withIntermediateDirectories: true)
        let url = directory.appending(path: "manifest.json")
        // A locked or damaged journal must never be replaced with an empty one.
        if FileManager.default.fileExists(atPath: url.path) {
            manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        } else { manifest = Manifest() }
    }

    func learnClock(band: UUID, boot: UInt32, up: UInt32, unix: Double) throws {
        guard boot > 0, unix > 1_600_000_000, unix.isFinite else { return }
        let key = "\(band.uuidString):\(boot)"
        if manifest.boots[key] == nil { manifest.boots[key] = unix - Double(up) }
        for (key, var piece) in manifest.pieces where piece.band == band && piece.entry.boot == boot && piece.startedAt == nil {
            piece.startedAt = Date(timeIntervalSince1970: manifest.boots["\(band.uuidString):\(boot)"]! + Double(piece.entry.up))
            manifest.pieces[key] = piece
        }
        try save()
    }

    /// Returns the first missing frame, including after a process or phone restart.
    func begin(_ entry: Entry, band: UUID, now: Date = .now) throws -> UInt32 {
        try pause()
        let key = entry.key(band: band)
        if entry.unix > 1_600_000_000 { try learnClock(band: band, boot: entry.boot, up: entry.up, unix: Double(entry.unix)) }
        if manifest.pieces[key] == nil {
            let offset = manifest.boots["\(band.uuidString):\(entry.boot)"]
            let date = entry.unix > 1_600_000_000 ? Date(timeIntervalSince1970: Double(entry.unix))
                : offset.map { Date(timeIntervalSince1970: $0 + Double(entry.up)) }
            manifest.pieces[key] = Piece(key: key, band: band, entry: entry, receivedAt: now, startedAt: date)
            try save()
        }
        let url = pieceURL(key)
        if !FileManager.default.fileExists(atPath: url.path) {
            try BandAudioFormat.waveHeader(dataBytes: 0).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        let file = try FileHandle(forUpdating: url)
        let size = try file.seekToEnd()
        guard size >= 44, size <= 44 + UInt64(entry.frames) * 944 else { try file.close(); throw CocoaError(.fileReadCorruptFile) }
        let count = UInt32((size - 44) / 944)
        try file.truncate(atOffset: 44 + UInt64(count) * 944)
        try file.seekToEnd()
        handle = file; currentKey = key; receivedFrames = count
        return count
    }

    func append(_ packet: Data) throws {
        guard let key = currentKey, let piece = manifest.pieces[key], let handle else { return }
        guard packet.count == 244, let decoded = BandAudioFormat.decode(packet) else { throw CocoaError(.fileReadCorruptFile) }
        // Never fill a lost frame with silence: request it again at the end of this pull.
        guard decoded.sequence == receivedFrames, receivedFrames < piece.entry.frames else { return }
        var pcm = Data(capacity: 944)
        for sample in decoded.samples {
            var little = sample.littleEndian
            withUnsafeBytes(of: &little) { pcm.append(contentsOf: $0) }
        }
        guard pcm.count == 944 else { throw CocoaError(.fileReadCorruptFile) }
        try handle.write(contentsOf: pcm)
        receivedFrames += 1
    }

    /// False means a missing frame or an unavailable file; the caller must not send ACK.
    func finish(id: UInt32, frames: UInt32) throws -> Bool {
        guard let key = currentKey, var piece = manifest.pieces[key], let handle,
              id == piece.entry.id, frames == piece.entry.frames, receivedFrames == frames else { return false }
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: BandAudioFormat.waveHeader(dataBytes: Int(frames) * 944))
        try handle.synchronize()
        piece.complete = true
        manifest.pieces[key] = piece
        try save()
        try pause()
        return true
    }

    func pause() throws {
        let file = handle
        handle = nil; currentKey = nil; receivedFrames = 0
        if let file { defer { try? file.close() }; try file.synchronize() }
    }

    /// Mirrors the existing phone reference: speech gaps below 3 min form one conversation,
    /// with one second of silence between pieces. Only the newest group waits for the whole queue;
    /// a later downloaded group already proves that an earlier conversation ended.
    func assemble(band: UUID, queueDrained: Bool, capturing: Bool, captureStart: Double,
                  now: Date = .now) throws {
        let pieces = manifest.pieces.values.filter { $0.band == band && $0.complete && $0.conversation == nil }
            .sorted { $0.entry.id < $1.entry.id }
        var groups: [[Piece]] = []
        for piece in pieces {
            if let last = groups.last?.last {
                let gap: Double
                if let start = piece.startedAt, let previous = last.startedAt {
                    gap = start.timeIntervalSince(previous) - last.entry.duration
                } else if piece.entry.boot == last.entry.boot, piece.entry.boot > 0 {
                    gap = Double(piece.entry.up) - Double(last.entry.up) - last.entry.duration
                } else { gap = 180 }
                if gap < 180, gap >= -2 { groups[groups.count - 1].append(piece); continue }
            }
            groups.append([piece])
        }
        for (index, group) in groups.enumerated() {
            guard let first = group.first, let last = group.last else { continue }
            let endedAt = last.startedAt?.addingTimeInterval(last.entry.duration) ?? last.receivedAt
            let speaking = capturing && (captureStart <= 0 || captureStart - endedAt.timeIntervalSince1970 < 180)
            guard index < groups.count - 1 || (queueDrained && now.timeIntervalSince(endedAt) >= 180 && !speaking) else { continue }
            let id = UUID()
            let filename = "band-\(id.uuidString.lowercased()).wav"
            let url = recordings.appending(path: filename)
            let temp = directory.appending(path: "joining.wav")
            try BandAudioFormat.waveHeader(dataBytes: 0).write(to: temp, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let output = try FileHandle(forUpdating: temp)
            var bytes = 0
            do {
                try output.seekToEnd()
                for (i, piece) in group.enumerated() {
                    if i > 0 { try output.write(contentsOf: Data(count: 32_000)); bytes += 32_000 }
                    let input = try FileHandle(forReadingFrom: pieceURL(piece.key))
                    defer { try? input.close() }
                    try input.seek(toOffset: 44)
                    while let chunk = try input.read(upToCount: 65_536), !chunk.isEmpty {
                        try output.write(contentsOf: chunk); bytes += chunk.count
                    }
                }
                try output.seek(toOffset: 0)
                try output.write(contentsOf: BandAudioFormat.waveHeader(dataBytes: bytes))
                try output.synchronize(); try output.close()
                try FileManager.default.moveItem(at: temp, to: url)
                let conversation = Conversation(id: id, keys: group.map(\.key), filename: filename,
                                                duration: Double(bytes) / 32_000,
                                                startedAt: first.startedAt ?? first.receivedAt.addingTimeInterval(-Double(bytes) / 32_000),
                                                timeEstimated: group.contains { $0.startedAt == nil })
                let previous = manifest
                manifest.conversations.append(conversation)
                for piece in group { manifest.pieces[piece.key]?.conversation = id }
                do { try save() } catch { manifest = previous; try? FileManager.default.removeItem(at: url); throw error }
            } catch { try? output.close(); throw error }
        }
    }

    func markDelivered(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        let indices = manifest.conversations.indices.filter {
            !manifest.conversations[$0].delivered && ids.contains(manifest.conversations[$0].id)
        }
        guard !indices.isEmpty else { return }
        for index in indices { manifest.conversations[index].delivered = true }
        do { try save() }
        catch {
            for index in indices { manifest.conversations[index].delivered = false }
            throw error
        }
    }

    private func pieceURL(_ key: String) -> URL { directory.appending(path: key + ".wav") }
    private func save() throws {
        let url = directory.appending(path: "manifest.json")
        try JSONEncoder().encode(manifest).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.synchronize()
    }
}
