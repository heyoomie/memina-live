import SwiftUI

/// One card holds the server address, pairing token and current reachability.
struct LocalServerConnectionView: View {
    @Environment(AppSession.self) private var appSession
    @Bindable var pairing: LocalServerPairing
    var showsHeader = true
    @BandDismiss private var dismiss
    @State private var address = ""
    @State private var token = ""
    @State private var error: String?
    @State private var checking = false
    @State private var connectionAttempt = 0
    @State private var revealToken = false
    @State private var reachability: Reachability = .unknown
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @FocusState private var focus: Field?
    private enum Field { case address, token }

    /// What the last check of the saved connection found.
    enum Reachability: Equatable { case unknown, checking, connected, unreachable }

    private var status: (title: LocalizedStringResource, color: Color) {
        if checking || reachability == .checking { return ("Checking", T3DeviceTone.warning) }
        guard pairing.isConfigured else { return ("Not connected", T3LoginTheme.muted) }
        switch reachability {
        case .connected: return ("Connected", T3LoginTheme.success)
        case .unreachable: return ("Unreachable", T3LoginTheme.error)
        case .unknown, .checking: return ("Saved", T3LoginTheme.muted)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { EditorHeader(title: String(memina: "Server connection"), closeLabel: String(memina: "Close connection settings")) { dismiss() } }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    card
                    if reachability == .unreachable && error == nil {
                        Text("Check the server address and your network connection")
                            .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let error {
                        Text(Copy.clean(error)).meminaText(.secondary).foregroundStyle(T3LoginTheme.error)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("server-connection-error")
                    }
                    Button {
                        focus = nil; checking = true; error = nil; connectionAttempt += 1
                    } label: {
                        HStack(spacing: 10) {
                            if checking { T3OnboardingLoader(size: 18).accessibilityHidden(true) }
                            Text(checking ? "Checking connection" : "Connect")
                        }
                    }.buttonStyle(T3LoginButtonStyle()).disabled(checking || address.isEmpty || token.isEmpty)
                        .accessibilityIdentifier("server-save")
                }.padding(20).disabled(checking)
            }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("mac-connection")
        }.foregroundStyle(T3LoginTheme.text).background(T3LoginTheme.background)
            .onAppear {
                address = pairing.baseURLText
                token = pairing.token
            }
            .task { await checkSavedConnection() }
            .task(id: connectionAttempt) {
                guard connectionAttempt > 0 else { return }
                defer { checking = false }
                do {
                    let candidate = LocalServerPairing(inMemory: true)
                    try candidate.save(baseURLText: address, token: token)
                    guard let client = candidate.client else { throw LocalAudioClientError.invalidURL }
                    MeminaClientEvents.shared.record(.server, "pairing_check_started", "Checking the server connection")
                    // Authenticate before changing the saved address or secure credential
                    _ = try await client.voiceProfiles()
                    try Task.checkCancellation()
                    // Preserve proof for old Talks while the old pairing still exists.
                    if let previous = pairing.client {
                        appSession.pinEarlierTalkOrigins(address: pairing.baseURLText, identity: previous.serverIdentity)
                    }
                    try pairing.save(baseURLText: candidate.baseURLText, token: candidate.token)
                    pairing.recordSuccessfulCheck()
                    reachability = .connected
                    appSession.pinEarlierTalkOrigins(address: candidate.baseURLText, identity: client.serverIdentity)
                    MeminaClientEvents.shared.record(.server, "pairing_check_succeeded", "Connected to the server")
                    dismiss()
                } catch {
                    guard !Task.isCancelled else { return }
                    self.error = error.localizedDescription
                    var details: [String: ClientEvent.Value] = ["error": .text(error.localizedDescription)]
                    if case LocalAudioClientError.http(let status, _) = error { details["http_status"] = .number(Double(status)) }
                    MeminaClientEvents.shared.record(.server, "pairing_check_failed", level: .error, "Server connection check failed", details: details)
                }
            }
    }

    private var card: some View {
        let inset: CGFloat = 12
        let cardShape = RoundedRectangle(cornerRadius: MeminaMobileCorners.largeContainer, style: .continuous)
        let fieldRadius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: inset)
        let fieldShape = RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    MeminaPieceIcon("device-laptop", size: 26).foregroundStyle(T3LoginTheme.primary).frame(width: 44, height: 44)
                        .background(T3LoginTheme.control, in: fieldShape)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(pairing.isConfigured ? (URL(string: pairing.baseURLText)?.host ?? String(memina: "Connected server")) : String(memina: "Connect to a server"))
                        .meminaText(.section)
                    HStack(spacing: 7) {
                        StatusDot(color: status.color, pulses: (checking || reachability == .checking) && !(reduceMotion))
                        Text(memina: status.title).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                    }
                    if let last = pairing.lastSuccessfulCheck {
                        Text("Last reached \(Self.moment(last))").meminaText(.caption)
                            .foregroundStyle(T3LoginTheme.muted)
                    } else if !pairing.isConfigured {
                        Text("Use the server address and pairing token").meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("server-status")
            Rectangle().fill(T3LoginTheme.border).frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Server address").meminaText(.navigation).accessibilityHidden(true)
                TextField("Server address", text: $address,
                          prompt: Text(verbatim: "https://server.example.com").foregroundStyle(T3LoginTheme.muted))
                    .meminaText(.body).textFieldStyle(.plain).keyboardType(.URL).textContentType(.URL)
                    .focused($focus, equals: .address).submitLabel(.next).onSubmit { focus = .token }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .frame(minHeight: 48)
                    .modifier(T3OnboardingInputSurface(focused: focus == .address, radius: fieldRadius))
                    // The whole box focuses the field.
                    .contentShape(fieldShape).onTapGesture { focus = .address }
                    .accessibilityIdentifier("server-address")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Pairing token").meminaText(.navigation).accessibilityHidden(true)
                HStack(spacing: 4) {
                    // No one-time-code content type: the token never comes from a text message.
                    Group {
                        if revealToken { TextField("Pairing token", text: $token, prompt: Text("Paste token").foregroundStyle(T3LoginTheme.muted)) }
                        else { SecureField("Pairing token", text: $token, prompt: Text("Paste token").foregroundStyle(T3LoginTheme.muted)) }
                    }.meminaText(.body).textFieldStyle(.plain).focused($focus, equals: .token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
                        .onSubmit { focus = nil }.accessibilityIdentifier("server-token")
                    Button { revealToken.toggle() } label: {
                        Text(revealToken ? "Hide" : "Show").meminaText(.button)
                            .foregroundStyle(T3LoginTheme.primary).frame(minWidth: 44, minHeight: 44)
                    }.buttonStyle(T3HomeControlStyle()).accessibilityLabel(revealToken ? "Hide pairing token" : "Show pairing token")
                }.frame(minHeight: 48)
                    .modifier(T3OnboardingInputSurface(focused: focus == .token, radius: fieldRadius))
                    .contentShape(fieldShape).onTapGesture { focus = .token }
            }
        }
        .padding(inset)
        .background(T3LoginTheme.surface, in: cardShape)
        .overlay { cardShape.strokeBorder(T3LoginTheme.border) }
    }

    /// Opening the page checks the saved server with its existing token.
    private func checkSavedConnection() async {
        guard let client = pairing.client else { return }
        reachability = .checking
        do {
            _ = try await client.voiceProfiles()
            try Task.checkCancellation()
            guard client.usesServer(pairing.baseURLText) else { reachability = .unknown; return }
            pairing.recordSuccessfulCheck()
            reachability = .connected
        } catch {
            guard !Task.isCancelled else { return }
            reachability = .unreachable
        }
    }

    private static func moment(_ date: Date) -> String {
        // English keeps the iPhone's own date and time style; another language formats in its own locale.
        let locale: Locale = MeminaLanguage.shared.current == .english ? .autoupdatingCurrent : MeminaLanguage.shared.locale
        let time = date.formatted(.dateTime.hour().minute().locale(locale))
        if Calendar.current.isDateInToday(date) { return String(memina: "today at \(time)") }
        if Calendar.current.isDateInYesterday(date) { return String(memina: "yesterday at \(time)") }
        return String(memina: "\(date.formatted(.dateTime.day().month(.abbreviated).locale(locale))) at \(time)")
    }
}

/// A small state dot; checking breathes softly unless motion is reduced.
private struct StatusDot: View {
    let color: Color
    let pulses: Bool
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .phaseAnimator(pulses ? [1.0, 0.35] : [1.0]) { dot, opacity in dot.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.8) }
            .accessibilityHidden(true)
    }
}
