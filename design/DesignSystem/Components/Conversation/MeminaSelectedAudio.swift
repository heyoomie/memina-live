import SwiftUI
import AVFoundation

/// 38. A recording revision supplies every timed visual. Words retain their IDs
/// through adjacent reveals; seeking invalidates flights, rate changes do not.
struct MeminaConversationTimeline: View {
    let data: MeminaConversationAudio
    let onOpenSource: (String, Double) -> Void
    @State private var transport: MeminaConversationTransport
    @State private var expanded = false
    @State private var zoom = 1.0
    @State private var fullTranscript = false
    @State private var hasStarted = false
    @State private var absorbed = Set<String>()
    @State private var flights: [PhraseFlight] = []
    @State private var frames: [String: CGRect] = [:]
    @State private var visible = true
    @State private var scrubWasPlaying = false
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    private struct PhraseFlight: Identifiable {
        let id = UUID()
        let segment: MeminaConversationAudio.Segment
        let epoch: Int
        let began = Date.now
        let from: CGRect
        let to: CGRect
    }
    init(data: MeminaConversationAudio, initialTime: Double = 0,
         onOpenSource: @escaping (String, Double) -> Void = { _, _ in }) {
        self.data = data; self.onOpenSource = onOpenSource
        _transport = State(initialValue: MeminaConversationTransport(data: data, initialTime: initialTime))
        _hasStarted = State(initialValue: initialTime > 0)
    }
    private var current: MeminaConversationAudio.Segment? {
        data.segment(at: transport.time) ?? (transport.time == 0 ? data.segments.first : nil)
    }
    private var motion: Animation? { reduced ? nil : .spring(duration: 0.5, bounce: 0.04) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(data.title).font(MeminaPieceFont.title3)
                    Text(data.speakers.map(\.name).joined(separator: ", "))
                        .font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button { withAnimation(motion) { expanded.toggle() } } label: {
                    MeminaPieceIcon("chevron-down")
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: 44, height: 44)
                }.accessibilityLabel(expanded ? "Collapse track" : "Expand track")
                    .accessibilityIdentifier("selected-38-expand")
            }
            if let error = data.validationError {
                Text(error).font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
            } else {
                track
                transportControls
                MeminaAudioScrubber(progress: transport.time / data.duration) { hasStarted = true; transport.seek($0 * data.duration) }
                phrase
                HStack {
                    Button { withAnimation(motion) { fullTranscript.toggle() } } label: {
                        Text(fullTranscript ? "Hide transcript" : "Full transcript")
                            .font(MeminaPieceFont.footnote).frame(minHeight: 44)
                    }.accessibilityIdentifier("selected-38-transcript")
                    Spacer()
                    Text("\(data.speakers.count) people").font(MeminaPieceFont.caption)
                        .foregroundStyle(MeminaPieceTheme.muted)
                }
                if fullTranscript {
                    ForEach(data.segments) { segment in
                        Button {
                            transport.seek(segment.start)
                            hasStarted = true
                            onOpenSource(segment.id, segment.start)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(data.speaker(segment.speakerID)?.name ?? "Unidentified")
                                    Spacer()
                                    Text(Self.timestamp(segment.start)).monospacedDigit()
                                }.font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                                Text(segment.text).font(MeminaPieceFont.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.vertical, 8)
                        }.accessibilityIdentifier("selected-38-line-" + segment.id)
                    }
                }
            }
            if let error = transport.error {
                Text(error).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.error)
                    .accessibilityIdentifier("selected-38-error")
            }
        }
        .buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.text)
        .coordinateSpace(name: "conversation-flight")
        .onPreferenceChange(MeminaAudioFrameKey.self) { frames.merge($0, uniquingKeysWith: { _, new in new }) }
        .overlay { flightLayer }
        .onChange(of: transport.time) { old, time in
            guard transport.phase == .playing || transport.phase == .ended else { return }
            for segment in data.segments where old < segment.end && time >= segment.end {
                absorb(segment)
            }
        }
        .onChange(of: transport.epoch) { _, _ in flights.removeAll(); absorbed.removeAll() }
        .onChange(of: data.revision) { _, _ in flights.removeAll(); absorbed.removeAll(); frames.removeAll(); transport.replace(data) }
        .onChange(of: reduced) { _, still in
            if still { for flight in flights { absorbed.insert(flight.segment.id) }; flights.removeAll() }
        }
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0; if !$0 { transport.pause(); flights.removeAll() } }
        .onChange(of: scene) { _, phase in if phase != .active { transport.pause(); flights.removeAll() } }
        .onDisappear { transport.stop(); flights.removeAll() }
    }

    private var track: some View {
        GeometryReader { viewport in
            ScrollView(.horizontal) {
                VStack(spacing: 8) {
                    HStack {
                        ForEach(0..<6, id: \.self) { index in
                            Text(Self.timestamp(data.duration * Double(index) / 5))
                                .font(MeminaPieceFont.caption2).monospacedDigit()
                            if index < 5 { Spacer(minLength: 0) }
                        }
                    }.foregroundStyle(MeminaPieceTheme.muted)
                    ZStack(alignment: .leading) {
                        MeminaMeasuredWave(peaks: data.peaks, progress: transport.time / data.duration)
                        ForEach(data.segments) { segment in
                            let color = Color(hex: data.speaker(segment.speakerID)?.colorHex ?? MeminaReferenceColors.dataSilver)
                            RoundedRectangle(cornerRadius: 5)
                                .fill(color.opacity(current?.id == segment.id ? 0.13 : 0.04))
                                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(absorbed.contains(segment.id) ? 0.8 : 0.2)))
                                .frame(width: max(1, viewport.size.width * zoom * (segment.end - segment.start) / data.duration))
                                .background(frameReader(segment.id))
                                .offset(x: viewport.size.width * zoom * segment.start / data.duration)
                        }
                        Rectangle().fill(MeminaPieceTheme.text).frame(width: 1)
                            .offset(x: viewport.size.width * zoom * transport.time / data.duration)
                            .animation(reduced || transport.phase != .playing ? nil : .linear(duration: 0.033), value: transport.time)
                    }
                    .frame(height: expanded ? 156 : 84)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        if !scrubWasPlaying, transport.phase == .playing { scrubWasPlaying = true; transport.pause() }
                        transport.seek(value.location.x / (viewport.size.width * zoom) * data.duration)
                        hasStarted = true
                    }.onEnded { _ in if scrubWasPlaying { scrubWasPlaying = false; transport.play() } })
                }.frame(width: viewport.size.width * zoom)
            }.scrollIndicators(.hidden)
        }.frame(height: expanded ? 184 : 112)
        .accessibilityElement(children: .ignore).accessibilityLabel("Conversation track")
        .accessibilityValue(Self.timestamp(transport.time))
        .accessibilityAdjustableAction { direction in transport.seek(transport.time + (direction == .increment ? 3 : -3)) }
    }

    private var transportControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { playControl; timeLabel; Spacer(minLength: 0); rateControl; zoomControls }
            VStack(alignment: .leading, spacing: 4) {
                HStack { playControl; timeLabel; Spacer(); rateControl }
                zoomControls
            }
        }
    }
    private var playControl: some View {
        Button { hasStarted = true; if transport.phase == .playing { transport.pause() } else { transport.play() } } label: {
            MeminaPlaybackGlyph(progress: transport.phase == .playing ? 1 : 0)
                .fill(MeminaPieceTheme.ink).frame(width: 22, height: 22)
                .frame(width: 44, height: 44).background(MeminaPieceTheme.text, in: Circle())
                .animation(reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.42), value: transport.phase)
        }.accessibilityLabel(transport.phase == .playing ? "Pause recording" : "Play recording")
            .accessibilityIdentifier("selected-38-play")
    }
    private var timeLabel: some View {
        Text(Self.timestamp(transport.time) + " / " + Self.timestamp(data.duration))
            .font(MeminaPieceFont.caption).monospacedDigit().fixedSize()
    }
    private var rateControl: some View {
        Button {
            let values = [1.0, 1.25, 1.5, 2]
            transport.setRate(values[((values.firstIndex(of: transport.rate) ?? 0) + 1) % values.count])
        } label: {
            Text(transport.rate.formatted(.number.precision(.fractionLength(0...2))) + "×")
                .font(MeminaPieceFont.caption).frame(minWidth: 44, minHeight: 44)
        }.accessibilityLabel("Playback speed").accessibilityIdentifier("selected-38-rate")
    }
    private var zoomControls: some View {
        HStack(spacing: 0) {
            Button { withAnimation(motion) { zoom = max(1, zoom - 0.5) } } label: {
                Capsule().frame(width: 15, height: 1.6).frame(width: 44, height: 44)
            }.disabled(zoom == 1).accessibilityLabel("Zoom out")
            Button { withAnimation(motion) { zoom = min(4, zoom + 0.5) } } label: {
                MeminaPieceIcon("plus", size: 17).frame(width: 44, height: 44)
            }.disabled(zoom == 4).accessibilityLabel("Zoom in").accessibilityIdentifier("selected-38-zoom")
        }
    }
    @ViewBuilder private var phrase: some View {
        if let segment = current, !absorbed.contains(segment.id) {
            phraseContent(segment, complete: false)
                .background(frameReader("phrase-" + segment.id))
                .opacity(flights.contains { $0.segment.id == segment.id } ? 0 : 1)
        } else if flights.isEmpty {
            Text(transport.phase == .ended ? "Choose a moment in the track" : "Return to a moment in the conversation")
                .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        } else {
            Color.clear.frame(height: 72)
        }
    }
    private func phraseContent(_ segment: MeminaConversationAudio.Segment, complete: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                let speaker = data.speaker(segment.speakerID)
                Text(speaker?.name ?? "Unidentified").font(MeminaPieceFont.footnote)
                    .foregroundStyle(Color(hex: speaker?.colorHex ?? MeminaReferenceColors.dataSilver))
                Spacer()
                Text(Self.timestamp(segment.start)).font(MeminaPieceFont.caption2).monospacedDigit()
            }
            if segment.words.isEmpty {
                Text(segment.text).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
            } else {
                MeminaTimedWordsLayout {
                    ForEach(segment.words) { word in
                        let shown = complete || !hasStarted || transport.time >= word.start
                        Text(word.text).font(MeminaPieceFont.title3)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(!complete && transport.time < word.end && shown
                                ? Color(hex: data.speaker(segment.speakerID)?.colorHex ?? MeminaReferenceColors.blue)
                                : MeminaPieceTheme.text)
                            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 5).blur(radius: shown ? 0 : 2)
                            .animation(reduced || complete ? nil : .easeOut(duration: 0.26), value: shown)
                            .accessibilityHidden(!shown)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func frameReader(_ id: String) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: MeminaAudioFrameKey.self, value: [id: proxy.frame(in: .named("conversation-flight"))])
        }
    }
    private func absorb(_ segment: MeminaConversationAudio.Segment) {
        guard !absorbed.contains(segment.id), !flights.contains(where: { $0.segment.id == segment.id }) else { return }
        if reduced { absorbed.insert(segment.id); return }
        guard let from = frames["phrase-" + segment.id], let to = frames[segment.id] else { absorbed.insert(segment.id); return }
        flights.append(.init(segment: segment, epoch: transport.epoch, from: from, to: to))
    }
    private var flightLayer: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: flights.isEmpty || !visible || scene != .active || reduced)) { tick in
            ZStack(alignment: .topLeading) {
                ForEach(flights) { flight in
                    let p = min(1, max(0, tick.date.timeIntervalSince(flight.began) / 0.82))
                    let travel = 1 - pow(1 - p, 3)
                    let destination = frames[flight.segment.id] ?? flight.to
                    phraseContent(flight.segment, complete: true).padding(10)
                        .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                        .frame(width: flight.from.width)
                        .scaleEffect(1 - travel * 0.86, anchor: .top)
                        .opacity(1 - max(0, (p - 0.58) / 0.42)).blur(radius: p * 2)
                        .position(x: flight.from.midX + (destination.midX - flight.from.midX) * travel + sin(p * .pi) * 18,
                                  y: flight.from.minY + (destination.midY - flight.from.minY) * pow(travel, 0.85) + flight.from.height / 2)
                        .task {
                            do { try await Task.sleep(for: .milliseconds(820)) } catch { return }
                            guard flights.contains(where: { $0.id == flight.id }), transport.epoch == flight.epoch else { return }
                            absorbed.insert(flight.segment.id); flights.removeAll { $0.id == flight.id }
                        }
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    static func timestamp(_ time: Double) -> String {
        let seconds = time.isFinite ? Int(max(0, time)) : 0
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct MeminaAudioFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, new in new }) }
}

