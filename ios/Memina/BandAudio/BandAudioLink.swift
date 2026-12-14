import Foundation

/// The band's audio stream as an explicit state machine over a `BandTransport`.
/// Every stage has its own timeout, a radio that is not powered on resets the link, and only the
/// write response to `start_adpcm` starts the stream.
@MainActor
final class BandAudioLink {
    enum Phase: Equatable, Sendable {
        case idle, scanning, connecting, discovering, subscribing
        /// Connected and subscribed, nothing streaming. Pause keeps the link here so Resume is quick.
        case ready
        /// `start_adpcm` was written; the stream starts with its write response.
        case starting
        case streaming
        case failed(Failure)

        /// The band holds a connection to this iPhone.
        var isConnected: Bool {
            switch self {
            case .discovering, .subscribing, .ready, .starting, .streaming: true
            default: false
            }
        }
        /// Searching or connecting on the way to a stream.
        var isEstablishing: Bool {
            switch self {
            case .scanning, .connecting, .discovering, .subscribing, .starting: true
            default: false
            }
        }
    }

    enum Failure: Equatable, Sendable {
        case bluetoothOff, unauthorized, unsupported, notFound, disconnected, commandFailed, noResponse
        var message: String { message(in: MeminaLanguage.shared.current) }
        /// The event log keeps English; the screen follows the app language.
        func message(in language: MeminaAppLanguage) -> String {
            switch self {
            case .bluetoothOff: String(memina: "Turn on Bluetooth to record with Memina band", in: language)
            case .unauthorized: String(memina: "Allow Bluetooth access for Memina in iPhone Settings", in: language)
            case .unsupported: String(memina: "This iPhone cannot connect to Memina band", in: language)
            case .notFound: String(memina: "Memina band not found\nTurn it on and keep it near your iPhone", in: language)
            case .disconnected: String(memina: "Memina band disconnected\nThe audio so far is kept", in: language)
            case .commandFailed: String(memina: "Memina band did not start the recording\nTry again", in: language)
            case .noResponse: String(memina: "Memina band stopped responding\nTurn it off and on, then try again", in: language)
            }
        }
        /// The band cannot be used right now, so recording with the iPhone is the way forward.
        var offersPhone: Bool { self != .disconnected }
    }

    struct Timeouts: Sendable {
        var scan: Duration = .seconds(10)
        var connect: Duration = .seconds(8)
        var discover: Duration = .seconds(6)
        var subscribe: Duration = .seconds(5)
        var start: Duration = .seconds(5)
    }

    /// Delivered on the main actor for every audio notification while streaming.
    var onPacket: ((Data) -> Void)?
    /// Called each time `start_adpcm` is confirmed and the stream runs.
    var onStreaming: (() -> Void)?
    /// Called once when a start, a resume or a running stream cannot continue.
    var onFailure: ((Failure) -> Void)?
    var onPhase: ((Phase) -> Void)?

    private(set) var phase: Phase = .idle { didSet { if phase != oldValue { onPhase?(phase) } } }
    private(set) var wantsStream = false
    private(set) var streamedPackets = 0
    private let transport: any BandTransport
    private let timeouts: Timeouts
    private var stageTask: Task<Void, Never>?
    private var stage = 0
    private var releasesRestoredBand = false
    private var startsInFlight = 0
    private var events: MeminaClientEvents { .shared }

    init(transport: any BandTransport = CoreBluetoothBandTransport(), timeouts: Timeouts = Timeouts()) {
        self.transport = transport
        self.timeouts = timeouts
        transport.onEvent = { [weak self] event in self?.handle(event) }
    }

    /// Connects when needed, subscribes to audio first, then writes start_adpcm.
    func startStreaming() {
        wantsStream = true
        releasesRestoredBand = false
        switch phase {
        case .ready: sendStart()
        case .idle, .failed: begin()
        default: break
        }
    }

