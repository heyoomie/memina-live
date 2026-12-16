import SwiftUI

struct MeminaAccountSettingsView: View {
    let model: MeminaAccountSecurityModel
    @State private var destination: MeminaAccountSection?
    @State private var sensitiveAction: MeminaSensitiveAction?
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                group("Sign-in") {
                    row(.email, status: model.activity.pendingEmail == nil ? lastChanged(model.activity.emailChangedAt) : "Confirm your new email")
                    divider
                    row(.password, status: lastChanged(model.activity.passwordChangedAt))
                }
                group("Security") {
                    row(.twoFactor, status: twoFactorStatus)
                    divider
                    row(.devices, status: deviceStatus)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("settings-account-page")
        .task(id: ObjectIdentifier(model)) { await model.refresh() }
        .onChange(of: ObjectIdentifier(model)) { destination = nil; sensitiveAction = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) { managementActions }
        .modifier(MeminaAccountConfirmation(model: model, action: $sensitiveAction,
                                           showsError: destination == nil && model.error != nil))
        .overlay {
            if destination == nil, let error = model.error {
                MeminaAccountErrorNotice(message: error) { model.error = nil }
            }
        }
        .navigationDestination(item: $destination) { section in
            let parent = String(memina: "Account & security")
            MeminaMorePage(title: String(memina: section.title), identifier: "security-\(section.rawValue)",
                           backLabel: String(memina: "Back to \(parent)")) {
                MeminaAccountDetailView(model: model, section: section)
            }
        }
    }

    private var managementActions: some View {
        VStack(spacing: 8) {
            if destination == nil, let notice = model.notice {
                MeminaAccountFeedback(message: notice)
                    .task(id: notice) {
                        do { try await Task.sleep(for: .seconds(4)) } catch { return }
                        if model.notice == notice { model.notice = nil }
                    }
            }
            Group {
                MeminaAccountButton("Reset account data", kind: .destructiveOutline, id: "settings-reset-account-data") {
                    sensitiveAction = .resetData
                }
                MeminaAccountButton("Delete account", kind: .destructive, id: "settings-delete-account") {
                    sensitiveAction = .deleteAccount
                }
            }
            .disabled(!model.isAvailable || model.busy)
        }
        .frame(maxWidth: 440)
        .padding(.horizontal, 24).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(MeminaPieceTheme.background)
    }

    private var twoFactorStatus: LocalizedStringResource? {
        guard model.isAvailable else { return nil }
        return model.isTwoFactorEnabled ? "Enabled" : "Off"
    }

    private func lastChanged(_ date: Date?) -> LocalizedStringResource? {
        guard let date else { return nil }
        let formatted = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
        return "Last changed \(formatted)"
    }

    private var deviceStatus: LocalizedStringResource? {
        guard let devices = model.activity.devices else { return nil }
        guard let lastSignInAt = devices.lastSignInAt else { return "Active sessions: \(devices.count)" }
        let count = String(memina: "Active sessions: \(devices.count)")
        let signIn = lastSignInAt.formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(locale))
        return "\(count), last sign-in \(signIn)"
    }

    private func group<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(memina: title).meminaText(.counter)
                .foregroundStyle(MeminaT3.muted).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content)
                .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
                .meminaPanel()
        }
    }

    private var divider: some View {
        Rectangle().fill(MeminaT3.border).frame(height: 1)
            .padding(.leading, 54).padding(.trailing, 16).accessibilityHidden(true)
    }

    private func row(_ section: MeminaAccountSection, status: LocalizedStringResource? = nil) -> some View {
        Button { destination = section } label: {
            HStack(spacing: 12) {
                T3LoginIcon(name: section.icon, size: 20)
                    .foregroundStyle(MeminaT3.muted).frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(memina: section.title)
                        .meminaText(.label)
                    if let status {
                        Text(memina: status).meminaText(.caption).foregroundStyle(MeminaT3.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                T3LoginIcon(name: "chevron-right", size: 16).foregroundStyle(MeminaT3.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: 0))
        .accessibilityLabel(Text(memina: section.title))
        .accessibilityValue(status.map { String(memina: $0) } ?? "")
        .accessibilityIdentifier("account-section-\(section.rawValue)")
    }
}

private nonisolated enum MeminaAccountSection: String, Identifiable {
    case email, password, twoFactor, devices

    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .email: "Email"
        case .password: "Password"
        case .twoFactor: "Two-factor authentication"
        case .devices: "Devices"
        }
    }
    var icon: String {
        switch self {
        case .email: "mail"
        case .password: "lock"
        case .twoFactor: "shield-lock"
        case .devices: "smartphone"
        }
    }
}

