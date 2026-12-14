import SwiftUI
import UIKit

struct MeminaHomeHourlyChart: View {
    let model: MeminaHomePeopleDay
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .caption2) private var axisLabelInset: CGFloat = 9
    @State private var selectedSlot: Int?
    @State private var finger = CGPoint.zero
    @State private var plotFrame = CGRect.zero
    @State private var tooltipHeight: CGFloat = 120
    private let plotHeight: CGFloat = 176
    private let colors = MeminaAppearance.dataColors
    private var inspection: MeminaHomeHourInspection? {
        guard let selectedSlot, model.hours.indices.contains(selectedSlot) else { return nil }
        return MeminaHomeHourInspection(hour: model.hours[selectedSlot], series: model.series)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) {
                Text("1 h")
                Spacer(minLength: 0)
                Text("30 min")
                Spacer(minLength: 0)
                Text("0")
            }.font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.muted)
                .frame(height: plotHeight).accessibilityHidden(true)
            VStack(spacing: 7) {
                plot
                    .frame(height: plotHeight)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("home-hourly-space")) } action: { plotFrame = $0 }
                    .overlay {
                        MeminaHourlyHoldSurface(onMove: inspect, onFinish: dismiss)
                            .accessibilityHidden(true)
                    }
                GeometryReader { proxy in
                    ForEach(axisTicks, id: \.slot) { tick in
                        axisLabel(tick.label, slot: tick.slot, size: proxy.size)
                    }
                }.frame(height: typeSize.isAccessibilitySize ? 38 : 17).accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "home-hourly-space")
        .overlay(alignment: .topLeading) {
            GeometryReader { geometry in
                if let inspection {
                    let origin = tooltipOrigin(in: geometry.size.width)
                    MeminaHourlyTooltip(inspection: inspection)
                        .frame(width: typeSize.isAccessibilitySize ? geometry.size.width : min(224, geometry.size.width))
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tooltipHeight = $0 }
                        .transaction { $0.animation = nil }
                        .offset(x: origin.x, y: origin.y)
                        // Retargetable spring gives a slight visual lag without delaying data selection.
                        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1), value: origin)
                        .transition(.opacity)
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Conversation time per hour, up to 1 hour, \(ProfileCopy.date(model.date, format: "MMM d"))")
        .accessibilityValue(inspection?.accessibilityValue ?? accessibleHours)
        .accessibilityHint("Touch and hold to inspect an hour. Adjust up or down to move between hours.")
        .accessibilityIdentifier("home-hourly-chart")
        .accessibilityAdjustableAction { direction in
            let first = model.hours.firstIndex { $0.total > 0 } ?? 0
            let current = selectedSlot ?? first
            let next = direction == .increment ? min(model.hours.count - 1, current + 1) : max(0, current - 1)
            selectForAccessibility(next)
        }
        .accessibilityAction(named: Text("Inspect hour")) {
            selectForAccessibility(model.hours.firstIndex { $0.total > 0 } ?? 0)
        }
        .accessibilityAction(.escape, dismiss)
        .onChange(of: model.interval) { dismiss() }
        .onChange(of: scenePhase) { if scenePhase != .active { dismiss() } }
        .onDisappear { selectedSlot = nil }
    }

    private var plot: some View {
        Canvas { context, size in
            let top: CGFloat = 7, height = size.height - 14
            for fraction in [0.0, 0.5, 1.0] {
                let y = top + height * (1 - fraction)
                var line = Path(); line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(MeminaPieceTheme.control), lineWidth: fraction == 0 ? 1 : 0.6)
            }
            let slot = size.width / CGFloat(max(1, model.hours.count)), width = slot * 0.72
            if let selectedSlot {
                let x = (CGFloat(selectedSlot) + 0.5) * slot
                var guide = Path(); guide.move(to: CGPoint(x: x, y: top)); guide.addLine(to: CGPoint(x: x, y: top + height))
                context.stroke(guide, with: .color(MeminaPieceTheme.text.opacity(0.3)), lineWidth: 1)
            }
            for hour in model.hours {
                let x = (CGFloat(hour.id) + 0.5) * slot - width / 2
                let totalHeight = min(1, hour.total) * height
                guard totalHeight > 0 else { continue }
                let bar = CGRect(x: x, y: top + height - totalHeight, width: width, height: totalHeight)
                var clipped = context
                clipped.opacity = selectedSlot == nil || selectedSlot == hour.id ? 1 : 0.42
                clipped.clip(to: Path(roundedRect: bar, cornerRadius: min(2, width / 2)))
                var bottom = top + height
                for (index, fraction) in hour.fractions.enumerated() where fraction > 0 {
                    let segmentHeight = fraction * height
                    let segment = Path(CGRect(x: x, y: bottom - segmentHeight, width: width, height: segmentHeight))
                    let color = colors[model.series[index].id == "others" ? 3 : index % 3]
                    MeminaHomeChartGrain.fill(segment, color: color, in: &clipped)
                    bottom -= segmentHeight
                }
            }
        }.accessibilityHidden(true)
    }

    private func inspect(_ point: CGPoint, size: CGSize) {
        guard let slot = MeminaHomeHourInspection.slot(x: point.x, width: size.width, count: model.hours.count) else { return }
        let began = selectedSlot == nil
        finger = CGPoint(x: plotFrame.minX + max(0, min(size.width, point.x)), y: point.y)
        if began {
            withAnimation(.easeOut(duration: 0.16)) { selectedSlot = slot }
        } else {
            selectedSlot = slot
        }
    }
    private func dismiss() {
        guard selectedSlot != nil else { return }
        withAnimation(.easeOut(duration: 0.12)) { selectedSlot = nil }
    }
    private func selectForAccessibility(_ slot: Int) {
        guard model.hours.indices.contains(slot) else { return }
        finger = CGPoint(x: plotFrame.minX + (CGFloat(slot) + 0.5) / CGFloat(model.hours.count) * plotFrame.width, y: 0)
        selectedSlot = slot
    }
    private func tooltipOrigin(in width: CGFloat) -> CGPoint {
        let tooltipWidth = typeSize.isAccessibilitySize ? width : min(224, width)
        let x = max(0, min(width - tooltipWidth, finger.x - tooltipWidth / 2))
        let y = typeSize.isAccessibilitySize ? 6 : max(-12, min(plotHeight - tooltipHeight, finger.y - tooltipHeight - 24))
        return CGPoint(x: x, y: y)
    }
    private func axisLabel(_ label: String, slot: Int, size: CGSize) -> some View {
        let fraction = CGFloat(slot) / CGFloat(max(1, model.hours.count))
        let x = min(size.width - axisLabelInset, max(axisLabelInset, fraction * size.width))
        return Text(label).font(MeminaPieceFont.caption2).monospacedDigit()
            .foregroundStyle(MeminaPieceTheme.muted)
            .position(x: x, y: size.height / 2)
    }
    private var axisTicks: [(slot: Int, label: String)] {
        let visible = typeSize.isAccessibilitySize ? [0, 12] : [0, 6, 12, 18]
        return model.hours.filter { visible.contains($0.clockHour) }.map {
            (slot: $0.id, label: String($0.label.prefix($0.clockMinute == 0 ? 2 : 5)))
        } + [(slot: model.hours.count, label: "24")]
    }
    private var accessibleHours: String {
        model.hours.filter { $0.total > 0 }.map {
            MeminaHomeHourInspection(hour: $0, series: model.series).accessibilityValue
        }.joined(separator: "; ")
    }
}

