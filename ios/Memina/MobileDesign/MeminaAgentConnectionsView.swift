import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MeminaAgentConnectionsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var inventory = MeminaAgentAccess.Connections()
    @State private var loading = true
    @State private var error: String?
    @State private var editor: MeminaAgentEditorTarget?
    @State private var opensPairingOnDismiss = false
    let openPairing: () -> Void
    let openCalendar: (MeminaCalendarProvider) -> Void

    private var pairing: LocalServerPairing { session.serverPairing }
    private var library: PeopleStore { session.developer.store }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                agentSection
                MeminaCalendarConnectionsSection(open: openCalendar)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("agent-access-screen")
        .task(id: pairing.client?.serverIdentity) { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, editor == nil, !loading { Task { await load() } }
        }
        .refreshable { await load() }
        .bandSheet(item: $editor, onDismiss: editorDismissed) { target in
            if let client = MeminaAgentAccessClient(pairing: pairing) {
                MeminaAgentConnectionEditor(target: target, library: library, client: client,
                                            remoteURL: inventory.remoteUrl, sync: session.agentAccessSync,
                                            serverIdentity: pairing.client?.serverIdentity)
            } else {
                pairingSheet
            }
        }
    }

    private var agentSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Personal agents").meminaText(.section).accessibilityAddTraits(.isHeader)
                featuredPills
            }
            connectButton

            pairingPrompt("agent-access-pair-mac", action: openPairing)
            if pairing.isConfigured {
                if loading {
                    T3OnboardingLoader(size: 20).accessibilityLabel("Checking agent access")
                } else if let error {
                    Text(error).meminaText(.secondary).foregroundStyle(MeminaT3.error)
                        .accessibilityIdentifier("agent-access-error")
                    Button("Retry") { Task { await load() } }.buttonStyle(T3LoginButtonStyle(variant: .outline))
                } else if !inventory.connections.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Connected agents").meminaText(.section).accessibilityAddTraits(.isHeader)
                        connectionRows
                    }
                }
            }
        }
    }

    private var featuredPills: some View {
        MeminaInlineFlow(horizontalSpacing: 8, verticalSpacing: 10) {
            ForEach(MeminaAgentBrand.allCases) { agent in
                HStack(spacing: 8) {
                    agent.mark(size: 18).accessibilityHidden(true)
                    Text(verbatim: agent.name)
                        .meminaText(.navigation)
                        .foregroundStyle(MeminaT3.text)
                        .accessibilityIdentifier("agent-access-pill-\(agent.rawValue)")
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(MeminaT3.raised, in: .capsule)
            }
        }
    }

    private var connectButton: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            editor = MeminaAgentEditorTarget()
        } label: {
            layout {
                Text("Connect agent")
                    .meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    ForEach(MeminaAgentBrand.allCases) { $0.mark(size: 20, monochrome: true) }
                }
                .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        }
        .buttonStyle(T3LoginButtonStyle())
        .accessibilityIdentifier("agent-access-connect")
    }

    @ViewBuilder private func pairingPrompt(_ buttonID: String, action: @escaping () -> Void) -> some View {
        if !pairing.isConfigured {
            Text("Connect a server to manage agent access.")
                .meminaText(.secondary).foregroundStyle(MeminaT3.muted)
        }
        Button("Server connection", action: action)
            .buttonStyle(T3LoginButtonStyle(variant: .outline))
            .accessibilityIdentifier(buttonID)
    }

    private var pairingSheet: some View {
        VStack(spacing: 0) {
            EditorHeader(title: String(memina: "Connect agent"), closeLabel: String(memina: "Close")) {
                editor = nil
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    pairingPrompt("agent-access-editor-pair-mac") {
                        opensPairingOnDismiss = true
                        editor = nil
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(MeminaT3.background)
        .accessibilityIdentifier("agent-access-editor")
    }

    private func editorDismissed() {
        if opensPairingOnDismiss {
            opensPairingOnDismiss = false
            openPairing()
        } else {
            Task {
                await load()
                session.agentAccessSync?.scheduleLibrarySync(library)
            }
        }
    }

    private func connectionLabel(_ title: String) -> some View {
        HStack(spacing: 12) {
            MDSIcon("cable", size: 18).foregroundStyle(MeminaT3.muted)
                .frame(width: 24, height: 24).accessibilityHidden(true)
            Text(verbatim: title).meminaText(.label)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            T3LoginIcon(name: "chevron-right", size: 16)
                .foregroundStyle(MeminaT3.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(minHeight: 52).contentShape(.rect)
        .foregroundStyle(MeminaT3.text)
    }

    private var connectionRows: some View {
        VStack(spacing: 0) {
            ForEach(inventory.connections) { connection in
                if connection.id != inventory.connections.first?.id {
                    Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true)
                }
                Button {
                    editor = MeminaAgentEditorTarget(connection: connection)
                } label: {
                    connectionLabel(connection.name)
                }
                .buttonStyle(T3HomeControlStyle(radius: 0))
                .accessibilityIdentifier("agent-access-connection-\(connection.id.uuidString)")
            }
        }
        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .meminaPanel()
    }

    private func load() async {
        guard let client = MeminaAgentAccessClient(pairing: pairing) else {
            inventory = .init(); error = nil; loading = false
            return
        }
        if inventory.connections.isEmpty { loading = true }
        error = nil
        defer { loading = false }
        do {
            await session.agentAccessSync?.flush()
            let result = try await client.connections()
            try Task.checkCancellation()
            inventory = result
        } catch {
            guard !Task.isCancelled else { return }
            self.error = MeminaAgentConnectionEditor.message(for: error)
        }
    }
}

private enum MeminaAgentBrand: String, CaseIterable, Identifiable {
    case claude, chatgpt, gemini, grok, cursor, codex

    var id: Self { self }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        case .grok: "Grok"
        case .cursor: "Cursor"
        case .codex: "Codex"
        }
    }

    func mark(size: CGFloat, monochrome: Bool = false) -> some View {
        let brandColors = !monochrome && (self == .claude || self == .gemini)
        return Image("MeminaAgent-\(rawValue)")
            .renderingMode(brandColors ? .original : .template)
            .resizable().scaledToFit().frame(width: size, height: size)
            .foregroundStyle(monochrome ? .white : MeminaT3.text)
    }
}

private struct MeminaAgentEditorTarget: Identifiable {
    let id: UUID
    let connection: MeminaAgentAccess.Connection?

    init() {
        id = UUID()
        connection = nil
    }

    init(connection: MeminaAgentAccess.Connection) {
        id = connection.id
        self.connection = connection
    }
}

private struct MeminaAgentConnectionEditor: View {
    private struct Setup {
        let id: UUID
        let key: String?
    }

    private enum Field: Hashable { case name, client, search }
    private static let pageSize = 20
    @BandDismiss private var dismiss
    @Environment(\.locale) private var locale
    @FocusState private var focus: Field?
    @State private var name: String
    @State private var selected: Set<UUID>
    @State private var wholeLibrary: Bool
    @State private var includeQuotes: Bool
    @State private var mode: MeminaAgentAccess.Mode
    @State private var oauthClient: String
    @State private var query = ""
    @State private var visibleCount = pageSize
    @State private var working = false
    @State private var confirmingRevoke = false
    @State private var confirmingRotation = false
    @State private var setup: Setup?
    @State private var copied = false
    @State private var error: String?
    @State private var newKey: String?
    @State private var syncPending = false

    let target: MeminaAgentEditorTarget
    let library: PeopleStore
    let client: MeminaAgentAccessClient
    let remoteURL: URL?
    let sync: MeminaAgentAccessSync?
    let serverIdentity: String?

    init(target: MeminaAgentEditorTarget, library: PeopleStore, client: MeminaAgentAccessClient,
         remoteURL: URL?, sync: MeminaAgentAccessSync?, serverIdentity: String?) {
        self.target = target
        self.library = library
        self.client = client
        self.remoteURL = remoteURL
        self.sync = sync
        self.serverIdentity = serverIdentity
        _name = State(initialValue: target.connection?.name ?? "")
        _selected = State(initialValue: Set(target.connection?.talks.map(\.id) ?? []))
        _wholeLibrary = State(initialValue: target.connection == nil || target.connection?.talkScope == .all)
        _includeQuotes = State(initialValue: target.connection?.includeQuotes ?? false)
        _mode = State(initialValue: target.connection?.mode ?? .local)
        _oauthClient = State(initialValue: target.connection?.oauthClientId ?? "")
    }

    private var filteredTalks: [ProfileTalk] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.profileTalks.filter { talk in
            !library.isDemo && (term.isEmpty || talk.title.localizedStandardContains(term) || talk.summary.localizedStandardContains(term))
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (wholeLibrary || !selected.isEmpty) && !library.isDemo
            && (mode == .local || (remoteURL != nil && !oauthClient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorHeader(title: heading, closeLabel: String(memina: setup == nil ? "Close" : "Done")) { dismiss() }
                .disabled(working)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let setup { setupContent(setup) } else { form }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(MeminaT3.text)
        .background(MeminaT3.background)
        .bandInteractiveDismissDisabled(working)
        .accessibilityIdentifier("agent-access-editor")
    }

    private var heading: String {
        if setup != nil { return String(memina: "Set up your agent") }
        if target.connection != nil { return String(memina: "Agent access") }
        return String(memina: "Connect agent")
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            field("Connection name", value: $name, focusValue: .name)
            if remoteURL != nil && target.connection == nil {
                VStack(spacing: 4) {
                    modeButton("Local agent", .local)
                    modeButton("Remote agent", .oauth)
                }
            }
            if mode == .oauth {
                field("OAuth client ID", value: $oauthClient, focusValue: .client)
                    .disabled(target.connection != nil)
                Text("Shared context is sent to the agent provider")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
            }
            if let lastUsed = target.connection?.lastUsedAt {
                let format = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)
                Text("Last used \(lastUsed.formatted(format))")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
            }
        }
        .disabled(working)

        VStack(alignment: .leading, spacing: 8) {
            if let connection = target.connection, connection.talkScope != .all {
                choice("Share all Talks", selected: wholeLibrary) { wholeLibrary.toggle() }
            }
            if wholeLibrary {
                Text("All Talks").meminaText(.section).accessibilityAddTraits(.isHeader)
                Text("This agent can read your saved Talks and new Talks as they sync.")
                    .meminaText(.secondary).foregroundStyle(MeminaT3.muted)
            } else {
                Text("Choose Talks").meminaText(.section).accessibilityAddTraits(.isHeader)
                Text("\(selected.count) of \(MeminaAgentAccess.talkLimit) selected")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                field("Search Talks", value: $query, focusValue: .search)
                    .onChange(of: query) { visibleCount = Self.pageSize }
                talks
            }
        }
        .disabled(working)

        VStack(alignment: .leading, spacing: 4) {
            choice("Include source quotes", selected: includeQuotes) { includeQuotes.toggle() }
            Text("Agents receive summaries, decisions, and tasks for shared Talks")
                .meminaText(.caption).foregroundStyle(MeminaT3.muted)
        }
        .disabled(working)

        if let error {
            Text(error).meminaText(.secondary).foregroundStyle(MeminaT3.error)
                .accessibilityIdentifier("agent-access-save-error")
        }
        Button {
            start(save)
        } label: {
            HStack(spacing: 8) {
                if working { T3OnboardingLoader(size: 18).accessibilityHidden(true) }
                Text(target.connection == nil ? "Share Talks" : "Save access")
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 7)
        }
        .buttonStyle(T3LoginButtonStyle())
        .disabled(!canSave || working)
        .accessibilityIdentifier("agent-access-save")
        if let connection = target.connection { managementActions(connection).disabled(working) }
    }

    @ViewBuilder private var talks: some View {
        let matching = filteredTalks
        if matching.isEmpty {
            MeminaEmptyLookup(title: Text(memina: query.isEmpty ? "No talks to share yet" : "No matching conversations"),
                              query: $query)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(matching.prefix(visibleCount)) { talk in
                    if talk.id != matching.first?.id { Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true) }
                    let checked = selected.contains(talk.id)
                    Button {
                        if checked { selected.remove(talk.id) } else { selected.insert(talk.id) }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(talk.title).meminaText(.secondary)
                                Text(ProfileCopy.date(talk.startedAt)).meminaText(.caption).foregroundStyle(MeminaT3.muted)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            mark(checked)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .frame(minHeight: 48).contentShape(.rect)
                    }
                    .buttonStyle(T3HomeControlStyle())
                    .accessibilityAddTraits(checked ? .isSelected : [])
                    .disabled(!checked && selected.count >= MeminaAgentAccess.talkLimit)
                    .accessibilityIdentifier("agent-access-talk-\(talk.id.uuidString)")
                }
                if matching.count > visibleCount {
                    Button("Load more") { visibleCount += Self.pageSize }
                        .buttonStyle(T3LoginButtonStyle(variant: .ghost))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
            .meminaPanel()
        }
    }

    @ViewBuilder private func managementActions(_ connection: MeminaAgentAccess.Connection) -> some View {
        if connection.mode == .local {
            Button("Copy MCP command") { copy(launchCommand(for: connection.id), secret: false) }
                .buttonStyle(T3LoginButtonStyle(variant: .outline))
            if confirmingRotation {
                Text("The current key will stop working")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                Button("Replace key") { start { try await rotate(connection) } }
                    .buttonStyle(T3LoginButtonStyle(variant: .outline))
                Button("Cancel") { confirmingRotation = false }.buttonStyle(T3LoginButtonStyle(variant: .ghost))
            } else {
                Button("Replace key") { confirmingRotation = true; confirmingRevoke = false }
                    .buttonStyle(T3LoginButtonStyle(variant: .outline))
            }
        } else if let remoteURL {
            Button("Copy MCP URL") { copy(remoteURL.absoluteString, secret: false) }
                .buttonStyle(T3LoginButtonStyle(variant: .outline))
        }
        if confirmingRevoke {
            Text("This agent will lose access to all shared Talks")
                .meminaText(.caption).foregroundStyle(MeminaT3.muted)
            Button { start { try await client.revoke(connection.id); dismiss() } } label: {
                Text("Revoke access").meminaText(.button).foregroundStyle(MeminaT3.error)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityIdentifier("agent-access-revoke-confirm")
            Button("Cancel") { confirmingRevoke = false }.buttonStyle(T3LoginButtonStyle(variant: .ghost))
        } else {
            Button { confirmingRevoke = true; confirmingRotation = false } label: {
                Text("Revoke access").meminaText(.button).foregroundStyle(MeminaT3.error)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityIdentifier("agent-access-revoke")
        }
    }

    @ViewBuilder private func setupContent(_ value: Setup) -> some View {
        if syncPending {
            Text("Talks will sync when the server is reachable")
                .meminaText(.caption).foregroundStyle(MeminaT3.muted)
        }
        if let key = value.key {
            Text("Paste the key on the computer running the connector when prompted")
                .meminaText(.secondary).fixedSize(horizontal: false, vertical: true)
            ShareLink(item: key) { Text("Share access key") }.buttonStyle(T3LoginButtonStyle())
            Button("Copy access key") { copy(key, secret: true) }.buttonStyle(T3LoginButtonStyle(variant: .outline))
                .accessibilityIdentifier("agent-access-copy-key")
            Text("Connector setup command").meminaText(.caption).foregroundStyle(MeminaT3.muted)
            let command = "./server/memina-agent.command configure \(value.id.uuidString.lowercased())"
            Text(verbatim: command).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).meminaPanel()
            Button("Copy setup command") { copy(command, secret: false) }.buttonStyle(T3LoginButtonStyle(variant: .outline))
            Button("Copy MCP command") { copy(launchCommand(for: value.id), secret: false) }
                .buttonStyle(T3LoginButtonStyle(variant: .outline))
        } else if let remoteURL {
            Text("Add this URL to your agent, then sign in with the configured account")
                .meminaText(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(verbatim: remoteURL.absoluteString).meminaText(.caption).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).meminaPanel()
            Button("Copy MCP URL") { copy(remoteURL.absoluteString, secret: false) }.buttonStyle(T3LoginButtonStyle())
        }
        if copied { Text("Copied").meminaText(.caption).foregroundStyle(MeminaT3.success) }
    }

    private func field(_ label: LocalizedStringResource, value: Binding<String>, focusValue: Field) -> some View {
        let title = String(memina: label)
        return TextField(title, text: value, prompt: Text(title).foregroundStyle(MeminaT3.muted))
            .textFieldStyle(.plain).meminaText(.body).frame(minHeight: 44)
            .textInputAutocapitalization(focusValue == .client ? .never : .sentences).autocorrectionDisabled()
            .focused($focus, equals: focusValue)
            .submitLabel(focusValue == .search ? .search : .done)
            .onSubmit { focus = nil }
            .modifier(T3OnboardingInputSurface(focused: focus == focusValue, radius: MeminaMobileCorners.control))
            .accessibilityIdentifier("agent-access-field-\(focusValue)")
    }

    private func choice(_ title: LocalizedStringResource, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(memina: title).meminaText(.button).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                mark(selected)
            }
            .padding(.horizontal, 12).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .meminaPanel(radius: MeminaMobileCorners.control)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func modeButton(_ label: LocalizedStringResource, _ value: MeminaAgentAccess.Mode) -> some View {
        choice(label, selected: mode == value) { mode = value }
    }

    private func mark(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: MeminaT3.radius)
            .fill(selected ? MeminaT3.primary : MeminaT3.control)
            .overlay { RoundedRectangle(cornerRadius: MeminaT3.radius).strokeBorder(MeminaT3.input) }
            .overlay { if selected { MDSIcon("check", size: 14).foregroundStyle(.white) } }
            .frame(width: 24, height: 24).accessibilityHidden(true)
    }

    private func start(_ action: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        focus = nil
        error = nil
        working = true
        Task {
            defer { working = false }
            do { try await action() } catch { self.error = Self.message(for: error) }
        }
    }

    private func save() async throws {
        let chosen = wholeLibrary ? [] : library.profileTalks.filter { selected.contains($0.id) && !library.isDemo }
        guard wholeLibrary || (chosen.count == selected.count && !chosen.isEmpty) else {
            error = String(memina: "A selected Talk is no longer available")
            selected = Set(chosen.map(\.id))
            return
        }
        let plans = Dictionary(grouping: library.activeProfilePlans, by: \.sourceTalkID)
        let snapshots = chosen.map { MeminaAgentAccess.Snapshot(talk: $0, plans: plans[$0.id] ?? [], includeQuotes: includeQuotes) }
        let creating = target.connection == nil
        if creating && mode == .local, newKey == nil { newKey = try MeminaAgentAccess.makeKey() }
        let key = creating && mode == .local ? newKey : nil
        let grant = MeminaAgentAccess.Grant(name: MeminaAgentAccess.bounded(name, limit: 64), mode: mode,
            expectedRevision: target.connection?.revision ?? 0, includeQuotes: includeQuotes,
            talkScope: wholeLibrary ? .all : nil, talks: snapshots,
            key: key, oauthClientId: mode == .oauth ? MeminaAgentAccess.bounded(oauthClient, limit: 255) : nil)
        if !wholeLibrary { sync?.track(selected) }
        let result = try await client.save(target.id, grant)
        if wholeLibrary, let serverIdentity {
            sync?.enableLibrary(for: serverIdentity)
            do { try await sync?.synchronizeLibrary(library) }
            catch {
                syncPending = true
                sync?.scheduleLibrarySync(library)
            }
        }
        if creating { setup = Setup(id: result.id, key: key) } else { dismiss() }
    }

    private func rotate(_ connection: MeminaAgentAccess.Connection) async throws {
        let key = try MeminaAgentAccess.makeKey()
        let result = try await client.rotate(connection.id, .init(expectedRevision: connection.revision, key: key))
        setup = Setup(id: result.id, key: key)
    }

    private func launchCommand(for id: UUID) -> String {
        "./server/memina-agent.command stdio --connection \(id.uuidString.lowercased())"
    }

    private func copy(_ value: String, secret: Bool) {
        if secret {
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: value]], options: [
                .localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)
            ])
        } else {
            UIPasteboard.general.string = value
        }
        copied = true
    }

    static func message(for error: Error) -> String {
        if let error = error as? MeminaAgentAccess.Error, case let .server(status, code) = error {
            if status == 401 { return String(memina: "Pair with the server again to manage access") }
            if status == 413 { return String(memina: "Choose fewer Talks and try again") }
            switch code {
            case "connection_limit": return String(memina: "Revoke an existing connection before adding another")
            case "remote_not_configured": return String(memina: "Remote agent access is unavailable on the server")
            case "connection_conflict": return String(memina: "This connection already exists, reopen Connections")
            case "connection_changed", "connection_not_found", "talk_unpublished":
                return String(memina: "Access changed on the server, reopen Connections")
            default: break
            }
        }
        return String(memina: "Could not reach the server for agent access")
    }
}
