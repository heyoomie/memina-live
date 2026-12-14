import CoreBluetooth
import Foundation

// The central uses the main queue, so these objects are only touched on the main actor.
extension CBPeripheral: @retroactive @unchecked Sendable {}
extension CBService: @retroactive @unchecked Sendable {}
extension CBCharacteristic: @retroactive @unchecked Sendable {}

/// Radio availability as CoreBluetooth reports it.
enum BandRadio: Equatable, Sendable {
    case unknown, resetting, poweredOn, poweredOff, unauthorized, unsupported
}

/// Control commands of protocol v1 (hardware/esp32-ble-audio-bench/ble-protocol-v1.json).
enum BandCommand: String, Equatable, Sendable {
    case start = "start_adpcm"
    case stop
}

/// Everything the link learns from Bluetooth. A fake transport replays these in tests.
enum BandTransportEvent: Equatable, Sendable {
    case radio(BandRadio)
    case found(rssi: Double)
    case connected
    case connectFailed
    case disconnected(error: String?)
    case audioService(found: Bool)
    case subscribed(Bool)
    /// Write responses arrive in the order the commands were written, so each one names its command.
    case wrote(BandCommand, success: Bool)
    case packet(Data)
    /// iOS handed back a band connection after relaunching memina in the background.
    case restored(connected: Bool)
}

/// The small surface of CoreBluetooth the band link needs, so its state machine is testable without a radio.
@MainActor protocol BandTransport: AnyObject {
    var onEvent: ((BandTransportEvent) -> Void)? { get set }
    var radio: BandRadio { get }
    /// Starts the radio. The first call can show the Bluetooth permission prompt.
    func activate()
    /// Picks the saved band, even when disconnected and no longer advertising its service.
    func adoptKnownBand() -> Bool
    func scan()
    func stopScan()
    /// Connects the band found by `scan` or `adoptKnownBand`.
    func connect()
    func discoverAudio()
    func subscribe()
    @discardableResult func write(_ command: BandCommand) -> Bool
    /// Drops the connection and every cached peripheral, service and characteristic.
    func disconnect()
}

/// The peripheral identifier survives app relaunches; the pairing keys remain managed by iOS.
@MainActor
struct BandPeripheralStore {
    private let defaults: UserDefaults
    private static let key = "memina.band.peripheralIdentifier"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    var identifier: UUID? { defaults.string(forKey: Self.key).flatMap(UUID.init(uuidString:)) }
    func remember(_ identifier: UUID) { defaults.set(identifier.uuidString, forKey: Self.key) }
    func forget() { defaults.removeObject(forKey: Self.key) }
}

/// Initial discovery filters by service UUID. Subsequent connections use the saved peripheral
/// because the band stops advertising that service after pairing. Only one central can connect at a time.
@MainActor
final class CoreBluetoothBandTransport: NSObject, BandTransport {
    /// Lets iOS relaunch memina for band events after it ended the app in the background.
    static let restoreIdentifier = "app.flow.bracelet.band-audio"

    var onEvent: ((BandTransportEvent) -> Void)?
    private let savedBand = BandPeripheralStore()
    private var ownsArchiveLease = false
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var audio: CBCharacteristic?
    private var control: CBCharacteristic?
    private var pendingWrites: [BandCommand] = []
    private let serviceID = CBUUID(string: BandAudioFormat.serviceUUID)
    private let audioID = CBUUID(string: BandAudioFormat.audioUUID)
    private let controlID = CBUUID(string: BandAudioFormat.controlUUID)

    var radio: BandRadio { central.map { Self.radio($0.state) } ?? .unknown }

