import Foundation
import Testing
@testable import Memina

/// A band without Bluetooth. Each stage answers at once unless the test holds it back, so the
/// link and AudioService run their real logic without CoreBluetooth or a physical band.
@MainActor
final class FakeBandTransport: BandTransport {
    enum Stage { case scan, connect, discover, subscribe, start }
    var onEvent: ((BandTransportEvent) -> Void)?
    var radio: BandRadio = .unknown
    /// The radio reported when the link activates CoreBluetooth.
    var radioOnActivate: BandRadio = .poweredOn
    /// A stage that never answers, to test its timeout.
    var silent: Stage?
    var connectedBand = false
    var acceptsWrites = true
    private(set) var writes: [BandCommand] = []
    private(set) var disconnects = 0
    private(set) var scans = 0

    func activate() { if radio == .unknown { set(radio: radioOnActivate) } }
    func set(radio next: BandRadio) { radio = next; onEvent?(.radio(next)) }
    func adoptKnownBand() -> Bool { connectedBand }
    func scan() { scans += 1; if silent != .scan { onEvent?(.found(rssi: -50)) } }
    func stopScan() {}
    func connect() { if silent != .connect { onEvent?(.connected) } }
    func discoverAudio() { if silent != .discover { onEvent?(.audioService(found: true)) } }
    func subscribe() { if silent != .subscribe { onEvent?(.subscribed(true)) } }
    func write(_ command: BandCommand) -> Bool {
        guard acceptsWrites else { return false }
        writes.append(command)
        if !(command == .start && silent == .start) { onEvent?(.wrote(command, success: true)) }
        return true
    }
    func disconnect() { disconnects += 1 }
    func send(_ event: BandTransportEvent) { onEvent?(event) }

    /// Sends `count` packets of a steady tone, numbered from `first`.
    func stream(_ count: Int, from first: UInt32 = 0, skipping: Set<UInt32> = []) {
        for sequence in first..<(first + UInt32(count)) where !skipping.contains(sequence) {
            onEvent?(.packet(Self.packet(sequence)))
        }
    }

    static func packet(_ sequence: UInt32) -> Data {
        var data = Data()
        withUnsafeBytes(of: sequence.littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: [0, 0, 20, 0])
        data.append(contentsOf: [UInt8](repeating: 0x31, count: BandAudioFormat.samplesPerPacket / 2))
        return data
    }
}

private let quick = BandAudioLink.Timeouts(scan: .milliseconds(80), connect: .milliseconds(80), discover: .milliseconds(80),
                                           subscribe: .milliseconds(80), start: .milliseconds(80))

@MainActor
private func waitUntil(_ timeout: Duration = .seconds(3), sourceLocation: SourceLocation = #_sourceLocation,
                       _ condition: () -> Bool) async throws {
    #expect(await eventually(within: timeout, condition), "Timed out", sourceLocation: sourceLocation)
}

@Suite(.serialized)
@MainActor
struct BandAudioLinkTests {
    @Test func savedBandReconnectsAfterDisconnectWithoutAdvertising() {
        let transport = FakeBandTransport()
        transport.connectedBand = true // Represents an available saved identifier, not a live link.
        transport.silent = .scan // The paired band no longer advertises its service UUID.
        let link = BandAudioLink(transport: transport, timeouts: quick)
        link.startStreaming()
        #expect(link.phase == .streaming)
        link.disconnect()
        link.startStreaming()
        #expect(link.phase == .streaming)
        #expect(transport.scans == 0)
        #expect(transport.writes.filter { $0 == .start }.count == 2)
    }

    @Test func unavailableSavedBandTimesOutWithoutScanningForAnotherBand() async throws {
        let transport = FakeBandTransport()
        transport.connectedBand = true
        transport.silent = .connect
        let link = BandAudioLink(transport: transport, timeouts: quick)
        link.startStreaming()
        try await waitUntil { link.phase == .failed(.notFound) }
        #expect(transport.scans == 0)
        transport.silent = nil
        link.startStreaming()
        #expect(link.phase == .streaming)
    }