private struct MeminaAccountDetailView: View {
    @Bindable var model: MeminaAccountSecurityModel
    let section: MeminaAccountSection
    @State private var email = ""
    @State private var emailPassword = ""
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var repeatedPassword = ""
    @State private var flow: MeminaAuthenticatorFlowMode?
    @State private var sensitiveAction: MeminaSensitiveAction?
    @FocusState private var focus: Field?
    private enum Field: Hashable { case email, emailPassword, current, new, repeated }

    var body: some View {
        MeminaAccountFormLayout {
            VStack(alignment: .leading, spacing: 16) {
                if !model.isAvailable && section != .twoFactor {
                    instructions("Account features are not available yet")
                }
                fields
                if let notice = model.notice, flow == nil {
                    MeminaAccountFeedback(message: notice)
                }
            }
        } actions: {
            actions.disabled(!model.isAvailable && !(section == .password && model.canRecoverPassword))
        }
        .foregroundStyle(MeminaPieceTheme.text)
        .modifier(MeminaAccountConfirmation(model: model, action: $sensitiveAction,
                                           showsError: flow == nil && model.error != nil))
        .bandSheet(item: $flow, onDismiss: { model.cancelSetup() }) { mode in
            MeminaAuthenticatorFlow(model: model, mode: mode) { flow = nil }
        }
        .overlay {
            if flow == nil, let error = model.error {
                MeminaAccountErrorNotice(message: error) { model.error = nil }
            }
        }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            model.notice = nil
        }
        .onDisappear {
            email = ""; emailPassword = ""; currentPassword = ""; newPassword = ""; repeatedPassword = ""
        }
    }

    @ViewBuilder private var fields: some View {
        switch section {
        case .email:
            if let pending = model.activity.pendingEmail {
                instructions("Confirm your new email")
                Text(verbatim: pending).meminaText(.secondary)
            }
            MeminaAccountField(label: "New email", focused: focus == .email) {
                TextField("New email", text: $email,
                          prompt: Text(verbatim: "you@example.com").foregroundStyle(MeminaPieceTheme.muted))
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .email).submitLabel(.next)
                    .onSubmit { focus = .emailPassword }
                    .accessibilityIdentifier("settings-account-email")
            }
            .disabled(!model.isAvailable)
            passwordField("Current password", placeholder: "Your password", text: $emailPassword,
                          field: .emailPassword, next: nil)
                .disabled(!model.isAvailable)
        case .password:
            VStack(spacing: 16) {
                passwordField("Current password", placeholder: "Your password", text: $currentPassword,
                              field: .current, next: .new)
                passwordField("New password", placeholder: "New password", text: $newPassword,
                              field: .new, next: .repeated)
                passwordField("Repeat password", placeholder: "The same password again", text: $repeatedPassword,
                              field: .repeated, next: nil)
            }
            .disabled(!model.isAvailable)
        case .twoFactor:
            twoFactorSummary
        case .devices:
            if let devices = model.activity.devices, devices.count > 0 {
                HStack(spacing: 12) {
                    T3LoginIcon(name: "smartphone", size: 20).foregroundStyle(MeminaT3.muted).accessibilityHidden(true)
                    Text("Active sessions").meminaText(.navigation)
                    Spacer(minLength: 0)
                    Text(verbatim: String(devices.count)).meminaText(.navigation).monospacedDigit()
                }
                .padding(14).frame(minHeight: 48).meminaPanel()
                .accessibilityElement(children: .combine).accessibilityIdentifier("settings-account-devices")
            } else if model.activity.devices != nil {
                MeminaEmptyCard(title: Text(memina: "No active sessions"))
            } else if model.isAvailable {
                MeminaErrorMessage(title: String(memina: "Couldn’t load devices"))
            }
        }
    }

    private var twoFactorSummary: some View {
        let enabled = model.isTwoFactorEnabled
        return VStack(spacing: 12) {
            T3LoginIcon(name: "shield-lock", size: 34)
                .foregroundStyle(enabled ? MeminaPieceTheme.success : MeminaT3.primary)
                .accessibilityHidden(true)
            Text(memina: enabled ? "Enabled" : "Use an authenticator app")
                .meminaText(.section)
            instructions(enabled ? "Use a code from your authenticator when you sign in"
                         : "Scan the QR code with your authenticator app, then enter the 6-digit code it shows.")
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(enabled ? "settings-authenticator-active" : "settings-authenticator-intro")
    }

    @ViewBuilder private var actions: some View {
        switch section {
        case .email:
            MeminaAccountButton("Change email", id: "settings-change-email") { changeEmail() }
                .disabled(model.busy || !MeminaAccountSecurityModel.validEmail(email) || emailPassword.isEmpty)
        case .password:
            MeminaAccountButton("Update password", id: "settings-change-password") { changePassword() }
                .disabled(!model.isAvailable || model.busy || currentPassword.isEmpty || newPassword.count < 8 || newPassword != repeatedPassword)
            Button { focus = nil; flow = .recovery } label: {
                Text("Forgot password?")
                    .meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(MeminaSoftPressStyle())
            .foregroundStyle(model.canRecoverPassword ? MeminaT3.primary : MeminaT3.muted)
            .accessibilityIdentifier("settings-forgot-password")
        case .twoFactor:
            if !model.isTwoFactorEnabled {
                if !model.isAvailable {
                    Text("Setup requires the Memina account service")
                        .meminaText(.caption)
                        .foregroundStyle(MeminaT3.muted)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                MeminaAccountButton("Set up", id: "settings-two-factor") { flow = .setup }
                    .disabled(model.busy)
            } else {
                MeminaAccountButton("Check code", id: "settings-check-authenticator") { flow = .check }
                MeminaAccountButton("Turn off", kind: .destructiveOutline, id: "settings-disable-authenticator") { flow = .disable }
            }
        case .devices:
            if model.activity.devices?.count != 0 {
                MeminaAccountButton("Sign out of all devices", kind: .secondary, id: "settings-sign-out-devices") {
                    sensitiveAction = .signOutDevices
                }
            }
        }
    }

    private func instructions(_ title: LocalizedStringResource) -> some View {
        Text(memina: title).meminaText(.secondary).foregroundStyle(MeminaT3.muted)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func changeEmail() {
        focus = nil
        Task {
            if await model.changeEmail(email, password: emailPassword) {
                email = ""
                emailPassword = ""
            }
        }
    }

    private func changePassword() {
        focus = nil
        Task {
            if await model.changePassword(current: currentPassword, new: newPassword) {
                currentPassword = ""
                newPassword = ""
                repeatedPassword = ""
            }
        }
    }

    private func passwordField(_ title: LocalizedStringResource, placeholder: LocalizedStringResource, text: Binding<String>,
                               field: Field, next: Field?) -> some View {
        MeminaAccountField(label: title, focused: focus == field) {
            SecureField(String(memina: title), text: text, prompt: Text(memina: placeholder).foregroundStyle(MeminaPieceTheme.muted))
                .textContentType(field == .new || field == .repeated ? .newPassword : .password)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: field).submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
                .accessibilityLabel(Text(memina: title))
                .accessibilityIdentifier("settings-password-\(field)")
        }
    }
}

private struct MeminaAccountConfirmation: ViewModifier {
    let model: MeminaAccountSecurityModel
    @Binding var action: MeminaSensitiveAction?
    let showsError: Bool
    @State private var reauthorization: MeminaSensitiveAction?

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(action != nil || showsError)
            .overlay {
                if let pendingAction = action {
                    BandConfirmationOverlay(title: pendingAction.title, message: pendingAction.message,
                                            confirmTitle: pendingAction.title, cancelTitle: String(memina: "Cancel"),
                                            identifier: "account-" + pendingAction.rawValue,
                                            cancel: { if !model.busy { action = nil } }) {
                        guard !model.busy else { return }
                        action = nil
                        reauthorization = pendingAction
                    }
                }
            }
            .bandSheet(item: $reauthorization) { pending in
                MeminaConfirmIdentity(model: model, action: pending) { reauthorization = nil }
            }
    }
}

private struct MeminaConfirmIdentity: View {
    let model: MeminaAccountSecurityModel
    let action: MeminaSensitiveAction
    let close: () -> Void
    @State private var password = ""
    @State private var code = ""

    var body: some View {
        MeminaAccountFormLayout {
            VStack(alignment: .leading, spacing: 16) {
                Text(action.title).meminaText(.section)
                MeminaAccountField(label: "Current password") {
                    SecureField("Current password", text: $password)
                        .textContentType(.password)
                        .accessibilityIdentifier("account-reauth-password")
                }
                if model.isTwoFactorEnabled {
                    MeminaAccountField(label: "Authenticator code") {
                        TextField("Authenticator code", text: $code)
                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    }
                }
            }
        } actions: {
            MeminaAccountButton("Confirm", kind: .destructive, id: "account-reauth-confirm") {
                Task {
                    _ = await model.perform(action, password: password, code: code)
                    close()
                }
            }
            .disabled(model.busy || password.isEmpty || (model.isTwoFactorEnabled && code.count != 6))
            MeminaAccountButton("Cancel", kind: .secondary, id: "account-reauth-cancel", action: close)
                .disabled(model.busy)
        }
        .bandInteractiveDismissDisabled(model.busy)
        .onDisappear { password = ""; code = "" }
    }
}

private struct MeminaAccountFeedback: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            MeminaPieceIcon("check", size: 18).foregroundStyle(MeminaPieceTheme.success)
            Text(message).meminaText(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings-account-feedback")
    }
}

