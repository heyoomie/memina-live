import SwiftUI

/// Explicit library choices reuse the existing mode and storage keys.
struct MeminaLibrarySwitch: View {
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var selection

    private var locked: Bool {
        session.developer.busy || session.developer.capture.audio.state != .idle
            || session.developer.enrollment.audio.state != .idle
    }
    private var lockReason: String { String(memina: "Finish recording or wait for processing before changing libraries") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                choice("Your recordings", own: true)
                choice("Examples", own: false)
            }
            .padding(6)
            .meminaPanel()
            .disabled(locked).opacity(locked ? 0.6 : 1)

            Text(locked ? lockReason : session.usesOwnLibrary
                 ? String(memina: "Your saved conversations and results")
                 : String(memina: "Explore Memina with a separate sample library"))
                .meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("library-mode-detail")

            if !session.usesOwnLibrary {
                Rectangle().fill(MeminaPieceTheme.control).frame(height: 0.5)
                    .accessibilityHidden(true)
                MeminaDemoSettings().disabled(locked)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0), value: session.usesOwnLibrary)
        .sensoryFeedback(.selection, trigger: session.usesOwnLibrary)
    }

    private func choice(_ title: LocalizedStringResource, own: Bool) -> some View {
        let selected = session.usesOwnLibrary == own
        return Button {
            guard !locked, !selected else { return }
            session.usesOwnLibrary = own
        } label: {
            Text(memina: title).meminaText(.segment(selected: selected))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8).padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(selected ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 6), style: .continuous)
                            .fill(MeminaT3.raised)
                            .matchedGeometryEffect(id: "library-mode", in: selection)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
        }
        // Leaving the segment while scrolling must not switch the active library.
        .buttonStyle(MeminaButtonFeedbackStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(locked ? lockReason : own
            ? String(memina: "Shows your own recordings without changing the sample library")
            : String(memina: "Shows example content without changing your recordings"))
        .accessibilityIdentifier(own ? "app-library-own" : "app-library-examples")
    }
}