    @Test func savedIdentifierSurvivesNewStoreInstances() throws {
        let suite = "memina-band-reconnect-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = BandPeripheralStore(defaults: defaults)
        #expect(original.identifier == nil)
        let identifier = UUID()
        original.remember(identifier)
        let reopened = BandPeripheralStore(defaults: try #require(UserDefaults(suiteName: suite)))
        #expect(reopened.identifier == identifier)
    }

    @Test func stagesRunInOrderAndOnlyTheStartReplyStartsTheStream() {
        let transport = FakeBandTransport()
        transport.silent = .start
        let link = BandAudioLink(transport: transport, timeouts: quick)
        var phases: [BandAudioLink.Phase] = []
        var streaming = 0, packets = 0
        link.onPhase = { phases.append($0) }
        link.onStreaming = { streaming += 1 }
        link.onPacket = { _ in packets += 1 }
        link.startStreaming()
        #expect(phases == [.scanning, .connecting, .discovering, .subscribing, .ready, .starting])
        #expect(transport.writes == [.start])
        transport.stream(3)
        #expect(packets == 0)
        #expect(link.phase == .starting)
        transport.send(.wrote(.start, success: true))
        #expect(link.phase == .streaming)
        #expect(streaming == 1)
        transport.stream(3)
        #expect(packets == 3)
    }

    @Test(arguments: [(FakeBandTransport.Stage.scan, BandAudioLink.Failure.notFound),
                      (.connect, .notFound), (.discover, .noResponse), (.subscribe, .noResponse), (.start, .noResponse)])
    func everyStageHasItsOwnTimeout(stage: FakeBandTransport.Stage, failure: BandAudioLink.Failure) async throws {
        let transport = FakeBandTransport()
        transport.silent = stage
        let link = BandAudioLink(transport: transport, timeouts: quick)
        var failures: [BandAudioLink.Failure] = []
        link.onFailure = { failures.append($0) }
        link.startStreaming()
        try await waitUntil { !failures.isEmpty }
        #expect(failures == [failure])
        #expect(link.phase == .failed(failure))
        #expect(transport.disconnects >= 1)
        // A failed link starts clean on the next attempt.
        transport.silent = nil
        link.startStreaming()
        #expect(link.phase == .streaming)
    }

    @Test func bluetoothOffOrDeniedFailsAtOnceAndOffersTheIPhone() {
        for (radio, failure) in [(BandRadio.poweredOff, BandAudioLink.Failure.bluetoothOff), (.unauthorized, .unauthorized)] {
            let transport = FakeBandTransport()
            transport.radioOnActivate = radio
            let link = BandAudioLink(transport: transport, timeouts: quick)
            var failures: [BandAudioLink.Failure] = []
            link.onFailure = { failures.append($0) }
            link.startStreaming()
            #expect(failures == [failure])
            #expect(failure.offersPhone)
            #expect(transport.scans == 0)
        }
        #expect(!BandAudioLink.Failure.disconnected.offersPhone)
    }

    @Test func powerCycleWhileStreamingResetsTheLinkAndAStartWorksAgain() {
        let transport = FakeBandTransport()
        let link = BandAudioLink(transport: transport, timeouts: quick)
        var failures: [BandAudioLink.Failure] = []
        link.onFailure = { failures.append($0) }
        link.startStreaming()
        #expect(link.phase == .streaming)
        let disconnects = transport.disconnects
        transport.set(radio: .poweredOff)
        #expect(failures == [.bluetoothOff])
        #expect(!link.phase.isConnected)
        #expect(transport.disconnects == disconnects + 1)
        transport.set(radio: .poweredOn)
        #expect(link.phase == .failed(.bluetoothOff))
        link.startStreaming()
        #expect(link.phase == .streaming)
    }

    @Test func aQuickPauseAndResumeWaitsForTheReplyToTheLatestStart() {
        let transport = FakeBandTransport()
        transport.silent = .start
        let link = BandAudioLink(transport: transport, timeouts: quick)
        link.startStreaming()
        #expect(link.phase == .starting)
        link.stopStreaming()
        #expect(link.phase == .ready)
        link.startStreaming()
        #expect(transport.writes == [.start, .stop, .start])
        // Replies come in write order: the first start, then stop, then the second start.
        transport.send(.wrote(.start, success: true))
        #expect(link.phase == .starting)
        transport.send(.wrote(.stop, success: true))
        #expect(link.phase == .starting)
        transport.send(.wrote(.start, success: true))
        #expect(link.phase == .streaming)
    }

    @Test func aDropDuringATakeIsADisconnectAndDuringSetupIsNotFound() {
        let transport = FakeBandTransport()
        let link = BandAudioLink(transport: transport, timeouts: quick)
        var failures: [BandAudioLink.Failure] = []
        link.onFailure = { failures.append($0) }
        link.startStreaming()
        transport.send(.disconnected(error: nil))
        #expect(failures == [.disconnected])

        let setup = FakeBandTransport()
        setup.silent = .subscribe
        let other = BandAudioLink(transport: setup, timeouts: quick)
        var setupFailures: [BandAudioLink.Failure] = []
        other.onFailure = { setupFailures.append($0) }
        other.startStreaming()
        setup.send(.disconnected(error: "gone"))
        #expect(setupFailures == [.notFound])
    }

    @Test func aRestoredBandIsReleasedWhenNoTakeRuns() {
        let transport = FakeBandTransport()
        let link = BandAudioLink(transport: transport, timeouts: quick)
        transport.send(.restored(connected: true))
        link.releaseRestoredBand()
        #expect(transport.disconnects == 1)
        #expect(transport.writes.isEmpty)

        // While the radio is still waking, the release waits for it.
        let waking = FakeBandTransport()
        waking.radioOnActivate = .unknown
        let later = BandAudioLink(transport: waking, timeouts: quick)
        later.releaseRestoredBand()
        #expect(waking.disconnects == 0)
        waking.set(radio: .poweredOn)
        #expect(waking.disconnects == 1)
    }
}

/// AudioService with a fake band. Files go to a temporary folder; the microphone is never used.
@Suite(.serialized)
@MainActor
struct AudioServiceBandTests {
    private let folder = TemporaryDirectory.unique("band-service")
    private let packetSeconds = Double(BandAudioFormat.samplesPerPacket) / Double(BandAudioFormat.sampleRate)

