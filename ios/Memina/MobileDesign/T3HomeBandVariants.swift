import SwiftUI

/// Temporary comparison requested by the user after rejecting proposal 2.
/// Original remains the default. Selecting a study never persists a preference.
enum T3HomeBandVariant: String, CaseIterable, Identifiable {
    case original = "Original"
    case compact = "1"
    case integrated = "3"
    var id: Self { self }
}

struct T3HomeBandVariantContent: View {
    let variant: T3HomeBandVariant
    let telemetry: MeminaDeviceTelemetry
    let batteryTone: Color
    private var percent: Int? { telemetry.status.validBatteryPercent }

    var body: some View {
        HStack(spacing: 4) {
            mark(size: variant == .compact ? 20 : 28, integratesCharge: variant == .integrated)
            T3HomeBatteryPercentage(percent: percent, charging: telemetry.charging, role: variant == .compact ? .label : .badge, chargingSpacing: 1)
                .foregroundStyle(percent.map { $0 <= 30 ? batteryTone : T3LoginTheme.text } ?? T3LoginTheme.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func mark(size: CGFloat, integratesCharge: Bool) -> some View {
        ZStack {
            if integratesCharge, let percent {
                T3HomeBandFill(percent: percent, tone: batteryTone)
            }
            Image("MeminaHomeBandMark").renderingMode(.template).resizable().scaledToFit()
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) {
            MeminaBandMicrophoneIndicator(state: telemetry.status.microphone)
                .offset(x: 5, y: -3)
        }
    }
}

/// Same numeric transition as the onboarding countdown, with direction inferred from the actual value.
struct T3HomeBatteryPercentage: View {
    let percent: Int?
    let charging: Bool
    let role: MeminaTextRole
    var chargingIconSize: CGFloat = 10
    var chargingSpacing: CGFloat = 2
    var chargingIconColor: Color = T3LoginTheme.text
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduced: Bool { appReduced }
    private var motion: Animation? { reduced ? nil : T3LoginTheme.transition }

    var body: some View {
        HStack(spacing: chargingSpacing) {
            Text(verbatim: percent.map { "\($0)%" } ?? "N/A")
                .meminaText(role).monospacedDigit()
                .contentTransition(motion == nil || percent == nil ? .identity : .numericText(value: Double(percent ?? 0)))
                .animation(motion, value: percent)
            T3LoginIcon(name: "zap", size: chargingIconSize)
                .foregroundStyle(chargingIconColor)
                .opacity(charging ? 1 : 0)
                .animation(motion, value: charging)
                .accessibilityHidden(true)
        }
    }
}

/// Only this tiny fill redraws at 30 Hz. The header and its telemetry keep their existing 1 Hz schedule.
private struct T3HomeBandFill: View {
    let percent: Int
    let tone: Color
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    private var reduced: Bool { appReduced }
    private var waves: Bool { !reduced && isVisible && scenePhase == .active && percent > 0 && percent < 100 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !waves)) { tick in
            // T3's ambient pulse cadence is 2 s. Linear phase keeps the cyclic surface seamless.
            let phase = waves ? tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) * .pi : 0
            T3HomeChargeSurface(level: Double(percent) / 100, phase: phase, waves: waves)
                .fill(tone)
                .clipShape(T3HomeBandGlass())
                .animation(reduced ? nil : T3LoginTheme.transition, value: percent)
        }
        .accessibilityHidden(true)
    }
}

private struct T3HomeChargeSurface: Shape {
    var level: Double
    let phase: Double
    let waves: Bool
    // Interpolate only the reported level. The clock phase advances directly and never queues animations.
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let bounds = T3HomeBandGlass.bounds
        let share = min(1, max(0, level))
        let filled = bounds.height * share
        // At 28 pt icon size this is 0.22 pt, less than one physical pixel on the review Simulator.
        let amplitude = waves ? min(0.25, filled, bounds.height - filled) : 0
        let baseline = bounds.maxY - filled
        var path = Path()
        for step in 0...24 {
            let progress = Double(step) / 24
            let point = CGPoint(x: bounds.minX + bounds.width * progress,
                                y: baseline + amplitude * sin(progress * .pi * 2 + phase))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
        path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY))
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / 32, y: rect.height / 32))
    }
}

/// Interior of MeminaHomeBandMark, inset to retain the existing front-face white contour.
private struct T3HomeBandGlass: Shape {
    static let bounds = CGRect(x: 9.4, y: 9.1, width: 12.8, height: 13.6)

    func path(in rect: CGRect) -> Path {
        let path = Path(roundedRect: Self.bounds, cornerRadius: 0.8)
        return path.applying(CGAffineTransform(scaleX: rect.width / 32, y: rect.height / 32))
    }
}

#if DEBUG
/// Review-only chrome. Delete after the user chooses 1 or 3; not a product setting or global design mode.
struct T3HomeBandStudyPicker: View {
    @Binding var selection: T3HomeBandVariant
    var body: some View {
        HStack(spacing: 2) {
            ForEach(T3HomeBandVariant.allCases) { variant in
                Button { selection = variant } label: {
                    Text(verbatim: variant.rawValue).meminaText(.segment(selected: selection == variant))
                        .frame(width: 64, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(selected: selection == variant, opensPopup: true,
                                               radius: 6, visualHeight: 32))
                .accessibilityLabel(variant == .original ? "Original band status" : "Band status variant \(variant.rawValue)")
                .accessibilityAddTraits(selection == variant ? .isSelected : [])
                .accessibilityIdentifier("band-study-\(variant.rawValue)")
            }
        }
        .padding(.horizontal, 2)
        .background {
            RoundedRectangle(cornerRadius: 8).fill(T3LoginTheme.input.opacity(0.4)).frame(height: 36)
        }
        .foregroundStyle(T3LoginTheme.text)
    }
}
#endif
