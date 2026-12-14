import Foundation

/// Writes band audio to disk as packets arrive, so a long take never sits in memory and a take
/// interrupted by a crash or by iOS ending the app can be recovered on the next launch.
///
/// Packets are ordered per streaming run: the band restarts its sequence at zero for every
/// `start_adpcm`, a missing number becomes silence to keep time intact, and a packet far from the
/// expected number is dropped instead of turning into minutes of silence.
///
/// One recording owns the recorder at a time; finishing hands it to a background task.
nonisolated final class BandRecorder: @unchecked Sendable {
    /// Lets a later launch return a partly written take to the capture journal that started it.
    struct Marker: Codable, Equatable, Sendable {
        /// Path of the capture journal that owns the take.
        let journal: String
        let startedAt: Date
        let timeZoneID: String
        let ownerPersonID: UUID?
        let ownerVoiceIDs: [UUID]
    }

    /// About 10 s of packets. A longer gap is silence only when the stream itself continues there.
    static let maximumGapPackets = 340
    /// Consecutive in-order packets that confirm a jump in the sequence is real.
    static let resyncPackets = 3
    static let markerExtension = "recording"
    private static let flushBytes = 32 * 1024

    let url: URL
    private var handle: FileHandle?
    private var buffer = Data()
    private(set) var sampleCount = 0
    private(set) var lostPackets = 0
    private(set) var segmentLostPackets = 0
    private(set) var droppedPackets = 0
    private var expected: UInt32 = 0
    private var far: (sequence: UInt32, count: Int)?

    var duration: TimeInterval { Double(sampleCount) / Double(BandAudioFormat.sampleRate) }
    var markerURL: URL { Self.markerURL(for: url) }

    init(url: URL, marker: Marker?) throws {
        self.url = url
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard manager.createFile(atPath: url.path, contents: BandAudioFormat.waveHeader(dataBytes: 0),
                                 attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            if let marker {
                // The audio keeps writing while the iPhone is locked, so the files are readable after first unlock.
                try JSONEncoder().encode(marker).write(to: markerURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            self.handle = handle
        } catch {
            try? manager.removeItem(at: url)
            try? manager.removeItem(at: markerURL)
            throw error
        }
    }

    /// Adds one decoded packet. Returns false when the packet is dropped as stale or out of range.
    @discardableResult
    func append(sequence: UInt32, samples: [Int16]) throws -> Bool {
        if sequence < expected {
            droppedPackets += 1
            return false
        }
        let gap = Int(sequence - expected)
        if gap > Self.maximumGapPackets {
            // A stale or corrupt number would otherwise allocate hours of silence.
            if let run = far, run.sequence &+ 1 == sequence { far = (sequence, run.count + 1) } else { far = (sequence, 1) }
            guard let run = far, run.count >= Self.resyncPackets else {
                droppedPackets += 1
                return false
            }
            // The stream really jumped. Keep time close without inventing more than the cap.
            // The packets before this one were already counted as dropped.
            far = nil
            appendSilence(packets: Self.maximumGapPackets)
            lostPackets += Self.maximumGapPackets; segmentLostPackets += Self.maximumGapPackets
        } else {
            far = nil
            if gap > 0 {
                appendSilence(packets: gap)
                lostPackets += gap; segmentLostPackets += gap
            }
        }
        samples.withUnsafeBufferPointer { pointer in
            for sample in pointer { withUnsafeBytes(of: sample.littleEndian) { buffer.append(contentsOf: $0) } }
        }
        sampleCount += samples.count
        expected = sequence &+ 1
        if buffer.count >= Self.flushBytes { try flush() }
        return true
    }

    /// Each start command restarts the sequence at zero, so a pause closes the current run.
    func closeSegment() throws {
        expected = 0
        far = nil
        segmentLostPackets = 0
        try flush()
    }

    /// Writes the final header and removes the recovery marker. Runs off the main thread.
    func finish() throws -> RecordedAudio {
        try flush()
        guard let handle else { throw CocoaError(.fileWriteUnknown) }
        self.handle = nil
        defer { try? handle.close() }
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: BandAudioFormat.waveHeader(dataBytes: sampleCount * 2))
        try handle.synchronize()
        try? FileManager.default.removeItem(at: markerURL)
        return RecordedAudio(filename: url.lastPathComponent, duration: duration)
    }

    /// Removes the take, for a start that never received audio.
    func discard() {
        try? handle?.close()
        handle = nil
        buffer = Data()
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: markerURL)
    }

    private func appendSilence(packets: Int) {
        let samples = packets * BandAudioFormat.samplesPerPacket
        buffer.append(Data(count: samples * 2))
        sampleCount += samples
    }

    private func flush() throws {
        guard !buffer.isEmpty, let handle else { return }
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    static func markerURL(for url: URL) -> URL { url.appendingPathExtension(markerExtension) }

    // MARK: Recovery

    struct Recovered: Sendable {
        let audio: RecordedAudio
        let marker: Marker
    }

    /// Finds takes of this journal that never finished, repairs their header from the bytes on disk
    /// and keeps the marker until the repaired take is durably listed. Empty takes are deleted.
    static func recover(journal: String, in directory: URL) -> [Recovered] {
        let manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(atPath: directory.path) else { return [] }
        var recovered: [Recovered] = []
        for name in names where name.hasSuffix(".wav." + markerExtension) {
            let markerURL = directory.appending(path: name)
            guard let data = try? Data(contentsOf: markerURL),
                  let marker = try? JSONDecoder().decode(Marker.self, from: data),
                  marker.journal == journal else { continue }
            let audioURL = markerURL.deletingPathExtension()
            let attributes: [FileAttributeKey: Any]
            do {
                attributes = try manager.attributesOfItem(atPath: audioURL.path)
            } catch let error as CocoaError {
                if error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
                    try? manager.removeItem(at: markerURL)
                }
                continue
            } catch {
                continue
            }
            guard let size = (attributes[.size] as? NSNumber)?.intValue else { continue }
            let dataBytes = max(0, size - BandAudioFormat.headerSize) / 2 * 2
            guard dataBytes > 0 else {
                try? manager.removeItem(at: audioURL)
                try? manager.removeItem(at: markerURL)
                continue
            }
            do {
                let handle = try FileHandle(forWritingTo: audioURL)
                defer { try? handle.close() }
                try handle.truncate(atOffset: UInt64(BandAudioFormat.headerSize + dataBytes))
                try handle.seek(toOffset: 0)
                try handle.write(contentsOf: BandAudioFormat.waveHeader(dataBytes: dataBytes))
                try handle.synchronize()
                let duration = Double(dataBytes / 2) / Double(BandAudioFormat.sampleRate)
                recovered.append(Recovered(audio: RecordedAudio(filename: audioURL.lastPathComponent, duration: duration), marker: marker))
            } catch {
                // Keep both files for a later launch rather than lose the audio.
                continue
            }
        }
        return recovered.sorted { $0.marker.startedAt < $1.marker.startedAt }
    }

    @concurrent static func recoverInBackground(journal: String, in directory: URL,
                                               commit: @MainActor @Sendable ([Recovered]) -> Bool) async {
        guard !Task.isCancelled else { return }
        let takes = recover(journal: journal, in: directory)
        guard !takes.isEmpty, !Task.isCancelled, await commit(takes) else { return }
        completeRecovery(takes, in: directory)
    }

    /// Call only after the capture journal has accounted for these recordings.
    static func completeRecovery(_ takes: [Recovered], in directory: URL) {
        for take in takes {
            let audioURL = directory.appending(path: take.audio.filename)
            try? FileManager.default.removeItem(at: markerURL(for: audioURL))
        }
    }
}