    /// Stops the stream and keeps the connection, so a later Resume only writes start again.
    func stopStreaming(lostPackets: Int = 0) {
        let streamed = phase == .streaming || phase == .starting
        wantsStream = false
        switch phase {
        case .streaming, .starting:
            transport.write(.stop)
            phase = .ready
        case .scanning:
            transport.stopScan()
            phase = .idle
        case .connecting, .discovering, .subscribing:
            transport.disconnect()
            phase = .idle
        default: break
        }
        cancelStage()
        if streamed {
            events.record(.band, "band_stream_stopped", "memina band audio stopped",
                          details: ["packets": .number(Double(streamedPackets)), "lost_packets": .number(Double(lostPackets))])
        }
    }

    func disconnect(lostPackets: Int = 0) {
        stopStreaming(lostPackets: lostPackets)
        transport.disconnect()
        startsInFlight = 0
        phase = .idle
    }

    /// After a relaunch, ends a stream iOS kept connected for a take that no longer runs.
    func releaseRestoredBand() {
        guard !wantsStream else { return }
        releasesRestoredBand = true
        transport.activate()
        if releasesRestoredBand, transport.radio == .poweredOn { release() }
    }

    private func release() {
        releasesRestoredBand = false
        transport.disconnect()
        events.record(.band, "band_released", "Released memina band after relaunch")
    }

    // MARK: Stages

    private func begin() {
        transport.activate()
        // A radio that reported its state during activate() may already have moved the link on.
        if phase == .idle || isFailed { proceed() }
    }

    private func proceed() {
        guard wantsStream else { return }
        switch transport.radio {
        case .poweredOn: break
        case .unknown, .resetting: phase = .idle; return  // The radio reports its state shortly, maybe after the permission prompt.
        case .poweredOff: radioFailure(.poweredOff); return
        case .unauthorized: radioFailure(.unauthorized); return
        case .unsupported: radioFailure(.unsupported); return
        }
        if transport.adoptKnownBand() {
            events.record(.band, "band_found", "Reconnecting to the saved memina band", details: ["known": .flag(true)])
            connect()
            return
        }
        events.record(.band, "band_scan_started", "Searching for memina band")
        phase = .scanning
        // Each timer is armed before the transport acts, so a reply that arrives at once wins.
        arm(timeouts.scan, failure: .notFound)
        transport.scan()
    }

    private func connect() {
        transport.stopScan()
        events.record(.band, "band_connecting", "Connecting to memina band")
        phase = .connecting
        arm(timeouts.connect, failure: .notFound)
        transport.connect()
    }

    private func sendStart() {
        startsInFlight += 1
        phase = .starting
        arm(timeouts.start, failure: .noResponse)
        if !transport.write(.start) { fail(.commandFailed) }
    }

