#if DEBUG
import Foundation

/// A band for the Simulator, which has no Bluetooth. It follows the real stages with short delays and
/// streams a quiet tone, so the recording screen can be checked visually. Launch arguments:
/// `-memina-band-fake` streams; `-memina-band-fake-missing` never finds a band;
/// `-memina-band-fake-loss` drops a packet now and then;
/// `-memina-band-fake-skip <seconds>` first sends that much audio at once to reach a late point of a take.
@MainActor
final class SimulatedBandTransport: BandTransport {
    var onEvent: ((BandTransportEvent) -> Void)?
    private(set) var radio: BandRadio = .unknown
    private var streaming = false
    private var sequence: UInt32 = 0
    private var streamTask: Task<Void, Never>?
    private let options = MeminaLaunchOptions.current

    static var isRequested: Bool {
        let options = MeminaLaunchOptions.current
        return [.bandFake, .bandFakeMissing, .bandFakeLoss, .bandFakeSkip].contains { options.contains($0) }
    }

    func activate() {
        guard radio == .unknown else { return }
        later(0.2) { $0.radio = .poweredOn; $0.onEvent?(.radio(.poweredOn)) }
    }
    func adoptKnownBand() -> Bool { false }
    func scan() {
        guard !options.contains(.bandFakeMissing) else { return }
        later(1.4) { $0.onEvent?(.found(rssi: -58)) }
    }
    func stopScan() {}
    func connect() { later(0.9) { $0.onEvent?(.connected) } }
    func discoverAudio() { later(0.6) { $0.onEvent?(.audioService(found: true)) } }
    func subscribe() { later(0.4) { $0.onEvent?(.subscribed(true)) } }

    func write(_ command: BandCommand) -> Bool {
        later(0.15) { transport in
            transport.onEvent?(.wrote(command, success: true))
            command == .start ? transport.beginStream() : transport.endStream()
        }
        return true
    }

    func disconnect() { endStream() }

    private func beginStream() {
        streaming = true
        sequence = 0
        streamTask?.cancel()
        let skip = options.number(after: .bandFakeSkip) ?? 0
        let lossy = options.contains(.bandFakeLoss)
        streamTask = Task { [weak self] in
            var burst = Int(skip * 33.9)
            while !Task.isCancelled {
                guard let self, self.streaming else { return }
                if burst > 0 {
                    for _ in 0..<min(burst, 400) { self.send(lossy: false) }
                    burst -= min(burst, 400)
                    try? await Task.sleep(for: .milliseconds(5))
                    continue
                }
                self.send(lossy: lossy)
                try? await Task.sleep(for: .milliseconds(29))
            }
        }
    }

    private func endStream() {
        streaming = false
        streamTask?.cancel()
        streamTask = nil
    }

    private func send(lossy: Bool) {
        defer { sequence &+= 1 }
        if lossy, sequence % 97 == 41 { return }
        var packet = Data()
        withUnsafeBytes(of: sequence.littleEndian) { packet.append(contentsOf: $0) }
        packet.append(contentsOf: [0, 0, 20, 0])
        // A soft alternating pattern reads as speech-like level on the meter.
        let swing = UInt8(truncatingIfNeeded: 0x31 &+ (sequence % 7))
        packet.append(contentsOf: (0..<236).map { $0 % 2 == 0 ? swing : 0x9B })
        onEvent?(.packet(packet))
    }

    private func later(_ seconds: Double, _ step: @escaping @MainActor (SimulatedBandTransport) -> Void) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            step(self)
        }
    }
}
#endif
