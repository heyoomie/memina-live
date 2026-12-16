#if DEBUG
import SwiftUI

/// Reference 41's Listening capsule and luminous amplitude envelope. Spatial
/// smoothing uses actual PCM extrema; no animation clock fabricates audio.
struct MeminaAgentVoiceIndicator: View {
    enum Mode: Equatable { case idle, listening, paused, processing, preparingSpeech, speaking, failed }
    let mode: Mode
    let level: Double
    let waveform: [Double]
    private let isStarting: Bool
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledMarkSize: CGFloat = 34
    @ScaledMetric(relativeTo: .subheadline) private var scaledCapsuleHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .subheadline) private var maximumWidth: CGFloat = 280
    // Text keeps its full accessibility scale. Decorative geometry must leave
    // room for it and for the persistent composer on the same phone screen.
    private var markSize: CGFloat { min(scaledMarkSize, 42) }
    private var capsuleHeight: CGFloat { min(scaledCapsuleHeight, 88) }

    init(mode: Mode = .idle, level: Double = 0, waveform: [Double] = []) {
        self.mode = mode; self.level = level; self.waveform = waveform; isStarting = false
    }

    init(phase: MeminaAgentVoiceCapture.Phase, level: Double, waveform: [Double], isStarting: Bool = false) {
        mode = switch phase {
        case .idle: .idle
        case .listening: .listening
        case .paused: .paused
        case .processing: .processing
        case .failed: .failed
        }
        self.level = level; self.waveform = waveform; self.isStarting = isStarting
    }

    private var title: String {
        if isStarting { return String(memina: "Microphone access") }
        return switch mode {
        case .idle: String(memina: "Ready to listen")
        case .listening: String(memina: "Listening")
        case .paused: String(memina: "Paused")
        case .processing: String(memina: "Finishing voice message")
        case .preparingSpeech: String(memina: "Preparing voice")
        case .speaking: String(memina: "Speaking")
        case .failed: String(memina: "Voice input unavailable")
        }
    }
    private var displaysAudio: Bool { mode == .listening || mode == .speaking || mode == .paused }
    private var input: Double { level.isFinite ? min(1, max(0, level)) : 0 }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 13) {
                mark
                Text(title).font(MeminaPieceFont.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(MeminaPieceTheme.text)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: capsuleHeight, alignment: .leading)
            .background(MeminaPieceTheme.raised, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.09), lineWidth: 0.5))

            Canvas { context, size in
                let samples = displaysAudio && input > 0 ? waveform : []
                let profile = MeminaAgentVoiceLine.points(samples: samples,
                    width: size.width, height: size.height, level: input)
                let details = MeminaAgentVoiceLine.points(samples: samples,
                    width: size.width, height: size.height, level: input, detailed: true)
                let envelope = MeminaAgentVoiceLine.envelopePath(profile, height: size.height)
                let innerEnvelope = MeminaAgentVoiceLine.envelopePath(details, height: size.height)
                let accent = MeminaPieceTheme.ice
                let material = Gradient(colors: [accent.opacity(0.06), accent.opacity(0.3),
                    .white.opacity(0.46), accent.opacity(0.3), accent.opacity(0.06)])

                context.drawLayer { light in
                    light.addFilter(.blur(radius: size.height * 0.075))
                    light.fill(envelope, with: .linearGradient(material,
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                }
                context.fill(envelope, with: .linearGradient(material,
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                context.fill(innerEnvelope, with: .color(.white.opacity(0.1)))
                context.stroke(envelope, with: .color(accent.opacity(mode == .paused ? 0.2 : 0.38)),
                    style: StrokeStyle(lineWidth: 0.6, lineCap: .round, lineJoin: .round))
                context.stroke(innerEnvelope, with: .color(.white.opacity(0.22)),
                    style: StrokeStyle(lineWidth: 0.55, lineCap: .round, lineJoin: .round))

                let spine = MeminaAgentVoiceLine.spinePath(samples: samples,
                    width: size.width, height: size.height)
                context.drawLayer { light in
                    light.addFilter(.blur(radius: 1.4))
                    light.stroke(spine, with: .color(.white.opacity(0.2 + input * 0.25)),
                        style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                }
                context.stroke(spine, with: .color(.white.opacity(mode == .paused ? 0.78 : 0.96)),
                    style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
            }
            .aspectRatio(typeSize.isAccessibilitySize ? 295.0 / 42.0 : 295.0 / 97.0, contentMode: .fit)
            .frame(height: typeSize.isAccessibilitySize ? 42 : nil)
            .mask(LinearGradient(colors: [.clear, .white, .white, .clear], startPoint: .leading, endPoint: .trailing))
            .accessibilityHidden(true)
        }
        .frame(maxWidth: maximumWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(mode == .listening ? "Live audio input" : mode == .speaking ? "Live audio playback" : "")
        .accessibilityIdentifier("agent-voice-indicator")
    }

    private var mark: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(hex: 0xDDDFE3), Color(hex: 0xA1A4AB), Color(hex: 0x43474F)],
                center: .init(x: 0.45, y: 0.42), startRadius: 0, endRadius: markSize * 0.66))
            .overlay {
                Canvas { context, size in
                    let samples = displaysAudio && input > 0 ? waveform : []
                    let upper = MeminaAgentVoiceLine.points(samples: samples,
                        width: size.width, height: size.height, level: input)
                    let ribbon = MeminaAgentVoiceLine.envelopePath(upper, height: size.height)
                    let spine = MeminaAgentVoiceLine.spinePath(samples: [], width: size.width, height: size.height)
                    context.drawLayer { light in
                        light.addFilter(.blur(radius: 2.4))
                        light.fill(ribbon, with: .color(.white.opacity(0.75)))
                        light.stroke(spine, with: .color(.white.opacity(0.7)), lineWidth: 3.1)
                    }
                    context.fill(ribbon, with: .color(.white.opacity(0.95)))
                    context.stroke(spine, with: .color(.white), lineWidth: 1.2)
                }
                .frame(width: markSize, height: markSize * 0.32)
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.black.opacity(0.65), lineWidth: 1.6))
            .overlay(Circle().strokeBorder(.white.opacity(0.17), lineWidth: 0.5))
            .frame(width: markSize, height: markSize)
            .shadow(color: .white.opacity(displaysAudio ? 0.04 + input * 0.16 : 0.02), radius: 3 + input * 4)
            .animation(reduceMotion || mode == .paused ? nil : .easeOut(duration: 0.12), value: input)
            .accessibilityHidden(true)
    }
}

