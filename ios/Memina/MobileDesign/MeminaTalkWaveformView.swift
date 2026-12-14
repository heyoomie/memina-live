import SwiftUI

/// Speaker identity colours come from the shared chart palette: the two MDS chart accents
/// first, then the Clay data inks, so transcript, waveform and charts read as one system.
enum MeminaTalkSpeakerColor {
    private static let palette: [Color] = [
        MDSTheme.chartBlue, MDSTheme.chartOrange,
        Color(mdsHex: MeminaClayColors.sage), Color(mdsHex: MeminaClayColors.sand),
        Color(mdsHex: MeminaClayColors.mauve), Color(mdsHex: MeminaClayColors.blue)
    ]
    static func color(_ index: Int) -> Color { palette[max(0, index) % palette.count] }
}

/// The track's inputs change only with the talk, zoom and speaker selection. The playback
/// position is read by small children (playhead, navigator progress, VoiceOver value), so
/// the measured bars and rails are not redrawn while audio plays.
struct MeminaTalkWaveformView: View {
    let waveform: MeminaTalkWaveform?
    let timeline: MeminaTalkTimeline
    let voices: [TalkVoicesContent.Voice]
    let player: AudioPlayerService
    let selected: Set<String>
    let loading: Bool
    let unavailableMessage: String?
    let seek: (Double) -> Void
    let explore: () -> Void
    let scrubbing: (Bool) -> Void
    @Binding var range: MeminaTalkTimeRange
    @State private var navigatorRange: MeminaTalkTimeRange?
    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 14
    private var topRail: CGFloat { max(20, labelHeight + 6) }
    private var duration: Double { timeline.duration }
    private var zoom: Double { duration / max(0.001, range.span) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(TalkVoicesContent.timestamp(range.start))
                Text(" to ").foregroundStyle(T3LoginTheme.muted)
                Text(TalkVoicesContent.timestamp(range.end))
                Spacer(minLength: 8)
                Button { changeZoom(zoom / 2) } label: {
                    MeminaPieceIcon("zoom-out", size: 21, scales: false).frame(width: 44, height: 44).contentShape(.rect)
                }.disabled(zoom <= 1.01).accessibilityLabel("Zoom out").accessibilityIdentifier("talk-wave-zoom-out")
                Button { changeZoom(1) } label: {
                    Text(zoom.formatted(.number.precision(.fractionLength(0...1)).locale(MeminaLanguage.shared.locale)) + "×")
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }.accessibilityLabel("Show whole recording").accessibilityIdentifier("talk-wave-zoom-reset")
                Button { changeZoom(zoom * 2) } label: {
                    MeminaPieceIcon("zoom-in", size: 21, scales: false).frame(width: 44, height: 44).contentShape(.rect)
                }.disabled(zoom >= 15.99 || duration == 0)
                    .accessibilityLabel("Zoom in").accessibilityIdentifier("talk-wave-zoom-in")
            }.meminaText(.counter).monospacedDigit()
                .buttonStyle(T3HomeControlStyle(visualHeight: 36))