/// Keeps the form centered in the available height and its actions in the bottom safe area.
struct MeminaAccountFormLayout<Content: View, Actions: View>: View {
    var resizeAnchor: UnitPoint? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { viewport in
                ScrollView {
                    content
                        .frame(maxWidth: 440)
                        .padding(.horizontal, 24).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(resizeAnchor, for: .sizeChanges)
                .accessibilityIdentifier("account-form-scroll")
            }
            VStack(spacing: 8) { actions }
                .frame(maxWidth: 440)
                .padding(.horizontal, 24).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(MeminaPieceTheme.background)
        }
    }
}

private struct MeminaAccountErrorNotice: View {
    let message: String
    let close: () -> Void
    @AccessibilityFocusState private var focused: Bool
    var body: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 20) {
                Text("Could not complete action").meminaText(.section)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                Text(message).meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                MeminaAccountButton("Got it", id: "notice-dismiss", action: close)
            }
            .padding(12).meminaPanel(radius: MeminaMobileCorners.largeContainer)
            .padding(24).frame(maxWidth: 440).accessibilityAddTraits(.isModal)
        }
        .foregroundStyle(MeminaPieceTheme.text).accessibilityAction(.escape, close)
        .onAppear { focused = true }
    }
}

struct MeminaAccountButton: View {
    enum Kind { case primary, secondary, destructive, destructiveOutline }
    let title: LocalizedStringResource
    var kind: Kind = .primary
    let id: String
    let action: () -> Void
    @Environment(\.mdsTheme) private var theme
    init(_ title: LocalizedStringResource, kind: Kind = .primary, id: String, action: @escaping () -> Void) {
        self.title = title; self.kind = kind; self.id = id; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(memina: title)
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
                .padding(.vertical, 8)
        }.buttonStyle(MDSActionStyle(role: role, expands: true))
        .overlay {
            // MDS has one destructive role; the outline keeps Delete and Reset distinguishable.
            if kind == .destructive || kind == .destructiveOutline {
                RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)
                    .strokeBorder(kind == .destructive ? theme.danger : MeminaPieceTheme.control, lineWidth: 1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier(id)
    }
    private var role: MDSButtonRole {
        switch kind {
        case .primary: .primary
        case .secondary: .secondary
        case .destructive, .destructiveOutline: .destructive
        }
    }
}
