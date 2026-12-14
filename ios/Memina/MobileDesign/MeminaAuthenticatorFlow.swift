import SwiftUI
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

nonisolated enum MeminaAuthenticatorFlowMode: Identifiable {
    case setup, check, disable, recovery
    var id: String {
        switch self { case .setup: "setup"; case .check: "check"; case .disable: "disable"; case .recovery: "recovery" }
    }
    var title: String {
        switch self {
        case .setup: String(memina: "Set up authenticator")
        case .check: String(memina: "Check authenticator")
        case .disable: String(memina: "Turn off authenticator")
        case .recovery: String(memina: "Reset password")
        }
    }
}

struct MeminaAuthenticatorFlow: View {
    @Bindable var model: MeminaAccountSecurityModel
    let mode: MeminaAuthenticatorFlowMode
    let close: () -> Void
    @State private var code = ""
    @State private var email = ""
    @State private var copied = false
    @FocusState private var focused: Bool
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private static let codeLength = 6
    private var reduceMotion: Bool { appReduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            header
            MeminaAccountFormLayout(resizeAnchor: mode == .setup ? .bottom : nil) {
                VStack(alignment: .leading, spacing: 16) {
                    formContent
                    if model.busy {
                        HStack(spacing: 10) {
                            MDSLoader(size: 18)
                            Text("Checking").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                        }
                        .accessibilityIdentifier("security-flow-busy")
                    }
                    if let error = model.error {
                        Text(error).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.error)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("security-flow-error")
                    }
                }
            } actions: {
                formActions
            }
        }
        .foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
        .bandInteractiveDismissDisabled(model.busy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("security-flow")
        .onAppear { model.error = nil }
        .task {
            if case .setup = mode { await prepareSetup() }
        }
        .onDisappear { code = ""; email = ""; model.cancelSetup() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text(mode.title).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                MDSIconButton(icon: "x", label: "Close") { if !model.busy { close() } }
                    .accessibilityIdentifier("security-flow-close")
            }
            if case .setup = mode {
                Text("Add a new account in your authenticator. Scan this code or copy the setup key.")
                    .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("security-setup-instructions")
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 16)
    }

    @ViewBuilder private var formContent: some View {
        switch mode {
        case .setup:
            if let setup = model.setup { setupContent(setup) }
        case .check, .disable:
            Text(isDisabling ? "Enter a code from your app to turn off two-factor authentication."
                 : "Enter the current code to check that your authenticator is working.")
                .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            codeField
        case .recovery:
            Text("Enter your email and we will send you a link to reset your password.")
                .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Email", text: $email,
                      prompt: Text(verbatim: "you@example.com").foregroundStyle(MeminaPieceTheme.muted))
                .keyboardType(.emailAddress).textContentType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .modifier(MeminaAccountTextField()).focused($focused)
                .accessibilityIdentifier("security-recovery-email")
        }
    }

    @ViewBuilder private var formActions: some View {
        switch mode {
        case .setup:
            if let setup = model.setup {
                MeminaAccountButton(copied ? "Setup key copied" : "Copy setup key", kind: .secondary, id: "security-copy-key") {
                    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: setup.key]],
                        options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)])
                    copied = true
                }
                codeAction("Turn on")
            } else if model.error != nil {
                MeminaAccountButton("Try again", id: "security-setup-retry") {
                    Task { await prepareSetup() }
                }
                .disabled(model.busy)
            }
        case .check:
            codeAction("Check code")
        case .disable:
            codeAction("Turn off", kind: .destructive)
        case .recovery:
            MeminaAccountButton("Send reset link", id: "security-flow-submit") {
                focused = false
                Task { if await model.recoverPassword(email: email) { close() } }
            }
            .disabled(!MeminaAccountSecurityModel.validEmail(email) || model.busy)
        }
    }

    private func codeAction(_ title: LocalizedStringResource, kind: MeminaAccountButton.Kind = .primary) -> some View {
        MeminaAccountButton(title, kind: kind, id: "security-flow-submit") { submitCode() }
            .disabled(code.count != Self.codeLength || model.busy)
    }

    private func prepareSetup() async {
        guard !Task.isCancelled, model.setup == nil else { return }
        _ = await model.begin()
    }

    private func setupContent(_ setup: MeminaAuthenticatorSetup) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            MeminaAuthenticatorQRCode(provisioningURI: setup.provisioningURI)
                .equatable()
            codeField
        }
        .padding(.bottom, focused ? 0 : 24)
    }

    private var codeField: some View {
        let digits = Array(code)
        let normalizedCode = Binding(get: { code }, set: { value in
            code = String(value.filter { $0.isASCII && $0.isNumber }.prefix(Self.codeLength))
        })
        return VStack(alignment: .leading, spacing: 8) {
            Text("6-digit code").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            HStack(spacing: 8) {
                ForEach(0..<Self.codeLength) { index in
                    codeCell(index < digits.count ? digits[index] : nil, active: focused && index == digits.count)
                }
            }
            .accessibilityHidden(true)
            .overlay {
                // One native field keeps paste, deletion and system code autofill intact.
                TextField("6-digit code", text: normalizedCode, prompt: Text(""))
                    .textFieldStyle(.plain)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .foregroundStyle(.clear).tint(.clear)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .focused($focused)
                    .accessibilityIdentifier("security-code")
            }
        }
    }

    private func codeCell(_ digit: Character?, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)
        return ZStack {
            if let digit {
                Text(String(digit))
                    .font(MDSFont.text(24, relativeTo: .title2, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .id(digit)
                    .transition(reduceMotion ? .opacity : .offset(y: 6).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .clipShape(shape)
        .background(MeminaT3.surface, in: shape)
        .overlay {
            shape.strokeBorder(MeminaT3.input)
            shape.strokeBorder(MeminaT3.primary).opacity(active ? 1 : 0)
                .animation(MeminaT3.transition, value: active)
        }
        .animation(MeminaT3.transition, value: digit)
    }
    private var isDisabling: Bool { if case .disable = mode { true } else { false } }
    private func submitCode() {
        focused = false
        Task {
            let success: Bool
            switch mode {
            case .setup: success = await model.activate(code: code)
            case .check: success = await model.verify(code: code)
            case .disable: success = await model.disable(code: code)
            case .recovery: success = false
            }
            if success { close() }
        }
    }
}

private struct MeminaAuthenticatorQRCode: View, Equatable {
    let provisioningURI: String

    var body: some View {
        if let qr = qrImage() {
            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                .frame(width: 168, height: 168)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Authenticator setup QR code")
        }
    }

    private func qrImage() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(provisioningURI.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
