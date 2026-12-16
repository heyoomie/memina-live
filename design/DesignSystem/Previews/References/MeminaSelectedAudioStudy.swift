#if DEBUG
import SwiftUI
import AVFoundation

/// Isolated authored tone recording and word labels for component interaction
/// studies. Its timings are not ASR evidence or an import into user Talks.
enum MeminaSelectedAudioFixture {
    static let recordingID = UUID(uuidString: "18381838-3838-4838-8838-183818381838")!
    static let data: MeminaConversationAudio = make()
    private static func make() -> MeminaConversationAudio {
        let duration = 50.5, sampleRate = 16_000.0
        let url = FileManager.default.temporaryDirectory.appending(path: "memina-selected-audio-study-v1.wav")
        var peaks = Array(repeating: 0.0, count: 280)
        if let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
           let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate * duration)),
           let values = buffer.floatChannelData?[0] {
            buffer.frameLength = buffer.frameCapacity
            for index in 0..<Int(buffer.frameLength) {
                let t = Double(index) / sampleRate
                let envelope = 0.15 + 0.85 * pow(sin(t * 1.3) * cos(t * 0.47), 2)
                let sample = Float(sin(t * .pi * 440) * 0.012 * envelope)
                values[index] = sample
                let bucket = min(peaks.count - 1, index * peaks.count / Int(buffer.frameLength))
                peaks[bucket] = max(peaks[bucket], min(1, Double(abs(sample)) / 0.012))
            }
            // An unavailable fixture produces the same real file error as any input.
            do {
                let file = try AVAudioFile(forWriting: url, settings: format.settings)
                try file.write(from: buffer)
            } catch { /* Study remains inspectable; playback reports unavailable file. */ }
        }
        let entries: [(String, Double, Double, String)] = [
            ("alex", 0, 7.8, "I think we can make the next version a little quieter"),
            ("maya", 8.2, 16.3, "Yes, let the conversation stay at the center of everything"),
            ("alex", 16.8, 24.5, "The first drawings will be ready on Thursday morning"),
            ("maya", 25, 32.4, "Then let us meet at eleven and look at them together"),
            ("alex", 32.9, 41.7, "And keep the important moments close enough to find again"),
            ("maya", 42.2, 50.5, "A memory should always lead back to its original conversation")
        ]
        let segments = entries.enumerated().map { index, item in
            let tokens = item.3.split(separator: " ").map(String.init)
            let total = tokens.reduce(0) { $0 + max(2, $1.count) }
            var position = item.1
            let words = tokens.enumerated().map { wordIndex, text in
                let start = position
                position += (item.2 - item.1) * Double(max(2, text.count)) / Double(total)
                return MeminaConversationAudio.Word(id: "phrase-\(index)-word-\(wordIndex)", text: text, start: start, end: position)
            }
            return MeminaConversationAudio.Segment(id: "phrase-\(index)", speakerID: item.0,
                start: item.1, end: item.2, text: item.3, words: words)
        }
        return .init(recordingID: recordingID, revision: recordingID, title: "The next chapter", audioURL: url,
            duration: duration, peaks: peaks,
            speakers: [.init(id: "alex", name: "Alex", colorHex: MeminaReferenceColors.blue),
                       .init(id: "maya", name: "Maya", colorHex: MeminaReferenceColors.coral)], segments: segments)
    }
}

struct MeminaSelectedAudioStudy: View {
    let number: Int
    @State private var sourceTime: Double?
    @State private var active = Set(["alex"])
    @State private var visible = true
    @Environment(\.scenePhase) private var scene
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var origin = Date.now
    private var data: MeminaConversationAudio { MeminaSelectedAudioFixture.data }
    var body: some View {
        Group {
            if number == 38 || sourceTime != nil {
                VStack(alignment: .leading, spacing: 12) {
                    if sourceTime != nil { Button("Back to quote") { sourceTime = nil }.frame(minHeight: 44) }
                    MeminaConversationTimeline(data: data, initialTime: sourceTime ?? 0)
                        .id(sourceTime).accessibilityIdentifier("selected-audio-timeline")
                    Button("Last phrase") { sourceTime = data.segments.last?.start }
                        .font(MeminaPieceFont.caption).frame(minHeight: 44)
                        .accessibilityIdentifier("selected-38-last")
                }
            } else if number == 39 {
                MeminaAudioQuote(data: data, segmentID: "phrase-5") { _, offset in sourceTime = offset }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    TimelineView(.animation(minimumInterval: 1.0 / 30,
                        paused: !visible || scene != .active || reduced)) { tick in
                        let time = reduced ? 0 : tick.date.timeIntervalSince(origin)
                        MeminaSpeakerChannels(channels: channels(at: time), activeSpeakerIDs: active, caption: active.count > 1
                            ? "Two voices share this moment" : "Keep the conversation at the center") { id in active = [id] }
                    }
                    Button("Both voices") { active = Set(data.speakers.map(\.id)) }
                        .frame(minHeight: 44).accessibilityIdentifier("selected-43-overlap")
                }
            }
        }.buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.text)
            .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
    }
    private func channels(at time: Double) -> [MeminaSpeakerChannels.Channel] {
        data.speakers.map { speaker in
            let speaking = active.contains(speaker.id)
            let samples: [Double] = (0..<64).map { index in
                guard speaking else { return 0 }
                let first = sin(Double(index) * 0.23 + time * 2)
                let second = cos(Double(index) * 0.07 - time)
                return abs(first * second) * 0.7
            }
            return .init(speaker: speaker, samples: samples)
        }
    }
}

#Preview("38 Conversation timeline") { ScrollView { MeminaSelectedAudioStudy(number: 38).padding(24) }.background(MeminaPieceTheme.background) }
#Preview("39 Audio quote") { MeminaSelectedAudioStudy(number: 39).padding(24).background(MeminaPieceTheme.background) }
#Preview("43 Speaker channels") { MeminaSelectedAudioStudy(number: 43).padding(24).background(MeminaPieceTheme.background) }
#endif
