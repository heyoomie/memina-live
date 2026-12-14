import Foundation

/// Counts only saved, bounded speech intervals. Missing endpoints never fill a pause.
struct MeminaTalkParticipantStats {
    let passages: Int
    let speakingTime: Double?
    let recordingShare: Int?
    let intervals: [ClosedRange<Double>]
    let cues: [Double]

    init(voice: TalkVoicesContent.Voice, lines: [ProfileTranscriptLine], duration: Double) {
        let own = lines.filter { voice.lineIDs.contains($0.id) }
        passages = own.count
        let validDuration = duration.isFinite && duration > 0
        var ranges: [ClosedRange<Double>] = []
        var cues: [Double] = []
        for line in own {
            guard validDuration, line.offset.isFinite, line.offset >= 0, line.offset < duration else { continue }
            guard let end = line.endOffset, end.isFinite, end > line.offset else {
                cues.append(line.offset)
                continue
            }
            ranges.append(line.offset...min(duration, end))
        }
        let fullyTimed = validDuration && !own.isEmpty && ranges.count == own.count
        var merged: [ClosedRange<Double>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else { merged.append(range) }
        }
        intervals = merged
        self.cues = cues
        let measured = merged.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        speakingTime = fullyTimed ? measured : nil
        recordingShare = fullyTimed ? Int((measured / duration * 100).rounded()) : nil
    }
}