struct MeminaTimedWordsLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let boxes = positions(width: width, subviews: subviews)
        return CGSize(width: width, height: boxes.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, rect) in zip(subviews, positions(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                proposal: .init(width: rect.width, height: rect.height))
        }
    }
    private func positions(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { view in
            let wanted = view.sizeThatFits(.unspecified)
            let size = view.sizeThatFits(.init(width: min(max(1, width), wanted.width), height: nil))
            if x > 0, x + size.width > width { x = 0; y += row + 6; row = 0 }
            let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
            x += size.width + 6; row = max(row, size.height)
            return rect
        }
    }
}

struct MeminaPlaybackGlyph: Shape {
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }
    func path(in rect: CGRect) -> Path {
        let p = min(1, max(0, progress))
        let starts = [[CGPoint(x: 6, y: 4), .init(x: 6, y: 28), .init(x: 26, y: 16), .init(x: 26, y: 16)], Array(repeating: CGPoint(x: 26, y: 16), count: 4)]
        let ends = [[CGPoint(x: 6, y: 6), .init(x: 6, y: 26), .init(x: 12, y: 26), .init(x: 12, y: 6)], [CGPoint(x: 20, y: 6), .init(x: 20, y: 26), .init(x: 26, y: 26), .init(x: 26, y: 6)]]
        var path = Path()
        for (from, to) in zip(starts, ends) {
            let points = zip(from, to).map { a, b in CGPoint(x: rect.minX + (a.x + (b.x - a.x) * p) / 32 * rect.width,
                y: rect.minY + (a.y + (b.y - a.y) * p) / 32 * rect.height) }
            path.move(to: points[0]); for point in points.dropFirst() { path.addLine(to: point) }; path.closeSubpath()
        }
        return path
    }
}

