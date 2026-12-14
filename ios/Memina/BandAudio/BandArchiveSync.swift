import CoreBluetooth
import Foundation
import Observation
import UIKit

/// One background central owns protocol v2. Live bench recordings temporarily borrow the radio;
/// their end resumes this pending connection. It never asks the band to stop recording.
@MainActor @Observable
final class BandArchiveSync: NSObject {
    static var active: BandArchiveSync?
    static let restoreIdentifier = "app.flow.bracelet.band-archive"
    private(set) var connected = false
    private(set) var batteryPercent: Int?
    private(set) var microphone: MeminaBandMicrophoneState = .unavailable
    private(set) var errorMessage: String?
    @ObservationIgnored var onConversations: (([BandArchiveStore.Conversation]) -> Set<UUID>)?
    @ObservationIgnored var onInboxChanged: (() -> Void)?
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var control: CBCharacteristic?
    @ObservationIgnored private var status: CBCharacteristic?
    @ObservationIgnored private var file: CBCharacteristic?
    @ObservationIgnored private var archive: BandArchiveStore?
    @ObservationIgnored private var liveOwners = Set<ObjectIdentifier>()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var commands: [String] = []
    @ObservationIgnored private var writing: String?
    @ObservationIgnored private var page: [BandArchiveStore.Entry] = []
    @ObservationIgnored private var listing = false
    @ObservationIgnored private var pulling: BandArchiveStore.Entry?
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var attemptStartFrame: UInt32 = 0
    @ObservationIgnored private var reconnectAfterDisconnect: UUID?
    @ObservationIgnored private var lastBandError: Int?
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var queueDrained = false
    private(set) var capturing = false
    @ObservationIgnored private var captureStart = 0.0
    @ObservationIgnored private var lastList = Date.distantPast
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var idleCheck: Task<Void, Never>?
    @ObservationIgnored private var assertion: BackgroundTaskAssertion?
    private let serviceID = CBUUID(string: BandAudioFormat.serviceUUID)
    private let controlID = CBUUID(string: BandAudioFormat.controlUUID)
    private let statusID = CBUUID(string: "6e400005-4d45-4d49-4e41-62656e636830")
    private let fileID = CBUUID(string: "6e400006-4d45-4d49-4e41-62656e636830")

