import Foundation
import Testing
@testable import Memina

struct BandAudioFormatTests {
    private func packet(sequence: UInt32, predictor: Int16, index: UInt8, nibbles: [UInt8]) -> Data {
        var data = Data()
        withUnsafeBytes(of: sequence.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: predictor.littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: [index, 0] + nibbles)
        return data
    }

    @Test func decodesIMAAdpcmLowNibbleFirstLikeTheBenchReceiver() throws {
        // Expected values come from decode_adpcm_packet in the ESP32 bench reference decoder.
        let decoded = try #require(BandAudioFormat.decode(packet(sequence: 7, predictor: 100, index: 10, nibbles: [0x07, 0x8F, 0x34])))
        #expect(decoded.sequence == 7)
        #expect(decoded.samples == [134, 139, 71, 61, 143, 220])
    }

    @Test func clampsPredictorAndRejectsShortPackets() throws {
        let decoded = try #require(BandAudioFormat.decode(packet(sequence: 0, predictor: 32_760, index: 88, nibbles: [0x77])))
        #expect(decoded.samples.allSatisfy { $0 == 32_767 })
        #expect(BandAudioFormat.decode(Data([1, 2, 3])) == nil)
    }

    @Test func waveHeaderDescribes16kHzMonoPCM() {
        let header = BandAudioFormat.waveHeader(dataBytes: 4)
        #expect(header.count == BandAudioFormat.headerSize)
        #expect(String(decoding: header.prefix(4), as: UTF8.self) == "RIFF")
        #expect(header[24] == 0x80 && header[25] == 0x3E)
        #expect(Array(header[4..<8]) == [40, 0, 0, 0])
        #expect(Array(header[40..<44]) == [4, 0, 0, 0])
    }
}

/// BandRecorder writes to a temporary folder; nothing here touches real recordings.
struct BandRecorderTests {
    private let packet = [Int16](repeating: 5, count: BandAudioFormat.samplesPerPacket)
    private let marker = BandRecorder.Marker(journal: "/tmp/journal.json", startedAt: Date(timeIntervalSince1970: 1_790_000_000),
                                             timeZoneID: "Europe/Moscow", ownerPersonID: nil, ownerVoiceIDs: [])

    private func folder() throws -> URL {
        let url = TemporaryDirectory.unique("band-recorder")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func samples(in url: URL) throws -> [Int16] {
        let data = try Data(contentsOf: url).dropFirst(BandAudioFormat.headerSize)
        return stride(from: data.startIndex, to: data.endIndex, by: 2).map {
            Int16(littleEndian: Int16(bitPattern: UInt16(data[$0]) | UInt16(data[$0 + 1]) << 8))
        }
    }

    @Test func writesPacketsToDiskWhileRecordingAndFixesTheHeaderAtFinish() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "take.wav")
        let recorder = try BandRecorder(url: url, marker: marker)
        #expect(FileManager.default.fileExists(atPath: recorder.markerURL.path))
        for sequence in 0..<40 { #expect(try recorder.append(sequence: UInt32(sequence), samples: packet)) }
        // Audio reaches the file before the take ends, so a long take never waits in memory.
        let written = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        #expect(written > BandAudioFormat.headerSize + 30 * packet.count * 2)
        let audio = try recorder.finish()
        #expect(audio.filename == "take.wav")
        #expect(abs(audio.duration - Double(40 * packet.count) / 16_000) < 0.0001)
        #expect(try samples(in: url).count == 40 * packet.count)
        #expect(Array(try Data(contentsOf: url)[40..<44]) == withUnsafeBytes(of: UInt32(40 * packet.count * 2).littleEndian) { Array($0) })
        #expect(!FileManager.default.fileExists(atPath: recorder.markerURL.path))
    }

