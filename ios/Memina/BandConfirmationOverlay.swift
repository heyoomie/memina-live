import SwiftUI

struct BandConfirmationOverlay: View {
    let title: String
    let message: String
    /// What the action is about, such as a talk's title; it reads before the explanation.
    var subject: String?
    var confirmTitle = String(memina: "Delete")
    var cancelTitle = String(memina: "Keep")
    var destructive = true
    var entryFrom: CGPoint? = nil
    var compact = false
    let identifier: String
    let cancel: () -> Void
    let confirm: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var entered = false

    var body: some View {
        ZStack {
            MeminaT3.background.opacity(compact ? 0.64 : 0.48)
                .ignoresSafeArea().onTapGesture(perform: cancel).accessibilityHidden(true)
            if let entryFrom, !appReduced {
                GeometryReader { geometry in
                    let frame = geometry.frame(in: .global)
                    let x = min(24, max(-24, (entryFrom.x - frame.midX) * 0.18))
                    let y = min(42, max(-42, (entryFrom.y - frame.midY) * 0.24))
                    panelContent
                        .scaleEffect(entered ? 1 : 0.94)
                        .offset(x: entered ? 0 : x, y: entered ? 0 : y)
                        .opacity(entered ? 1 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear {
                            withAnimation(.spring(duration: 0.31, bounce: 0.08)) { entered = true }
                        }
                }
            } else {
                panelContent
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(.keyboard).onAppear { titleFocused = true }
    }

    private var panelContent: some View {
        ViewThatFits(in: .vertical) {
            dialog
            ScrollView { dialog }.scrollBounceBehavior(.basedOnSize)
        }
        .padding(24).frame(maxWidth: 440)
        .accessibilityAddTraits(.isModal).accessibilityAction(.escape, cancel)
    }

    @ViewBuilder private var dialog: some View {
        if compact { compactPanel } else { panel }
    }

    private var compactPanel: some View {
        let inset: CGFloat = 16
        let radius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: inset)
        let actions = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                T3LoginIcon(name: destructive ? "trash-2" : "check", size: 16)
                    .foregroundStyle(destructive ? MeminaT3.error : MeminaT3.link)
                    .accessibilityHidden(true)
                Text(title)
                    .meminaText(.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleFocused)
            }
            .foregroundStyle(MeminaT3.muted)

            VStack(alignment: .leading, spacing: 5) {
                if let subject {
                    Text(subject)
                        .meminaText(.section)
                        .accessibilityIdentifier("\(identifier)-subject")
                }
                Text(message)
                    .meminaText(.secondary)
                    .foregroundStyle(MeminaT3.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            actions {
                compactAction(cancelTitle, isConfirmation: false, radius: radius, perform: cancel)
                compactAction(confirmTitle, isConfirmation: true, radius: radius, perform: confirm)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 2)
        }
        .foregroundStyle(MeminaT3.text)
        .padding(inset)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer)
    }

    private func compactAction(_ title: String, isConfirmation: Bool, radius: CGFloat, perform: @escaping () -> Void) -> some View {
        let confirmationRole: ButtonRole? = destructive ? .destructive : nil
        let role = isConfirmation ? confirmationRole : .cancel
        let confirmationFill = destructive ? MeminaT3.destructiveFill : MeminaT3.primary
        return Button(role: role, action: perform) {
            Text(title)
                .meminaText(.button)
                .foregroundStyle(isConfirmation ? Color.white : MeminaT3.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minWidth: 82, maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 44)
                .background(isConfirmation ? confirmationFill : MeminaT3.raised, in: .rect(cornerRadius: radius))
                .contentShape(.rect)
        }
        .buttonStyle(MeminaSoftPressStyle())
        .accessibilityIdentifier("\(isConfirmation ? "confirm" : "cancel")-\(identifier)")
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 12) {
                MeminaPieceIcon(destructive ? "trash" : "check", size: 26)
                    .foregroundStyle(destructive ? MeminaPieceTheme.error : MeminaPieceTheme.ice).fixedSize()
                Text(title).meminaText(.section)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused)
            }
            VStack(alignment: .leading, spacing: 6) {
                if let subject {
                    Text(subject).meminaText(.rowTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(identifier)-subject")
                }
                Text(message).meminaText(.secondary)
                    .foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                action(confirmTitle, isConfirmation: true, id: "confirm-\(identifier)", action: confirm)
                action(cancelTitle, isConfirmation: false, id: "cancel-\(identifier)", action: cancel)
            }
        }
        .padding(12).foregroundStyle(MeminaPieceTheme.text)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer)
    }

    private func action(_ title: String, isConfirmation: Bool, id: String, action: @escaping () -> Void) -> some View {
        let isDestructive = isConfirmation && destructive
        let isSecondary = !isConfirmation && !destructive
        return Button(action: action) {
            Text(title).meminaText(.button)
                .foregroundStyle(isDestructive ? Color.white : isSecondary ? MeminaPieceTheme.text : MeminaPieceTheme.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(isDestructive ? MeminaT3.destructiveFill : isSecondary ? MeminaPieceTheme.control : MeminaPieceTheme.ice, in: .rect(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: 12)))
        }.buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier(id)
    }
}
