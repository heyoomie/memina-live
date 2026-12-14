import SwiftUI

struct PlanImportanceValue: View {
    let tenths: Int?
    @Environment(\.locale) private var locale

    static func formatted(_ tenths: Int, locale: Locale) -> String {
        (Double(tenths) / 10).formatted(.number.locale(locale).precision(.fractionLength(1)))
    }

    var body: some View {
        if let tenths {
            let number = Self.formatted(tenths, locale: locale)
            Text(verbatim: number)
                .meminaText(.counter)
                .monospacedDigit()
                .fixedSize()
                .accessibilityLabel(Text(memina: LocalizedStringResource("Importance \(number) out of 10", table: "HomeTasks")))
                .accessibilityIdentifier("plan-importance-value")
        }
    }
}

struct PlanImportanceMeter: View {
    let tenths: Int?
    var showsLabel = false
    var showsUnrated = false
    static let trackWidth: CGFloat = 44
    private let markerWidth: CGFloat = 4

    var body: some View {
        if tenths != nil || showsUnrated {
            HStack(spacing: 6) {
                if showsLabel {
                    Text(memina: LocalizedStringResource("Importance", table: "HomeTasks"))
                        .meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.muted)
                        .accessibilityHidden(true)
                }
                track
                ZStack(alignment: .trailing) {
                    // Reserve the localized label column so a score never moves the track or the time.
                    if showsUnrated {
                        unrated.opacity(tenths == nil ? 1 : 0).accessibilityHidden(tenths != nil)
                    }
                    PlanImportanceValue(tenths: tenths)
                        .foregroundStyle(T3LoginTheme.text)
                }
            }
            .fixedSize()
        }
    }

    private var unrated: some View {
        Text(memina: LocalizedStringResource("Unrated", table: "HomeTasks"))
            .meminaText(.counter)
            .foregroundStyle(T3LoginTheme.muted)
    }

    private var track: some View {
        Capsule()
            .fill(MeminaT3.input)
            .frame(width: Self.trackWidth, height: 4)
            .overlay(alignment: .leading) {
                if let tenths {
                    let range = ProfilePlan.taskImportanceRange
                    let position = CGFloat(min(max(tenths, range.lowerBound), range.upperBound) - range.lowerBound)
                        / CGFloat(range.upperBound - range.lowerBound)
                    Capsule()
                        .fill(LinearGradient(
                            colors: [T3LoginTheme.success, T3LoginTheme.warning, T3LoginTheme.error],
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(T3LoginTheme.text)
                                .frame(width: markerWidth - 2, height: 8)
                                .padding(1)
                                .background(T3LoginTheme.surface, in: Capsule())
                                .offset(x: (Self.trackWidth - markerWidth) * position)
                        }
                }
            }
            .accessibilityHidden(true)
    }
}