    @Test func shortGapsBecomeSilenceAndStaleOrFarPacketsAreDropped() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try BandRecorder(url: directory.appending(path: "gaps.wav"), marker: nil)
        #expect(try recorder.append(sequence: 0, samples: packet))
        #expect(try recorder.append(sequence: 2, samples: packet))
        #expect(recorder.lostPackets == 1)
        // An old number arriving late never rewinds the take.
        #expect(try !recorder.append(sequence: 1, samples: packet))
        // A corrupt number far ahead would mean hours of silence; it is dropped.
        #expect(try !recorder.append(sequence: 90_000, samples: packet))
        #expect(try recorder.append(sequence: 3, samples: packet))
        #expect(recorder.droppedPackets == 2)
        #expect(recorder.lostPackets == 1)
        let audio = try recorder.finish()
        let values = try samples(in: directory.appending(path: audio.filename))
        #expect(values.count == 4 * packet.count)
        #expect(values[packet.count] == 0 && values[2 * packet.count] == 5)
    }

    @Test func aRealJumpInTheStreamIsFollowedWithCappedSilence() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try BandRecorder(url: directory.appending(path: "jump.wav"), marker: nil)
        #expect(try recorder.append(sequence: 0, samples: packet))
        let jump: UInt32 = 5_000
        #expect(try !recorder.append(sequence: jump, samples: packet))
        #expect(try !recorder.append(sequence: jump + 1, samples: packet))
        #expect(try recorder.append(sequence: jump + 2, samples: packet))
        #expect(recorder.lostPackets == BandRecorder.maximumGapPackets)
        #expect(recorder.droppedPackets == BandRecorder.resyncPackets - 1)
        #expect(try recorder.append(sequence: jump + 3, samples: packet))
        #expect(recorder.sampleCount == (3 + BandRecorder.maximumGapPackets) * packet.count)
        recorder.discard()
    }

    @Test func eachStreamingRunRestartsAtZeroAndCountsItsOwnLosses() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try BandRecorder(url: directory.appending(path: "runs.wav"), marker: nil)
        #expect(try recorder.append(sequence: 0, samples: packet))
        #expect(try recorder.append(sequence: 3, samples: packet))
        #expect(recorder.segmentLostPackets == 2)
        try recorder.closeSegment()
        #expect(recorder.segmentLostPackets == 0)
        #expect(try recorder.append(sequence: 0, samples: [9]))
        #expect(recorder.lostPackets == 2)
        let audio = try recorder.finish()
        let values = try samples(in: directory.appending(path: audio.filename))
        #expect(values.count == 4 * packet.count + 1)
        #expect(values.last == 9)
    }

    @Test func anUnfinishedTakeIsRecoveredForItsOwnJournalOnly() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try BandRecorder(url: directory.appending(path: "crash.wav"), marker: marker)
        for sequence in 0..<5 { try recorder.append(sequence: UInt32(sequence), samples: packet) }
        try recorder.closeSegment()  // flushes, as a pause or the periodic flush would
        // Another journal's take and an empty take.
        let other = BandRecorder.Marker(journal: "/tmp/other.json", startedAt: .now, timeZoneID: "UTC", ownerPersonID: nil, ownerVoiceIDs: [])
        let foreign = try BandRecorder(url: directory.appending(path: "foreign.wav"), marker: other)
        try foreign.append(sequence: 0, samples: packet); try foreign.closeSegment()
        let empty = try BandRecorder(url: directory.appending(path: "empty.wav"), marker: marker)
        _ = empty

        let found = BandRecorder.recover(journal: marker.journal, in: directory)
        #expect(found.count == 1)
        let take = try #require(found.first)
        #expect(take.audio.filename == "crash.wav")
        #expect(take.marker == marker)
        #expect(abs(take.audio.duration - Double(5 * packet.count) / 16_000) < 0.0001)
        #expect(try samples(in: directory.appending(path: "crash.wav")).count == 5 * packet.count)
        #expect(FileManager.default.fileExists(atPath: recorder.markerURL.path))
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "empty.wav").path))
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: "foreign.wav.recording").path))
        BandRecorder.completeRecovery(found, in: directory)
        #expect(!FileManager.default.fileExists(atPath: recorder.markerURL.path))
        #expect(BandRecorder.recover(journal: marker.journal, in: directory).isEmpty)
    }
}