    func start() {
        guard central == nil else { reconnect(); return }
        Self.active = self
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            })
        }
        // Must be created at launch, including a Bluetooth restoration launch before the UI appears.
        central = CBCentralManager(delegate: self, queue: nil,
            options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier])
    }

    func suspendForLive(_ owner: ObjectIdentifier) {
        liveOwners.insert(owner)
        retry?.cancel(); retry = nil
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        clearConnection()
    }

    func resumeAfterLive(_ owner: ObjectIdentifier) {
        liveOwners.remove(owner)
        guard liveOwners.isEmpty else { return }
        scheduleReconnect()
    }

    private func wake() {
        do { try prepareStore(); try deliver() } catch { report(error) }
        if ready { requestList() } else { reconnect() }
        onInboxChanged?()
    }

    private func prepareStore() throws {
        if archive == nil {
            archive = try BandArchiveStore(directory: URL.applicationSupportDirectory.appending(path: "Flow/BandArchive"),
                                           recordings: AudioService.recordingsDirectory)
        }
    }

    private func reconnect() {
        guard liveOwners.isEmpty, let central, central.state == .poweredOn else { return }
        guard let id = BandPeripheralStore().identifier else { return }
        if let peripheral, peripheral.state == .connected || peripheral.state == .connecting { return }
        guard let band = central.retrievePeripherals(withIdentifiers: [id]).first else {
            errorMessage = "Open Memina and connect your band once"
            return
        }
        peripheral = band; band.delegate = self
        // No scan timeout: the pending connection lets iOS wake us when the band comes back.
        if band.state == .connected { discover(band) }
        else { central.connect(band) }
    }

    private func scheduleReconnect() {
        retry?.cancel()
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.reconnect()
        }
    }

    private func discover(_ band: CBPeripheral) {
        guard liveOwners.isEmpty else { return }
        band.delegate = self
        band.discoverServices([serviceID])
        armTimeout(seconds: 90)
    }

    private func clearConnection() {
        connected = false; capturing = false; ready = false; queueDrained = false
        microphone = .unavailable
        timeout?.cancel(); idleCheck?.cancel()
        timeout = nil; idleCheck = nil
        assertion?.end(); assertion = nil
        do { try archive?.pause() } catch { report(error) }
        peripheral?.delegate = nil
        peripheral = nil; control = nil; status = nil; file = nil
        commands = []; writing = nil; page = []; pulling = nil; listing = false
    }

    private func failed(_ error: (any Error)? = nil) {
        if let error { report(error) }
        if let peripheral {
            reconnectAfterDisconnect = peripheral.identifier
            central?.cancelPeripheralConnection(peripheral)
        }
        clearConnection()
        scheduleReconnect()
    }

    private struct ProtocolFailure: LocalizedError {
        let detail: String
        var errorDescription: String? { detail }
    }

    private func report(_ error: any Error) {
        errorMessage = error.localizedDescription
        MeminaClientEvents.shared.record(.band, "band_archive_error", level: .error,
                                         "Band archive sync paused; unsaved files remain on the band",
                                         details: ["error": .text(error.localizedDescription)])
    }

    private func armTimeout(seconds: Int = 20) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.failed(URLError(.timedOut))
        }
    }

    private func send(_ command: String) {
        commands.append(command)
        writeNext()
    }

    private func writeNext() {
        guard writing == nil, !commands.isEmpty, let peripheral, let control, peripheral.state == .connected else { return }
        let command = commands.removeFirst(); writing = command
        peripheral.writeValue(Data(command.utf8), for: control, type: .withResponse)
    }

    private func subscribed() {
        guard !ready, status?.isNotifying == true, file?.isNotifying == true else { return }
        do { try prepareStore() } catch { failed(error); return }
        timeout?.cancel()
        ready = true; connected = true; errorMessage = nil
        MeminaClientEvents.shared.record(.band, "band_archive_connected", "Connected for automatic saved-recording sync")
        do { try deliver() } catch { report(error) }
        send("time \(Int(Date.now.timeIntervalSince1970))")
        requestList()
    }

    private func requestList() {
        guard ready, !listing, pulling == nil, page.isEmpty else { return }
        idleCheck?.cancel(); idleCheck = nil
        listing = true; queueDrained = false; page = []; lastList = .now
        send("list"); armTimeout()
    }

    private func pullNext() {
        guard ready, pulling == nil else { return }
        guard !page.isEmpty else {
            // Wait for the SD task to apply the final ACK before asking for the next page.
            idleCheck?.cancel()
            idleCheck = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                self?.requestList()
            }
            return
        }
        let entry = page.removeFirst()
        guard let band = peripheral?.identifier else { return }
        do {
            try prepareStore()
            let from = try archive!.begin(entry, band: band)
            pulling = entry; attempts = 0; attemptStartFrame = from
            assertion?.end(); assertion = BackgroundTaskAssertion("memina.band-download")
            send("pull \(entry.id) \(from)"); armTimeout()
        } catch { failed(error) }
    }

    private struct Status: Decodable {
        var f: [UInt32]?
        var end: Int?
        var more: Int?
        var boot: UInt32?
        var up: UInt32?
        var cap: Int?
        var cs: Double?
        var q: Int?
        var bat: Int?
        var st: String?
        var err: Int?
        var sd: Int?
        var mic: Int?
    }

    private func receiveStatus(_ data: Data) {
        guard let message = try? JSONDecoder().decode(Status.self, from: data) else { return }
        if let fields = message.f {
            guard listing, page.count < 48, let entry = BandArchiveStore.Entry(fields),
                  !page.contains(where: { $0.id == entry.id }) else { return }
            page.append(entry)
        } else if let count = message.end {
            guard listing else { return }
            guard count == page.count, count <= 48 else { failed(ProtocolFailure(detail: "Incomplete band list: expected \(count), received \(page.count)")); return }
            listing = false; timeout?.cancel()
            if let band = peripheral?.identifier, let boot = message.boot, let up = message.up {
                do { try archive?.learnClock(band: band, boot: boot, up: up, unix: Date.now.timeIntervalSince1970) }
                catch { failed(error); return }
            }
            if page.isEmpty, (message.more ?? 0) == 0 {
                queueDrained = true
                do { try deliver() } catch { report(error) }
                scheduleIdleCheck()
            } else { pullNext() }
        } else {
            if message.st == "reset" {
                BandPeripheralStore().forget()
                errorMessage = "The band was reset; connect it again"
                failed(); return
            }
            if let err = message.err, err != lastBandError {
                lastBandError = err
                MeminaClientEvents.shared.record(.band, "band_recording_health", level: err == 0 ? .info : .error,
                    err == 0 ? "Band recording is healthy" : "Band reports a recording fault",
                    details: ["code": .number(Double(err)), "sd": .number(Double(message.sd ?? -1)),
                              "mic": .number(Double(message.mic ?? -1))])
            }
            if let cap = message.cap { capturing = cap != 0 }
            if let cs = message.cs { captureStart = cs }
            if let bat = message.bat { batteryPercent = (0...100).contains(bat) ? bat : nil }
            if message.st != nil || message.mic != nil {
                microphone = .init(reportedValue: message.mic, bandState: message.st)
            }
            if let q = message.q, q > 0, Date.now.timeIntervalSince(lastList) > 2 { requestList() }
            if queueDrained { do { try deliver() } catch { report(error) } }
        }
    }

    private func receiveFile(_ data: Data) {
        guard let entry = pulling, let archive else { return }
        func u32(_ start: Int) -> UInt32 {
            let bytes = [UInt8](data[start..<(start + 4)])
            return UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        }
        do {
            if data.count == 12, u32(0) == UInt32.max {
                guard u32(4) == entry.id else { return }
                let frames = u32(8)
                if try archive.finish(id: entry.id, frames: frames) {
                    timeout?.cancel(); assertion?.end(); assertion = nil
                    // The server may be offline. The durable phone copy alone is sufficient for ACK.
                    send("ack \(entry.id) 0")
                    MeminaClientEvents.shared.record(.band, "band_archive_saved", "Saved a band recording on this iPhone",
                        details: ["segment": .number(Double(entry.id)), "duration_s": .number(entry.duration)])
                    pulling = nil
                    try deliver()
                    pullNext()
                } else if frames == entry.frames {
                    attempts = archive.receivedFrames > attemptStartFrame ? 0 : attempts + 1
                    guard attempts < 3 else {
                        failed(ProtocolFailure(detail: "Band download made no progress: segment \(entry.id), frame \(archive.receivedFrames) of \(frames)")); return
                    }
                    attemptStartFrame = archive.receivedFrames
                    send("pull \(entry.id) \(archive.receivedFrames)"); armTimeout()
                } else {
                    failed(ProtocolFailure(detail: "Band file unavailable or changed: segment \(entry.id), expected \(entry.frames), received end \(frames)"))
                }
            } else {
                guard data.count == 244 else {
                    failed(ProtocolFailure(detail: "Invalid band packet length: \(data.count) bytes, expected 244")); return
                }
                try archive.append(data)
                armTimeout()
            }
        } catch { failed(error) }
    }

    private func deliver() throws {
        guard let archive else { return }
        if let band = peripheral?.identifier {
            try archive.assemble(band: band, queueDrained: queueDrained, capturing: capturing, captureStart: captureStart)
        }
        let pending = archive.pendingConversations
        if !pending.isEmpty, let delivered = onConversations?(pending), !delivered.isEmpty {
            try archive.markDelivered(delivered)
            let events = pending.filter { delivered.contains($0.id) }.map {
                ClientEvent(category: .band, event: "band_archive_imported", level: .info,
                            message: "Saved an offline conversation in Talks",
                            details: ["duration_s": .number($0.duration), "estimated_time": .flag($0.timeEstimated)])
            }
            MeminaClientEvents.shared.record(events)
        }
        onInboxChanged?()
    }

    private func scheduleIdleCheck() {
        idleCheck?.cancel()
        idleCheck = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard let self else { return }
            do { try self.deliver() } catch { self.report(error) }
            self.requestList()
        }
    }
}

