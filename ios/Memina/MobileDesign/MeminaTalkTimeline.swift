import AVFoundation
import Foundation

/// A bounded, measured envelope of the local recording. Never substitutes a
/// decorative waveform when the source is missing or cannot be decoded.
nonisolated struct MeminaTalkWaveform: Sendable {
    let peaks: [Double]
    let duration: Double

    @concurrent static func read(_ url: URL, bins: Int = 4096) async throws -> Self {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let frames = file.length
        guard frames > 0, file.processingFormat.sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let count = max(1, min(8192, bins))
        var peaks = [Double](repeating: 0, count: count)
        var position: AVAudioFramePosition = 0
        while position < frames {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: AVAudioFrameCount(min(8192, frames - position)))
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            for index in 0..<Int(buffer.frameLength) {
                let bin = min(count - 1, Int((position + Int64(index)) * Int64(count) / frames))
                var peak: Float = 0
                for channel in 0..<Int(buffer.format.channelCount) {
                    let value = abs(channels[channel][index])
                    if value.isFinite { peak = max(peak, value) }
                }
                peaks[bin] = max(peaks[bin], min(1, Double(peak)))
            }
            position += Int64(buffer.frameLength)
        }
        guard position == frames else { throw CocoaError(.fileReadCorruptFile) }
        return .init(peaks: peaks, duration: Double(frames) / file.processingFormat.sampleRate)
    }
}

/// Speaker intervals retain exact source endpoints. A line with no endpoint is
/// a cue marker, never a claim that its speaker fills the following silence.
struct MeminaTalkTimeline {
    struct Passage: Identifiable {
        let id: UUID
        let start: Double
        let end: Double?
        let cueEnd: Double
        let voiceID: String?
        let lane: Int
    }
    let lines: [ProfileTranscriptLine]
    let passages: [Passage]
    let duration: Double
    /// Lines with a usable start, in reading order. Live reveals a window of these.
    let readable: [ProfileTranscriptLine]
    private let readableOffsets: [Double]
    /// Changes whenever the reading order, timing or speaker lanes change.
    let signature: Int
    /// While each passage is current, so Live can settle its words as they play.
    private let cues: [UUID: Range<Double>]

    init(voices: TalkVoicesContent, duration: Double) {
        let validDuration = duration.isFinite ? max(0, duration) : 0
        self.duration = validDuration
        lines = voices.lines
        readable = voices.lines.filter { $0.offset.isFinite && $0.offset >= 0 }
        readableOffsets = readable.map(\.offset)
        let valid = voices.lines.filter { $0.offset.isFinite && $0.offset >= 0 && $0.offset < validDuration }
        var nextStarts: [UUID: Double] = [:]
        var laterStart = validDuration
        var lastStart = validDuration
        for line in valid.reversed() {
            if line.offset < lastStart { laterStart = lastStart }
            nextStarts[line.id] = laterStart
            lastStart = line.offset
        }
        passages = valid.compactMap { line in
            guard line.offset.isFinite, line.offset >= 0, line.offset < validDuration else { return nil }
            let voice = voices.voice(for: line)
            let end = line.endOffset.flatMap { value -> Double? in
                guard value.isFinite, value > line.offset else { return nil }
                return min(value, validDuration)
            }
            return Passage(id: line.id, start: line.offset, end: end, cueEnd: end ?? nextStarts[line.id] ?? validDuration, voiceID: voice?.id,
                           lane: voice.flatMap { item in voices.voices.firstIndex { $0.id == item.id } } ?? 4)
        }
        cues = Dictionary(passages.map { ($0.id, $0.start..<max($0.start, $0.cueEnd)) }, uniquingKeysWith: { first, _ in first })
        var hasher = Hasher()
        hasher.combine(validDuration)
        for line in readable { hasher.combine(line.id); hasher.combine(line.offset) }
        for passage in passages { hasher.combine(passage.id); hasher.combine(passage.lane); hasher.combine(passage.cueEnd) }
        signature = hasher.finalize()
    }

    func cue(of id: UUID) -> Range<Double>? { cues[id] }

    func revealedLines(at time: Double, limit: Int = 30) -> [ProfileTranscriptLine] {
        guard time.isFinite else { return [] }
        return Array(lines.filter { $0.offset.isFinite && $0.offset >= 0 && $0.offset <= time }.suffix(max(1, limit)))
    }

    func activeIDs(at time: Double) -> Set<UUID> {
        guard time.isFinite, time >= 0, time < duration else { return [] }
        return Set(passages.filter { item in
            item.start <= time && time < item.cueEnd
        }.map(\.id))
    }

    /// Simultaneous turns start at the same top anchor, so following never hides
    /// one overlapping speaker behind another with an identical timestamp.
    func liveAnchorID(at time: Double) -> UUID? {
        let revealed = revealedLines(at: time)
        guard let latest = revealed.last else { return nil }
        return revealed.first { $0.offset == latest.offset }?.id
    }

    /// The same answers as `revealedLines`, `activeIDs` and `liveAnchorID`, computed with a
    /// binary search so the 10 Hz playback clock stays cheap on long recordings.
    func liveState(at time: Double, limit: Int = 30) -> MeminaTalkLiveState {
        guard time.isFinite else { return .init() }
        // Offsets are in reading order, which is ascending start time.
        var low = 0, high = readableOffsets.count
        while low < high {
            let middle = (low + high) / 2
            if readableOffsets[middle] <= time { low = middle + 1 } else { high = middle }
        }
        let revealed = max(0, low - max(1, limit))..<low
        let anchor = revealed.isEmpty ? nil : readable[revealed].first { $0.offset == readable[low - 1].offset }?.id
        let activePassages = time >= 0 && time < duration
            ? passages.filter { $0.start <= time && time < $0.cueEnd } : []
        let speaking = activePassages.filter { $0.voiceID != nil }.max { $0.start < $1.start }
        return .init(revealed: revealed, active: Set(activePassages.map(\.id)), anchor: anchor, activeVoice: speaking?.lane)
    }
}

/// One range drives the ruler, measured bars, brackets and hit testing.
nonisolated struct MeminaTalkTimeRange: Equatable {
    var start = 0.0
    var span = 0.0
    var end: Double { start + span }
    static func full(_ duration: Double) -> Self {
        .init(start: 0, span: duration.isFinite ? max(0, duration) : 0)
    }
    func time(at fraction: Double) -> Double {
        start + min(1, max(0, fraction.isFinite ? fraction : 0)) * span
    }
    func fraction(at time: Double) -> Double {
        guard time.isFinite, span > 0 else { return 0 }
        return min(1, max(0, (time - start) / span))
    }
    func zoomed(to scale: Double, duration: Double, anchor: Double, fraction: Double = 0.5) -> Self {
        guard duration.isFinite, duration > 0, scale.isFinite, anchor.isFinite else { return .full(duration) }
        let next = duration / min(16, max(1, scale))
        let left = anchor - next * min(1, max(0, fraction))
        return .init(start: min(max(0, duration - next), max(0, left)), span: next)
    }
    func panned(to start: Double, duration: Double) -> Self {
        guard start.isFinite else { return self }
        return .init(start: min(max(0, duration - span), max(0, start)), span: span)
    }
}