    private func service(_ transport: FakeBandTransport) -> AudioService {
        let audio = AudioService()
        audio.source = .band
        audio.recordingsFolder = folder
        audio.bandTimeouts = quick
        audio.makeBandTransport = { transport }
        return audio
    }

    private func sessionIsFree() -> Bool {
        let probe = UUID()
        defer { AudioSessionOwnership.shared.release(probe) }
        return AudioSessionOwnership.shared.acquire(probe, recording: true)
    }

    private func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @Test func connectStreamAndFinishSavesEveryPacket() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        await audio.start()
        #expect(audio.state == .recording)
        #expect(audio.recordingSource == .band)
        #expect(audio.bandPhase == .streaming)
        #expect(audio.bandStatus.connected)
        #expect(audio.bandStatus.batteryPercent == nil)
        transport.stream(34)
        #expect(abs(audio.elapsed - 34 * packetSeconds) < 0.001)
        #expect(audio.bandSignalBars == 3)
        let saved = try #require(await audio.finishRecording())
        #expect(abs(saved.duration - 34 * packetSeconds) < 0.001)
        #expect(audio.state == .idle)
        #expect(transport.writes == [.start, .stop])
        #expect(sessionIsFree())
        #expect(files() == [saved.filename])
    }

    @Test func aDisconnectMidTakeKeepsTheAudioAndResumeContinuesIt() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        await audio.start()
        transport.stream(20)
        transport.send(.disconnected(error: nil))
        #expect(audio.state == .paused)
        #expect(audio.bandFailure == .disconnected)
        #expect(audio.errorMessage?.contains("The audio so far is kept") == true)
        #expect(abs(audio.elapsed - 20 * packetSeconds) < 0.001)
        audio.resume()
        #expect(audio.state == .recording)
        #expect(!audio.isResuming)
        transport.stream(10)
        let saved = try #require(await audio.finishRecording())
        #expect(abs(saved.duration - 30 * packetSeconds) < 0.001)
    }

    @Test func bluetoothPowerCycleKeepsTheTakeAndResumeReconnects() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        await audio.start()
        transport.stream(10)
        transport.set(radio: .poweredOff)
        #expect(audio.state == .paused)
        #expect(audio.bandFailure == .bluetoothOff)
        #expect(audio.bandPhase == .failed(.bluetoothOff))
        transport.set(radio: .poweredOn)
        audio.resume()
        #expect(audio.state == .recording)
        transport.stream(10)
        let saved = try #require(await audio.finishRecording())
        #expect(abs(saved.duration - 20 * packetSeconds) < 0.001)
        #expect(sessionIsFree())
    }

    @Test func pauseKeepsTheConnectionAndLostPacketsAreCounted() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        await audio.start()
        transport.stream(10, skipping: [4, 5])
        #expect(audio.bandLostPackets == 2)
        #expect(audio.bandSignalBars == 1)
        audio.pause()
        #expect(audio.state == .paused)
        #expect(audio.bandPhase == .ready)
        #expect(audio.isPausedByUser)
        audio.resume()
        #expect(audio.state == .recording)
        transport.stream(5)
        let saved = try #require(await audio.finishRecording())
        #expect(abs(saved.duration - 15 * packetSeconds) < 0.001)
        #expect(transport.writes == [.start, .stop, .start, .stop])
    }

    @Test func aBandThatIsNotFoundReleasesTheSessionAndLeavesNoFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        transport.silent = .scan
        let audio = service(transport)
        await audio.start()
        #expect(audio.state == .idle)
        #expect(!audio.isStarting)
        #expect(audio.bandFailure == .notFound)
        #expect(audio.bandFailure?.offersPhone == true)
        #expect(audio.errorMessage == BandAudioLink.Failure.notFound.message)
        #expect(sessionIsFree())
        #expect(files().isEmpty)
    }

    @Test func cancellingWhileConnectingStopsCleanly() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        transport.silent = .connect
        let audio = service(transport)
        audio.bandTimeouts = BandAudioLink.Timeouts()
        let start = Task { await audio.start() }
        try await waitUntil { audio.bandPhase == .connecting }
        #expect(audio.isStarting)
        audio.cancel()
        await start.value
        #expect(audio.state == .idle)
        #expect(!audio.isStarting)
        #expect(sessionIsFree())
        #expect(files().isEmpty)
    }

    @Test func aStalledStreamPausesAndStallDetectionWorksAgainAfterResume() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        await audio.start()
        transport.stream(10)
        try await waitUntil(.seconds(4)) { audio.state == .paused }
        #expect(audio.state == .paused)
        #expect(audio.errorMessage?.contains("stopped sending audio") == true)
        audio.resume()
        #expect(audio.state == .recording)
        transport.stream(5)
        try await waitUntil(.seconds(4)) { audio.state == .paused }
        #expect(audio.state == .paused)
        let saved = try #require(await audio.finishRecording())
        #expect(abs(saved.duration - 15 * packetSeconds) < 0.001)
    }

    @Test func theTimeLimitIsReportedOnce() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeBandTransport()
        let audio = service(transport)
        audio.maximumDuration = 0.5
        var reached = 0
        audio.onLimitReached = { reached += 1 }
        await audio.start()
        transport.stream(30)
        #expect(reached == 1)
        _ = await audio.finishRecording()
    }
}
