import SwiftUI

struct MeminaMiLabToggle: View {
    enum Kind { case toggle, check }
    let title: String
    var detail: String? = nil
    @Binding var value: Bool
    let id: String
    var kind: Kind = .toggle
    var enabled = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    var body: some View {
        Button { value.toggle() } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).meminaText(.body)
                    if let detail { Text(detail).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if kind == .toggle {
                    MDSSwitchTrack(isOn: value)
                } else {
                    T3OnboardingCheck(selected: value)
                }
            }.padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .foregroundStyle(T3LoginTheme.text).contentShape(.rect)
        }.buttonStyle(T3HomeControlStyle()).disabled(!enabled)
            .accessibilityIdentifier(id).accessibilityLabel(title)
            .accessibilityValue(value ? "On" : "Off")
            .accessibilityHint(detail ?? "").accessibilityAddTraits(.isToggle)
            .animation(reduced ? nil : T3LoginTheme.transition, value: value)
            .sensoryFeedback(.selection, trigger: value)
    }
}