private struct MeminaHourlyTooltip: View {
    let inspection: MeminaHomeHourInspection
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(inspection.hour).meminaText(.counter)
                Spacer(minLength: 0)
                Text(inspection.duration).font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.muted)
            }.monospacedDigit()
            if inspection.rows.isEmpty {
                Text("No conversations").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(inspection.rows) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Circle().fill(MeminaAppearance.dataColors[row.colorIndex])
                                .frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                            let layout = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                            layout {
                                Text(row.name).font(MeminaPieceFont.caption).fixedSize(horizontal: false, vertical: true)
                                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                                Text(row.duration).meminaText(.counter).monospacedDigit()
                                    .fixedSize().foregroundStyle(MeminaPieceTheme.text)
                            }
                        }
                    }
                }
            }
        }.foregroundStyle(MeminaPieceTheme.text)
            .padding(12)
            .meminaPanel(fill: MeminaT3.raised)
    }
}

/// A long press owns the touch only after it recognizes. An ordinary swipe is left to ScrollView.
private struct MeminaHourlyHoldSurface: UIViewRepresentable {
    let onMove: (CGPoint, CGSize) -> Void
    let onFinish: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onMove: onMove, onFinish: onFinish) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        hold.minimumPressDuration = 0.3
        hold.allowableMovement = 12
        view.addGestureRecognizer(hold)
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onMove = onMove
        context.coordinator.onFinish = onFinish
    }
    @MainActor final class Coordinator: NSObject {
        var onMove: (CGPoint, CGSize) -> Void
        var onFinish: () -> Void
        init(onMove: @escaping (CGPoint, CGSize) -> Void, onFinish: @escaping () -> Void) {
            self.onMove = onMove; self.onFinish = onFinish
        }
        @objc func handle(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view else { return }
            switch gesture.state {
            case .began, .changed: onMove(gesture.location(in: view), view.bounds.size)
            case .ended, .cancelled, .failed: onFinish()
            default: break
            }
        }
    }
}