/// Symmetric light expresses measured amplitude, rather than pretending that
/// alternating buffer extrema are a literal oscilloscope. Every geometry value
/// is determined by the supplied audio frame; silence and held pause stay exact.
nonisolated enum MeminaAgentVoiceLine {
    static func points(samples: [Double], width: CGFloat, height: CGFloat,
        level: Double? = nil, detailed: Bool = false) -> [CGPoint] {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return [] }
        let values = sanitized(samples)
        let peak = values.map(abs).max() ?? 0
        let energy = level.map { $0.isFinite ? min(1, max(0, $0)) : 0 } ?? peak
        guard values.count > 1, peak > 0.000_001, energy > 0 else {
            return [CGPoint(x: 0, y: height / 2), CGPoint(x: width, y: height / 2)]
        }
        let count = detailed ? 17 : 13
        let radius = detailed ? 3 : 7
        let amplitudes = (0..<count).map { index in
            rms(values, at: Double(index) / Double(count - 1), radius: radius)
        }
        let maximum = max(0.000_001, amplitudes.max() ?? 0)
        return amplitudes.enumerated().map { index, amplitude in
            let fraction = Double(index) / Double(count - 1)
            let taper = pow(max(0, sin(.pi * fraction)), detailed ? 1.2 : 1.8)
            let amount = min(1, amplitude / maximum) * energy * taper * (detailed ? 0.25 : 0.4)
            return CGPoint(x: CGFloat(fraction) * width,
                y: height / 2 - CGFloat(amount) * height)
        }
    }

    static func envelopePath(_ points: [CGPoint], height: CGFloat) -> Path {
        guard height.isFinite, height > 0, let first = points.first else { return Path() }
        var path = Path()
        path.move(to: first)
        appendCurve(points, to: &path, height: height)
        let mirrored = points.reversed().map { CGPoint(x: $0.x, y: height - $0.y) }
        if let start = mirrored.first { path.addLine(to: start) }
        appendCurve(mirrored, to: &path, height: height)
        path.closeSubpath()
        return path
    }

    static func spinePath(samples: [Double], width: CGFloat, height: CGFloat) -> Path {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return Path() }
        let values = sanitized(samples)
        let points = (0..<17).map { index in
            let fraction = Double(index) / 16
            let center = Int((fraction * Double(max(0, values.count - 1))).rounded())
            let low = max(0, center - 5), high = min(values.count, center + 6)
            let mean = low < high ? values[low..<high].reduce(0, +) / Double(high - low) : 0
            let taper = pow(max(0, sin(.pi * fraction)), 1.6)
            return CGPoint(x: CGFloat(fraction) * width, y: height / 2 - CGFloat(mean * taper) * height * 0.06)
        }
        var path = Path()
        if let first = points.first { path.move(to: first) }
        appendCurve(points, to: &path, height: height)
        return path
    }

    private static func sanitized(_ samples: [Double]) -> [Double] {
        Array(samples.prefix(56)).map { $0.isFinite ? min(1, max(-1, $0)) : 0 }
    }

    private static func rms(_ values: [Double], at fraction: Double, radius: Int) -> Double {
        guard !values.isEmpty else { return 0 }
        let center = Int((fraction * Double(values.count - 1)).rounded())
        let low = max(0, center - radius), high = min(values.count - 1, center + radius)
        var energy = 0.0, weight = 0.0
        for index in low...high {
            let localWeight = Double(radius + 1 - abs(index - center))
            energy += values[index] * values[index] * localWeight
            weight += localWeight
        }
        return sqrt(energy / max(1, weight))
    }

    private static func appendCurve(_ points: [CGPoint], to path: inout Path, height: CGFloat) {
        guard points.count > 1 else { return }
        for index in 0..<(points.count - 1) {
            let previous = points[max(0, index - 1)], start = points[index]
            let end = points[index + 1], following = points[min(points.count - 1, index + 2)]
            let horizontalLow = min(start.x, end.x), horizontalHigh = max(start.x, end.x)
            var first = CGPoint(x: start.x + (end.x - previous.x) / 6,
                y: start.y + (end.y - previous.y) / 6)
            var second = CGPoint(x: end.x - (following.x - start.x) / 6,
                y: end.y - (following.y - start.y) / 6)
            first.x = min(horizontalHigh, max(horizontalLow, first.x))
            second.x = min(horizontalHigh, max(horizontalLow, second.x))
            first.y = min(height, max(0, first.y))
            second.y = min(height, max(0, second.y))
            if index == 0 { first.y = start.y }
            if index == points.count - 2 { second.y = end.y }
            path.addCurve(to: end, control1: first, control2: second)
        }
    }
}

#Preview("Voice message") {
    VStack(spacing: 38) {
        MeminaAgentVoiceIndicator(mode: .idle)
        MeminaAgentVoiceIndicator(mode: .listening, level: 0.62,
            waveform: (0..<56).map { sin(Double($0) * 2.3) * pow(sin(Double($0) / 55 * .pi), 3) * 0.8 })
        MeminaAgentVoiceIndicator(mode: .paused, level: 0.4,
            waveform: (0..<56).map { sin(Double($0) * 2.3) * 0.3 })
        MeminaAgentVoiceIndicator(mode: .processing)
    }.padding(24).frame(maxWidth: .infinity).background(MeminaPieceTheme.background)
}
#endif