            GeometryReader { _ in
                MeminaTalkWaveCanvas(peaks: waveform?.peaks ?? [], passages: timeline.passages,
                    voices: voices, labelHeight: labelHeight, topRail: topRail, duration: duration, rangeStart: range.start, rangeSpan: range.span,
                    selected: selected, filtering: selected.isEmpty ? 0 : 1, player: player)
                    .overlay {
                        if waveform == nil {
                            if loading && unavailableMessage == nil {
                                MeminaProgressMessage(title: String(memina: "Loading audio"))
                                    .padding(12).background(T3LoginTheme.background)
                            } else {
                                MeminaEmptyCard(title: Text(verbatim: unavailableMessage ?? String(memina: "Audio unavailable")))
                                    .background(T3LoginTheme.background)
                            }
                        }
                    }
                    .overlay {
                        MeminaTalkWaveGestureSurface(range: $range, duration: duration, seek: seek, explore: explore,
                            playbackTime: { player.currentTime }, scrubbing: scrubbing)
                    }
            }.frame(height: topRail + 127 + labelHeight * 2)
                .accessibilityElement(children: .ignore).accessibilityLabel("Recording waveform")
                .modifier(MeminaTalkWaveAccessibility(player: player, timeline: timeline, voices: voices))
                .accessibilityHint("Tap to seek. Pinch to zoom. Drag the enlarged track to browse, or drag the playhead to seek. Swipe up or down to move five seconds")
                .accessibilityAdjustableAction { direction in seek(player.currentTime + (direction == .increment ? 5 : -5)) }
                .accessibilityIdentifier("talk-waveform")

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    MeminaTalkNavigatorWave(peaks: waveform?.peaks ?? [], player: player)
                        .frame(height: 18)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(T3LoginTheme.text.opacity(0.06))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(T3LoginTheme.muted.opacity(0.5), lineWidth: 1) }
                        .frame(width: max(12, proxy.size.width * range.span / max(1, duration)), height: 28)
                        .offset(x: proxy.size.width * range.start / max(1, duration))
                }.frame(height: 44).contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let width = max(1, proxy.size.width)
                        if navigatorRange == nil {
                            explore()
                            let point = value.startLocation.x / width * duration
                            // Touching outside the window brings that section into view;
                            // grabbing inside preserves the finger's offset in the window.
                            navigatorRange = zoom > 1.01 && !(range.start...range.end).contains(point)
                                ? range.panned(to: point - range.span / 2, duration: duration) : range
                            if zoom <= 1.01 { scrubbing(true) }
                        }
                        guard let initial = navigatorRange else { return }
                        if initial.span < duration * 0.99 {
                            range = initial.panned(to: initial.start + value.translation.width / width * duration, duration: duration)
                        } else { seek(value.location.x / width * duration) }
                    }.onEnded { _ in
                        if let initial = navigatorRange, initial.span >= duration * 0.99 { scrubbing(false) }
                        navigatorRange = nil
                    })
            }.frame(height: 44)
                .accessibilityElement(children: .ignore).accessibilityLabel("Visible recording range")
                .accessibilityValue(String(memina: "\(TalkVoicesContent.timestamp(range.start)) to \(TalkVoicesContent.timestamp(range.end))"))
                .accessibilityHint("Drag the window to browse the recording. Tap outside it to move to another section")
                .accessibilityAdjustableAction { direction in
                    explore()
                    range = range.panned(to: range.start + (direction == .increment ? range.span / 2 : -range.span / 2), duration: duration)
                }.accessibilityIdentifier("talk-wave-navigator")
        }
    }

    private func changeZoom(_ scale: Double) {
        explore()
        let time = player.currentTime
        let anchor = (range.start...range.end).contains(time) ? time : range.time(at: 0.5)
        range = range.zoomed(to: scale, duration: duration, anchor: anchor, fraction: range.fraction(at: anchor))
    }
}

/// The spoken value follows playback; only this modifier observes the clock.
private struct MeminaTalkWaveAccessibility: ViewModifier {
    let player: AudioPlayerService
    let timeline: MeminaTalkTimeline
    let voices: [TalkVoicesContent.Voice]
    func body(content: Content) -> some View {
        // Whole seconds are enough for speech and keep equal values from re-announcing.
        let time = (player.progress * player.duration).rounded(.down)
        content.accessibilityValue(description(at: time))
    }
    private func description(at time: Double) -> String {
        let active = timeline.activeIDs(at: time)
        var names: [String] = []
        for passage in timeline.passages where active.contains(passage.id) {
            let voice = voices.first { $0.id == passage.voiceID }
            let name = voice.map { $0.suggested ? String(memina: "\($0.name), possible match") : $0.name } ?? String(memina: "Overlapping voices")
            if !names.contains(name) { names.append(name) }
        }
        return ([TalkVoicesContent.spokenTime(time)] + names).joined(separator: ", ")
    }
}