    private func handle(_ event: BandTransportEvent) {
        switch event {
        case .radio(let radio):
            if radio == .poweredOn {
                if releasesRestoredBand, !wantsStream {
                    // A take that ended with the app no longer runs: let the band stop streaming.
                    release()
                } else if wantsStream, phase == .idle {
                    proceed()
                }
                return
            }
            // CoreBluetooth sends no disconnect on power off: forget the connection here.
            cancelStage()
            let wasActive = phase != .idle && !isFailed
            if wantsStream || wasActive {
                // Waiting for the first radio state is not a failure yet.
                if radio == .unknown || radio == .resetting, !wasActive { return }
                radioFailure(radio)
            } else {
                phase = .idle
            }
        case .found(let rssi):
            guard phase == .scanning else { return }
            events.record(.band, "band_found", "memina band found", details: ["rssi": .number(rssi)])
            connect()
        case .connected:
            guard phase == .connecting else { return }
            events.record(.band, "band_connected", "memina band connected")
            phase = .discovering
            arm(timeouts.discover, failure: .noResponse)
            transport.discoverAudio()
        case .connectFailed:
            guard phase == .connecting else { return }
            fail(.notFound)
        case .disconnected(let error):
            let interrupted = wantsStream && phase != .idle
            var details: [String: ClientEvent.Value] = ["during_recording": .flag(phase == .streaming)]
            if let error { details["error"] = .text(error) }
            events.record(.band, "band_disconnected", level: interrupted ? .warning : .info, "memina band disconnected", details: details)
            cancelStage()
            startsInFlight = 0
            let wasStreaming = phase == .streaming
            phase = .idle
            if interrupted { fail(wasStreaming ? .disconnected : .notFound, disconnect: false) }
        case .audioService(let found):
            guard phase == .discovering else { return }
            guard found else { fail(.commandFailed); return }
            phase = .subscribing
            arm(timeouts.subscribe, failure: .noResponse)
            transport.subscribe()
        case .subscribed(let success):
            guard phase == .subscribing else { return }
            guard success else { fail(.commandFailed); return }
            cancelStage()
            events.record(.band, "band_ready", "memina band audio service ready")
            phase = .ready
            if wantsStream { sendStart() }
        case .wrote(let command, let success):
            // Replies arrive in write order. A reply to stop, or to an earlier start that a quick
            // Pause and Resume replaced, never starts the stream; only the reply to the latest start does.
            guard command == .start else { return }
            startsInFlight = max(0, startsInFlight - 1)
            guard startsInFlight == 0, phase == .starting else { return }
            guard success else { fail(.commandFailed); return }
            cancelStage()
            streamedPackets = 0
            phase = .streaming
            events.record(.band, "band_stream_started", "memina band audio started")
            onStreaming?()
        case .packet(let data):
            guard phase == .streaming else { return }
            streamedPackets += 1
            onPacket?(data)
        case .restored(let connected):
            events.record(.band, "band_restored", "iOS returned the memina band connection", details: ["connected": .flag(connected)])
            // While a take wants the stream, proceed() adopts this connection once the radio is on.
            if !wantsStream { releasesRestoredBand = true }
        }
    }

    private var isFailed: Bool { if case .failed = phase { true } else { false } }

    private func radioFailure(_ radio: BandRadio) {
        let state: String, failure: Failure
        switch radio {
        case .poweredOff: (state, failure) = ("powered_off", .bluetoothOff)
        case .unauthorized: (state, failure) = ("unauthorized", .unauthorized)
        case .unsupported: (state, failure) = ("unsupported", .unsupported)
        case .resetting: (state, failure) = ("resetting", .disconnected)
        case .unknown, .poweredOn: (state, failure) = ("unknown", .disconnected)
        }
        events.record(.band, "bluetooth_state", level: .warning, "Bluetooth is not available", details: ["state": .text(state)])
        // The radio already ended the connection; drop every cached reference with it.
        transport.disconnect()
        fail(failure, disconnect: false)
    }

    private func arm(_ timeout: Duration, failure: Failure) {
        stageTask?.cancel()
        stage += 1
        let current = stage
        stageTask = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, self.stage == current else { return }
            self.events.record(.band, "band_timeout", level: .warning, "memina band did not answer in time",
                               details: ["phase": .text(String(describing: self.phase))])
            self.fail(failure)
        }
    }

    private func cancelStage() {
        stage += 1
        stageTask?.cancel()
        stageTask = nil
    }

    private func fail(_ failure: Failure, disconnect: Bool = true) {
        cancelStage()
        startsInFlight = 0
        if disconnect {
            if phase == .scanning { transport.stopScan() }
            // A half-open connection is dropped so the next start begins clean.
            transport.disconnect()
        }
        events.record(.band, "band_failed", level: failure == .disconnected ? .warning : .error,
                      failure.message(in: .english).replacingOccurrences(of: "\n", with: ". "),
                      details: ["reason": .text(String(describing: failure))])
        wantsStream = false
        phase = .failed(failure)
        onFailure?(failure)
    }
}