extension BandArchiveSync: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            if state == .poweredOn { reconnect() }
            else { clearConnection() }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let bands = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        MainActor.assumeIsolated {
            guard let id = BandPeripheralStore().identifier, let band = bands.first(where: { $0.identifier == id }) else { return }
            peripheral = band; band.delegate = self
            MeminaClientEvents.shared.record(.band, "band_archive_restored", "iOS restored background band sync",
                details: ["connected": .flag(band.state == .connected)])
            if band.state == .connected { discover(band) }
            else if band.state != .connecting { self.central?.connect(band) }
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didConnect band: CBPeripheral) {
        MainActor.assumeIsolated {
            guard band === peripheral, liveOwners.isEmpty else { self.central?.cancelPeripheralConnection(band); return }
            discover(band)
        }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect band: CBPeripheral, error: (any Error)?) {
        MainActor.assumeIsolated { if band === peripheral { failed(error) } }
    }
    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral band: CBPeripheral, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard band === peripheral || band.identifier == reconnectAfterDisconnect else { return }
            reconnectAfterDisconnect = nil
            clearConnection()
            reconnect() // Keep a pending connect for background restoration, without a scan window.
        }
    }
    nonisolated func peripheral(_ band: CBPeripheral, didDiscoverServices error: (any Error)?) {
        MainActor.assumeIsolated {
            guard band === peripheral else { return }
            guard error == nil, let service = band.services?.first(where: { $0.uuid == serviceID }) else { failed(error); return }
            band.discoverCharacteristics([controlID, statusID, fileID], for: service)
        }
    }
    nonisolated func peripheral(_ band: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard band === peripheral else { return }
            guard error == nil else { failed(error); return }
            control = service.characteristics?.first { $0.uuid == controlID }
            status = service.characteristics?.first { $0.uuid == statusID }
            file = service.characteristics?.first { $0.uuid == fileID }
            guard control != nil, let status, let file else { failed(CocoaError(.featureUnsupported)); return }
            band.setNotifyValue(true, for: status)
            band.setNotifyValue(true, for: file)
            band.readValue(for: status)
            subscribed() // Restored subscriptions may already be active.
        }
    }
    nonisolated func peripheral(_ band: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard band === peripheral else { return }
            if let error { failed(error) } else { subscribed() }
        }
    }
    nonisolated func peripheral(_ band: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard band === peripheral, characteristic.uuid == controlID else { return }
            if let error { failed(error); return }
            writing = nil; writeNext()
        }
    }
    nonisolated func peripheral(_ band: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let data = characteristic.value
        MainActor.assumeIsolated {
            guard band === peripheral else { return }
            if let error { failed(error); return }
            guard let data else { return }
            if characteristic.uuid == statusID { receiveStatus(data) }
            else if characteristic.uuid == fileID { receiveFile(data) }
        }
    }
}