/// The overview strip shows progress at bar resolution, so it redraws when a bar changes
/// colour rather than at every clock sample.
private struct MeminaTalkNavigatorWave: View {
    let peaks: [Double]
    let player: AudioPlayerService
    var body: some View {
        let progress = player.duration > 0 ? (player.progress * 240).rounded() / 240 : 0
        MeminaMeasuredWave(peaks: peaks, progress: progress, tint: T3LoginTheme.muted)
    }
}

/// Waveform and gestures use the same immediate transform, including during a
/// pinch. Only speaker highlighting interpolates; the hit target never lags.
private struct MeminaTalkWaveCanvas: View, Animatable {
    let peaks: [Double]
    let passages: [MeminaTalkTimeline.Passage]
    let voices: [TalkVoicesContent.Voice]
    let labelHeight: CGFloat
    let topRail: CGFloat
    let duration: Double
    var rangeStart: Double
    var rangeSpan: Double
    let selected: Set<String>
    var filtering: Double
    let player: AudioPlayerService
    var animatableData: Double {
        get { filtering }
        set { filtering = newValue }
    }
    var body: some View {
        Canvas { context, size in
            let span = max(0.001, rangeSpan)
            let visible = passages.filter { ($0.end ?? $0.start) >= rangeStart && $0.start <= rangeStart + span }
            let width = size.width
            let middle = topRail + 53
            let bottomRail = topRail + 106
            let rulerTop = bottomRail + labelHeight + 15
            let bars = max(1, Int(width / 4.3))
            for index in 0..<bars {
                let start = rangeStart + Double(index) / Double(bars) * span
                let end = start + span / Double(bars)
                let low = min(peaks.count, max(0, Int(start / max(0.001, duration) * Double(peaks.count))))
                let high = min(peaks.count, max(low + 1, Int(end / max(0.001, duration) * Double(peaks.count))))
                let peak = low < high ? peaks[low..<high].max() ?? 0 : 0
                let magnitude = pow(peak, 0.65)
                let height = max(2, magnitude * 70)
                let matches = visible.filter { $0.start < end && ($0.end ?? $0.start) > start }
                let chosen = matches.first { $0.voiceID.map(selected.contains) == true }
                let color = chosen.map { MeminaTalkSpeakerColor.color($0.lane) } ?? T3LoginTheme.text
                let opacity = chosen != nil ? 1.0 : 0.78 - filtering * 0.62
                let bar = Path(roundedRect: .init(x: Double(index) / Double(bars) * width + 1,
                    y: middle - height / 2, width: 2.4, height: height), cornerRadius: 1.2)
                context.fill(bar, with: .color(color.opacity(opacity)))
            }
            for passage in visible {
                let rawLeft = (passage.start - rangeStart) / span * width
                let rawRight = ((passage.end ?? passage.start) - rangeStart) / span * width
                let left = max(1, rawLeft)
                let right = min(width - 1, rawRight)
                let upper = passage.lane % 2 == 0
                // Voice color identifies the speaker; all turns share two level rails.
                let y = upper ? topRail : bottomRail
                let direction = upper ? 1.0 : -1.0
                let color = passage.voiceID == nil ? T3LoginTheme.muted : MeminaTalkSpeakerColor.color(passage.lane)
                let chosen = passage.voiceID.map(selected.contains) == true
                let opacity = chosen ? 1.0 : 0.88 - filtering * 0.70

                guard passage.end != nil else {
                    // An untimed ending remains a cue, never an invented interval.
                    var cue = Path()
                    cue.move(to: .init(x: left, y: y))
                    cue.addLine(to: .init(x: left, y: y + direction * 4))
                    context.stroke(cue, with: .color(color.opacity(opacity)),
                                   style: .init(lineWidth: 1.5, lineCap: .round))
                    continue
                }
                guard right > left else { continue }
                let length = right - left
                let depth = min(4.5, length * 0.3)
                let shoulder = min(5.5, length / 2)
                // A cropped interval continues straight through the viewport edge.
                // Only actual source boundaries turn inward toward the waveform.
                let startsHere = rawLeft >= 0
                let endsHere = rawRight <= width
                var bracket = Path()
                bracket.move(to: .init(x: left, y: y + (startsHere ? direction * depth : 0)))
                if startsHere {
                    bracket.addCurve(to: .init(x: left + shoulder, y: y),
                        control1: .init(x: left, y: y + direction * depth * 0.28),
                        control2: .init(x: left + shoulder * 0.28, y: y))
                }
                bracket.addLine(to: .init(x: right - (endsHere ? shoulder : 0), y: y))
                if endsHere {
                    bracket.addCurve(to: .init(x: right, y: y + direction * depth),
                        control1: .init(x: right - shoulder * 0.28, y: y),
                        control2: .init(x: right, y: y + direction * depth * 0.28))
                }
                var tint = bracket
                tint.addLine(to: .init(x: right, y: y + direction * depth))
                tint.addLine(to: .init(x: left, y: y + direction * depth))
                tint.closeSubpath()
                context.fill(tint, with: .color(color.opacity((chosen ? 0.10 : 0.045) * opacity)))
                context.stroke(bracket, with: .color(color.opacity(opacity)),
                               style: .init(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            drawSpeakerLabels(context: context, visible: visible, width: width, span: span,
                              bottomRail: bottomRail)
            // Large text on a narrow screen keeps fewer, evenly spaced times instead of overlapping them.
            let widest = context.resolve(Text(TalkVoicesContent.timestamp(rangeStart + span))
                .font(MeminaPieceFont.caption2).monospacedDigit())
                .measure(in: .init(width: CGFloat.greatestFiniteMagnitude, height: labelHeight)).width
            let intervals = [4, 2].first { width / CGFloat($0) >= widest * 1.5 + 8 } ?? 1
            for index in 0...intervals {
                let x = width * Double(index) / Double(intervals)
                var tick = Path()
                tick.move(to: .init(x: x, y: rulerTop)); tick.addLine(to: .init(x: x, y: rulerTop + 4))
                context.stroke(tick, with: .color(T3LoginTheme.muted.opacity(0.4)), lineWidth: 1)
                let label = Text(TalkVoicesContent.timestamp(rangeStart + span * Double(index) / Double(intervals)))
                    .font(MeminaPieceFont.caption2).monospacedDigit().foregroundStyle(T3LoginTheme.muted)
                context.draw(label, at: .init(x: x, y: rulerTop + 6 + labelHeight / 2),
                             anchor: index == 0 ? .leading : index == intervals ? .trailing : .center)
            }
        }
        .overlay {
            MeminaTalkPlayhead(player: player, rangeStart: rangeStart, rangeSpan: rangeSpan, topRail: topRail)
        }
        .clipped()
    }

    private func drawSpeakerLabels(context: GraphicsContext, visible: [MeminaTalkTimeline.Passage],
                                   width: CGFloat, span: Double, bottomRail: CGFloat) {
        for side in 0...1 {
            let intervals = visible.filter { $0.lane % 2 == side }.map { passage in
                let left = min(width, max(0, (passage.start - rangeStart) / span * width))
                let right = min(width, max(left, ((passage.end ?? passage.start) - rangeStart) / span * width))
                return (passage: passage, center: (left + right) / 2)
            }.sorted { $0.center < $1.center }
            for (index, interval) in intervals.enumerated() {
                // Adjacent labels own separate horizontal slots, even for overlapping speech.
                let left = index == 0 ? 1 : (intervals[index - 1].center + interval.center) / 2 + 3
                let right = index == intervals.count - 1 ? width - 1 : (interval.center + intervals[index + 1].center) / 2 - 3
                guard right > left else { continue }
                let passage = interval.passage
                let voice = voices.first { $0.id == passage.voiceID }
                let color = passage.voiceID == nil ? T3LoginTheme.muted : MeminaTalkSpeakerColor.color(passage.lane)
                let chosen = passage.voiceID.map(selected.contains) == true
                let opacity = chosen ? 1.0 : 0.92 - filtering * 0.14
                let variants = [voice?.timelineName ?? String(memina: "Voices"), voice?.timelineInitials ?? "?"]
                for name in variants {
                    let text = context.resolve(Text(name).font(BandTextRole.badge.font)
                        .foregroundStyle(color.opacity(opacity)))
                    let measured = text.measure(in: .init(width: .greatestFiniteMagnitude, height: labelHeight))
                    guard measured.width <= right - left else { continue }
                    let x = min(right - measured.width / 2, max(left + measured.width / 2, interval.center))
                    let y = side == 0 ? topRail - 5 - labelHeight / 2 : bottomRail + 5 + labelHeight / 2
                    context.draw(text, at: .init(x: x, y: y))
                    break
                }
            }
        }
    }
}

/// Only the playhead uses the display cadence; waveform sampling and labels stay outside it.
private struct MeminaTalkPlayhead: View {
    let player: AudioPlayerService
    let rangeStart: Double
    let rangeSpan: Double
    let topRail: CGFloat
    @Environment(\.scenePhase) private var scene

    var body: some View {
        // This is a position readout, so Reduce Motion retains its direct audio-time movement.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !player.isPlaying || scene != .active)) { _ in
            let time = player.currentTime
            Canvas { context, size in
                let span = max(0.001, rangeSpan)
                guard time >= rangeStart, time <= rangeStart + span else { return }
                let x = min(size.width - 3, max(3, (time - rangeStart) / span * size.width))
                let top = topRail + 12, bottom = topRail + 94
                var cursor = Path()
                cursor.move(to: .init(x: x, y: top)); cursor.addLine(to: .init(x: x, y: bottom))
                context.stroke(cursor, with: .color(T3LoginTheme.background),
                               style: .init(lineWidth: 3.5, lineCap: .round))
                context.stroke(cursor, with: .color(T3LoginTheme.text),
                               style: .init(lineWidth: 1.5, lineCap: .round))
                for y in [top, bottom] {
                    context.fill(Path(ellipseIn: .init(x: x - 3, y: y - 3, width: 6, height: 6)),
                                 with: .color(T3LoginTheme.text))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension TalkVoicesContent.Voice {
    var timelineName: String {
        let first = kind == .unknown ? name : String(name.split(separator: " ").first ?? "")
        return first + (suggested ? "?" : "")
    }
    var timelineInitials: String {
        let parts = name.split(separator: " ")
        let initials = kind == .unknown
            ? "U" + String(parts.last ?? "")
            : parts.prefix(2).map { String($0.prefix(1)) }.joined().uppercased()
        return (initials.isEmpty ? "?" : initials) + (suggested ? "?" : "")
    }
}

struct MeminaTalkSpeakerFilters: View {
    let voices: [TalkVoicesContent.Voice]
    @Binding var selected: Set<String>
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var motion: Animation? { reduced ? nil : T3LoginTheme.transition }
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(voices.enumerated()), id: \.element.id) { index, voice in
                    let active = selected.contains(voice.id)
                    let color = MeminaTalkSpeakerColor.color(index)
                    Button {
                        withAnimation(motion) {
                            if active { selected.remove(voice.id) } else { selected.insert(voice.id) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            PersonAvatar(recipe: voice.avatar, photoData: voice.photoData, size: 18)
                            Text(voice.timelineName).meminaText(.caption)
                                .foregroundStyle(T3LoginTheme.text)
                                .lineLimit(1).fixedSize(horizontal: true, vertical: true)
                                .accessibilityIdentifier("talk-speaker-name-\(index)")
                            Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
                        }.padding(.horizontal, 7).frame(minHeight: 30)
                            .background(active ? T3LoginTheme.input.opacity(0.72) : T3LoginTheme.control,
                                        in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control))
                            .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control).strokeBorder(active ? color : T3LoginTheme.border, lineWidth: 1) }
                            .frame(minHeight: 44).contentShape(.rect)
                    }.accessibilityLabel(voice.name + ", " + voice.status)
                        .accessibilityHint("Highlight this speaker on the recording")
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityIdentifier("talk-speaker-filter-\(index)")
                }
            }
        }.scrollIndicators(.hidden)
            .accessibilityIdentifier("talk-speakers-scroll")
            .buttonStyle(T3HomeControlStyle(visualHeight: 36))
    }
}
