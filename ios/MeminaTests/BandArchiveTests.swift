import Foundation
import Testing
@testable import Memina

@MainActor
struct BandArchiveTests {
    private func fixture() throws -> (URL, URL, BandArchiveStore) {
        let root = FileManager.default.temporaryDirectory.appending(path: "band-archive-test-" + UUID().uuidString)
        let audio = root.appending(path: "audio")
        return (root, audio, try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio))
    }
    private func entry(_ id: UInt32 = 1, frames: UInt32 = 2, unix: UInt32 = 1_800_000_000,
                       boot: UInt32 = 1, up: UInt32 = 10) throws -> BandArchiveStore.Entry {
        try #require(BandArchiveStore.Entry([id, frames, unix, 0, boot, up]))
    }
    private func complete(_ store: BandArchiveStore, _ entry: BandArchiveStore.Entry, band: UUID) throws {
        let from = try store.begin(entry, band: band)
        for i in from..<entry.frames { try store.append(FakeBandTransport.packet(i)) }
        #expect(try store.finish(id: entry.id, frames: entry.frames))
    }

    @Test func interruptedDownloadResumesFromDurableFrames() throws {
        let (root, audio, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID(), entry = try entry()
        #expect(try store.begin(entry, band: band) == 0)
        try store.append(FakeBandTransport.packet(0)); try store.pause()
        let reopened = try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio)
        #expect(try reopened.begin(entry, band: band) == 1)
        try reopened.append(FakeBandTransport.packet(1))
        #expect(try reopened.finish(id: entry.id, frames: 2))
    }

    @Test func holesAndWrongEndMarkersNeverAllowAcknowledgement() throws {
        let (root, _, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID(), entry = try entry(frames: 3)
        _ = try store.begin(entry, band: band)
        try store.append(FakeBandTransport.packet(0))
        try store.append(FakeBandTransport.packet(2))
        #expect(store.receivedFrames == 1)
        #expect(try !store.finish(id: entry.id, frames: 3))
        try store.append(FakeBandTransport.packet(1)); try store.append(FakeBandTransport.packet(2))
        #expect(try !store.finish(id: 999, frames: 3))
        #expect(try !store.finish(id: entry.id, frames: 0))
        #expect(try store.finish(id: entry.id, frames: 3))
    }

    @Test func incompleteTrailingWriteIsTruncatedOnResume() throws {
        let (root, audio, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID(), entry = try entry()
        _ = try store.begin(entry, band: band)
        try store.append(FakeBandTransport.packet(0)); try store.pause()
        let url = root.appending(path: "archive/" + entry.key(band: band) + ".wav")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(count: 127)); try handle.close()
        let reopened = try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio)
        #expect(try reopened.begin(entry, band: band) == 1)
        try reopened.pause()
        #expect(try Data(contentsOf: url).count == 44 + 944)
    }

    @Test func savedCopySurvivesAnAckLostDuringDisconnect() throws {
        let (root, audio, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID(), entry = try entry()
        try complete(store, entry, band: band)
        let reopened = try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio)
        // A zero-payload pull from the end lets the firmware accept another ACK after its reboot.
        #expect(try reopened.begin(entry, band: band) == entry.frames)
        #expect(try reopened.finish(id: entry.id, frames: entry.frames))
        try reopened.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0,
                              now: Date(timeIntervalSince1970: 1_800_000_400))
        #expect(reopened.pendingConversations.count == 1)
    }

    @Test func allQueuePagesAndSpeechGapAreRequiredBeforeImport() throws {
        let (root, _, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(), band: band)
        let now = Date(timeIntervalSince1970: 1_800_000_400)
        try store.assemble(band: band, queueDrained: false, capturing: false, captureStart: 0, now: now)
        #expect(store.pendingConversations.isEmpty)
        try store.assemble(band: band, queueDrained: true, capturing: true, captureStart: 1_800_000_050, now: now)
        #expect(store.pendingConversations.isEmpty)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0, now: now)
        #expect(store.pendingConversations.count == 1)
    }

    @Test func adjacentPiecesBecomeOneConversationWithoutDuplicatesAfterRelaunch() throws {
        let (root, audio, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(), band: band)
        try complete(store, try entry(2, unix: 1_800_000_010, up: 20), band: band)
        let now = Date(timeIntervalSince1970: 1_800_000_400)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0, now: now)
        let talk = try #require(store.pendingConversations.first)
        #expect(talk.keys.count == 2)
        #expect(abs(talk.duration - (4 * 472.0 / 16_000 + 1)) < 0.0001)
        #expect(try Data(contentsOf: audio.appending(path: talk.filename)).count == 44 + 4 * 944 + 32_000)
        try store.markDelivered([talk.id])
        let reopened = try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio)
        try reopened.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0, now: now)
        #expect(reopened.pendingConversations.isEmpty)
    }

    @Test func earlierConversationCanBeImportedWhileNewestQueueIsStillDownloading() throws {
        let (root, _, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(), band: band)
        try complete(store, try entry(2, unix: 1_800_000_400, up: 410), band: band)
        try store.assemble(band: band, queueDrained: false, capturing: false, captureStart: 0,
                           now: Date(timeIntervalSince1970: 1_800_000_900))
        #expect(store.pendingConversations.count == 1)
        #expect(store.pendingConversations.first?.keys.count == 1)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0,
                           now: Date(timeIntervalSince1970: 1_800_000_900))
        #expect(store.pendingConversations.count == 2)
    }

    @Test func unknownOldBootTimeIsMarkedEstimatedInsteadOfInventedAsExact() throws {
        let (root, _, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(unix: 0, boot: 42), band: band)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0,
                           now: .now.addingTimeInterval(200))
        #expect(try #require(store.pendingConversations.first).timeEstimated)
    }

    @Test func currentBootClockRecoversTimeOfOfflinePieces() throws {
        let (root, _, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(unix: 0, boot: 42, up: 10), band: band)
        try store.learnClock(band: band, boot: 42, up: 100, unix: 1_800_000_100)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0,
                           now: Date(timeIntervalSince1970: 1_800_000_500))
        let talk = try #require(store.pendingConversations.first)
        #expect(!talk.timeEstimated)
        #expect(talk.startedAt.timeIntervalSince1970 == 1_800_000_010)
    }

    @Test func unreadableManifestIsNotOverwritten() throws {
        let (root, audio, _) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appending(path: "archive/manifest.json")
        let broken = Data("unreadable".utf8)
        try broken.write(to: path)
        #expect(throws: (any Error).self) { try BandArchiveStore(directory: root.appending(path: "archive"), recordings: audio) }
        #expect(try Data(contentsOf: path) == broken)
    }

    @Test func archiveImportIsIdempotentAndDoesNotReplaceActiveReview() throws {
        let (root, audio, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let band = UUID()
        try complete(store, try entry(), band: band)
        try store.assemble(band: band, queueDrained: true, capturing: false, captureStart: 0,
                           now: Date(timeIntervalSince1970: 1_800_000_400))
        let talk = try #require(store.pendingConversations.first)
        let model = ConversationCaptureModel(directory: root.appending(path: "journal"), recordingsDirectory: audio)
        #expect(model.acceptRecording(RecordedAudio(filename: "manual.wav", duration: 2), startedAt: .now, owner: nil))
        let original = model.pending?.id
        let second = BandArchiveStore.Conversation(id: UUID(), keys: [], filename: "second.wav",
            duration: talk.duration, startedAt: talk.startedAt, timeEstimated: false)
        try FileManager.default.copyItem(at: audio.appending(path: talk.filename), to: audio.appending(path: second.filename))
        let missing = BandArchiveStore.Conversation(id: UUID(), keys: [], filename: "missing.wav",
            duration: talk.duration, startedAt: talk.startedAt, timeEstimated: false)
        let batch = [talk, missing, second, talk]
        let expectedIDs = Set([talk.id, second.id])
        #expect(model.importBandConversations(batch) == expectedIDs)
        #expect(model.importBandConversations(batch) == expectedIDs)
        #expect(model.pending?.id == original)
        let reopened = ConversationCaptureModel(directory: root.appending(path: "journal"), recordingsDirectory: audio)
        #expect(reopened.pending?.id == original)
        #expect(reopened.waiting.map(\.requestID) == [talk.id, second.id])
        #expect(reopened.waiting.compactMap(\.bandArchiveID) == [talk.id, second.id])
    }
}