    func activate() {
        if !ownsArchiveLease {
            ownsArchiveLease = true
            BandArchiveSync.active?.suspendForLive(ObjectIdentifier(self))
        }
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier])
    }

    func adoptKnownBand() -> Bool {
        guard let central, central.state == .poweredOn else { return false }
        if let identifier = savedBand.identifier {
            // retrieveConnectedPeripherals misses a paired band after disconnect. Retrieve by
            // identifier lets CoreBluetooth resolve its private address without a service scan.
            guard let known = central.retrievePeripherals(withIdentifiers: [identifier]).first else { return false }
            hold(known)
            return true
        }
        // Migration from builds that did not persist an identifier, or a system-held connection.
        guard let connected = central.retrieveConnectedPeripherals(withServices: [serviceID]).first else { return false }
        hold(connected)
        return true
    }

    func scan() {
        guard let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [serviceID])
    }

    func stopScan() {
        if central?.isScanning == true { central?.stopScan() }
    }

    func connect() {
        guard let central, let peripheral else { onEvent?(.connectFailed); return }
        if peripheral.state == .connected { onEvent?(.connected) }
        else { central.connect(peripheral) }
    }

    func discoverAudio() {
        guard let peripheral else { onEvent?(.audioService(found: false)); return }
        peripheral.discoverServices([serviceID])
    }

    func subscribe() {
        guard let peripheral, let audio else { onEvent?(.subscribed(false)); return }
        peripheral.setNotifyValue(true, for: audio)
    }

    func write(_ command: BandCommand) -> Bool {
        guard let peripheral, let control, peripheral.state == .connected else { return false }
        pendingWrites.append(command)
        peripheral.writeValue(Data(command.rawValue.utf8), for: control, type: .withResponse)
        return true
    }

    func disconnect() {
        stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        forget()
        releaseArchive()
    }

    private func releaseArchive() {
        guard ownsArchiveLease else { return }
        ownsArchiveLease = false
        BandArchiveSync.active?.resumeAfterLive(ObjectIdentifier(self))
    }

    isolated deinit {
        if ownsArchiveLease { BandArchiveSync.active?.resumeAfterLive(ObjectIdentifier(self)) }
    }

    private func hold(_ next: CBPeripheral) {
        forget()
        peripheral = next
        next.delegate = self
    }

    private func forget() {
        peripheral?.delegate = nil
        peripheral = nil; audio = nil; control = nil
        pendingWrites = []
    }

    private static func radio(_ state: CBManagerState) -> BandRadio {
        switch state {
        case .poweredOn: .poweredOn
        case .poweredOff: .poweredOff
        case .unauthorized: .unauthorized
        case .unsupported: .unsupported
        case .resetting: .resetting
        default: .unknown
        }
    }
}

extension CoreBluetoothBandTransport: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            // Power cycles and resets end every connection without a disconnect callback.
            if state != .poweredOn { forget() }
            onEvent?(.radio(Self.radio(state)))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        MainActor.assumeIsolated {
            let band = savedBand.identifier.map { identifier in restored.first { $0.identifier == identifier } } ?? restored.first
            guard let band else { return }
            hold(band)
            onEvent?(.restored(connected: band.state == .connected))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            guard self.peripheral == nil else { return }
            if let identifier = savedBand.identifier, peripheral.identifier != identifier { return }
            hold(peripheral)
            onEvent?(.found(rssi: RSSI.doubleValue))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            onEvent?(.connected)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            forget()
            onEvent?(.connectFailed)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        let message = error?.localizedDescription
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            forget()
            onEvent?(.disconnected(error: message))
        }
    }
}

extension CoreBluetoothBandTransport: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            guard error == nil, let match = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
                onEvent?(.audioService(found: false)); return
            }
            peripheral.discoverCharacteristics([audioID, controlID], for: match)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            let characteristics = error == nil ? service.characteristics ?? [] : []
            audio = characteristics.first { $0.uuid == audioID }
            control = characteristics.first { $0.uuid == controlID }
            onEvent?(.audioService(found: audio != nil && control != nil))
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, characteristic.uuid == audioID else { return }
            onEvent?(.subscribed(error == nil && characteristic.isNotifying))
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral, characteristic.uuid == controlID, !pendingWrites.isEmpty else { return }
            let command = pendingWrites.removeFirst()
            // A successful encrypted control write proves this is the band we can use.
            // Failed discovery/pairing must not replace the remembered device.
            if command == .start, error == nil { savedBand.remember(peripheral.identifier) }
            onEvent?(.wrote(command, success: error == nil))
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, let value = characteristic.value,
              characteristic.uuid == CBUUID(string: BandAudioFormat.audioUUID) else { return }
        MainActor.assumeIsolated {
            guard peripheral === self.peripheral else { return }
            onEvent?(.packet(value))
        }
    }
}