struct MeminaMeasuredWave: View {
    let peaks: [Double]
    var progress = 0.0
    var tint: Color = MeminaPieceTheme.text
    var body: some View {
        Canvas { context, size in
            let count = min(peaks.count, max(1, Int(size.width / 3)))
            guard count > 0 else { return }
            for index in 0..<count {
                let lower = index * peaks.count / count, upper = max(lower + 1, (index + 1) * peaks.count / count)
                let sample = peaks[lower..<min(peaks.count, upper)].filter(\.isFinite).map { min(1, max(0, $0)) }.max() ?? 0
                let height = max(1, size.height * sample)
                let x = CGFloat(index) / CGFloat(count) * size.width
                let bar = Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: 1.6, height: height), cornerRadius: 0.8)
                context.fill(bar, with: .color(tint.opacity(Double(index) / Double(count) <= progress ? 0.9 : 0.32)))
            }
        }.accessibilityHidden(true)
    }
}

struct MeminaAudioScrubber: View {
    let progress: Double
    let onSeek: (Double) -> Void
    private var fraction: Double { progress.isFinite ? min(1, max(0, progress)) : 0 }
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(MeminaPieceTheme.control).frame(height: 2)
                Capsule().fill(MeminaPieceTheme.ice).frame(width: proxy.size.width * fraction, height: 2)
                Circle().fill(MeminaPieceTheme.ice).frame(width: 9, height: 9).offset(x: max(0, proxy.size.width - 9) * fraction)
            }.frame(height: 44).contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in onSeek(min(1, max(0, value.location.x / max(1, proxy.size.width)))) })
        }.frame(height: 44).accessibilityElement(children: .ignore).accessibilityLabel("Playback position")
            .accessibilityValue("\(Int(fraction * 100)) percent")
            .accessibilityAdjustableAction { direction in onSeek(min(1, max(0, fraction + (direction == .increment ? 0.05 : -0.05)))) }
    }
}
