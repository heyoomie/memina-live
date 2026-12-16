import SwiftUI

private enum MeminaMoreRoute: String, Hashable {
    case account, security, changelog, preferences, device, privacy, help, about, connection, connections
    case voice
    case calendarApple, calendarGoogle
    #if DEBUG
    case privacyGuide, helpGuide, exportSettings, testSettings
    #endif
    var title: String {
        switch self {
        #if DEBUG
        case .privacyGuide: String(memina: "Privacy guide")
        case .helpGuide: String(memina: "Help guide")
        case .exportSettings: String(memina: "App settings")
        case .testSettings: String(memina: "Test")
        #endif
        case .voice: String(memina: "Voice profile")
        case .account: String(memina: "Your profile")
        case .security: String(memina: "Account & security")
        case .changelog: String(memina: "Changelog")
        case .preferences: String(memina: "App settings")
        // One title for the band screen, whether it opens from Settings or from Talks.
        case .device: "Memina band"
        case .privacy: String(memina: "Privacy & data")
        case .help: String(memina: "Help")
        case .about: String(memina: "About Memina")
        case .connection: String(memina: "Server connection")
        case .connections: String(memina: "Connections")
        case .calendarApple: MeminaCalendarProvider.apple.title
        case .calendarGoogle: MeminaCalendarProvider.google.title
        }
    }
    func website(in locale: Locale) -> URL? {
        let prefix = locale.language.languageCode?.identifier == "ru" ? "/ru" : ""
        let path: String
        switch self {
        case .changelog: path = "/changelog"
        case .privacy: path = "/privacy"
        case .help: path = "/testers"
        case .about: path = "/#intro-title"
        default: return nil
        }
        return URL(string: "https://memina.tech" + prefix + path)
    }

}

struct MoreView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.bandDockHeight) private var dockHeight
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @State private var path: [MeminaMoreRoute]
    private let storeOverride: PeopleStore?
    private let selectTab: (AppTab) -> Void

    private func website(for route: MeminaMoreRoute) -> URL? {
        #if DEBUG
        // Keep the archived native layouts reachable in their explicit design and test fixture.
        if MeminaLaunchOptions.current.contains(.nativeMorePreview) { return nil }
        #endif
        return route.website(in: locale)
    }

    init(showAppSettings: Bool = false, store: PeopleStore? = nil, selectTab: @escaping (AppTab) -> Void = { _ in }) {
        storeOverride = store
        self.selectTab = selectTab
        var routes: [MeminaMoreRoute] = showAppSettings ? [.preferences] : []
        #if DEBUG
        let options = MeminaLaunchOptions.current
        if options.contains(.accountSettings) { routes = [.security] }
        if options.contains(.openMilestone) { routes = [.account] }
        #endif
        _path = State(initialValue: routes)
    }
    private var store: PeopleStore { storeOverride ?? session.people }

    private func preferencesPage(focusExport: Bool = false) -> some View {
        #if DEBUG
        MeminaAppSettingsView(focusExport: focusExport, openTest: { path.append(.testSettings) })
        #else
        MeminaAppSettingsView(focusExport: focusExport)
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header.padding(.bottom, 8)
                    VStack(spacing: 0) {
                        bandRow
                        divider
                        row(.security, icon: "user-round")
                        divider
                        row(.preferences, icon: "sliders-horizontal")
                        divider
                        row(.connections, icon: "cable")
                    }
                    Rectangle().fill(MeminaT3.text.opacity(0.16))
                        .frame(height: 1).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        row(.privacy, icon: "shield-lock")
                        divider
                        row(.changelog, icon: "history")
                        divider
                        row(.help, icon: "life-buoy")
                        divider
                        row(.about, icon: "info")
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, dockHeight + 12)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("more-scroll")
            .clipped()
            .background(MeminaPieceTheme.background.ignoresSafeArea())
            .background(BandNavigationGestures().frame(width: 0, height: 0))
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MeminaMoreRoute.self) { route in
                // The voice flow owns its header and leaves through dismiss.
                if route == .voice { MeminaOwnVoiceView() }
                else if route == .account {
                    AccountView(store: session.account, people: store,
                                backLabel: backLabel(for: route),
                                backIdentifier: "more-back", titleIdentifier: "more-page-title")
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("more-page-account")
                }
                else if route == .device {
                    MeminaDeviceView(backLabel: backLabel(for: route), backIdentifier: "more-back",
                                     titleIdentifier: "more-page-title")
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("more-page-device")
                } else {
                MeminaMorePage(title: route.title, identifier: route.rawValue,
                               backLabel: backLabel(for: route)) {
                    switch route {
                    case .voice, .device, .account: EmptyView()
                    case .preferences: preferencesPage()
                    case .security: MeminaAccountSettingsView(model: session.accountSecurity)
                    case .connections:
                        MeminaAgentConnectionsView(openPairing: { path.append(.connection) },
                                                   openCalendar: openCalendar)
                    case .calendarApple: MeminaCalendarProviderSettings(provider: .apple)
                    case .calendarGoogle: MeminaCalendarProviderSettings(provider: .google)
                    case .connection: LocalServerConnectionView(pairing: session.serverPairing, showsHeader: false)
                    #if DEBUG
                    case .changelog:
                        MeminaChangelogView(presentation: MeminaLaunchOptions.current.contains(.changelogCompact) ? .compact : .cover)
                    case .privacy: MeminaPrivacyOverviewView(open: openPreviewAction)
                    case .help: MeminaHelpView(open: openPreviewAction)
                    case .privacyGuide: MeminaInformationView(kind: .privacy)
                    case .helpGuide: MeminaInformationView(kind: .help)
                    case .about: MeminaInformationView(kind: .about)
                    case .exportSettings: preferencesPage(focusExport: true)
                    case .testSettings: MeminaTestSettingsView(openVoice: { path.append(.voice) })
                    #else
                    case .changelog, .privacy, .help, .about: EmptyView()
                    #endif
                    }
                }
                }
            }
        }
        .animation(T3HomeMotion.transition, value: path)
        .foregroundStyle(MeminaPieceTheme.text).tint(MeminaPieceTheme.ice)
        .transformPreference(BandDockHiddenPreference.self) { $0 = $0 || !path.isEmpty }
    }

    private func openCalendar(_ provider: MeminaCalendarProvider) {
        switch provider {
        case .apple: path.append(.calendarApple)
        case .google: path.append(.calendarGoogle)
        case .outlook, .other: break
        }
    }

    private func backLabel(for route: MeminaMoreRoute) -> String {
        guard let index = path.lastIndex(of: route), index > 0 else { return String(memina: "Back to Settings") }
        return String(memina: "Back to \(path[index - 1].title)")
    }

    #if DEBUG
    private func openPreviewAction(_ action: MeminaSupportAction) {
        switch action {
        case .talks, .people:
            path.removeAll()
            selectTab(action == .talks ? .conversations : .people)
        case .connection: path.append(.connection)
        case .library, .settings: path.append(.testSettings)
        case .export: path.append(.exportSettings)
        case .helpGuide: path.append(.helpGuide)
        case .privacyGuide: path.append(.privacyGuide)
        }
    }
    #endif

    private var header: some View {
        let profile = session.account.profile
        return NavigationLink(value: MeminaMoreRoute.account) {
            HStack(spacing: 14) {
                PersonAvatar(recipe: profile.avatar, photoData: profile.photoData, size: 50)
                MeminaMoreProfileName(profile: profile)
                    .frame(maxWidth: .infinity, alignment: .leading)
                T3LoginIcon(name: "chevron-right", size: 16)
                    .foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 4)
            .contentShape(.rect)
        }
        .buttonStyle(MeminaMorePressStyle())
        .accessibilityLabel("Your profile")
        .accessibilityValue(profile.fullName)
        .accessibilityHint("Opens your profile")
        .accessibilityIdentifier("more-account")
    }

    private var divider: some View {
        Rectangle().fill(MeminaT3.raised)
            .frame(height: 1)
            .padding(.leading, 40).padding(.trailing, 4)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func destination<Label: View>(_ route: MeminaMoreRoute, @ViewBuilder label: () -> Label) -> some View {
        if let url = website(for: route) {
            Link(destination: url, label: label)
        } else {
            NavigationLink(value: route, label: label)
        }
    }

    @ViewBuilder private var bandRow: some View {
        let telemetry = session.deviceTelemetry(at: .now)
        if telemetry.demoBattery && isVisible && path.isEmpty && scenePhase == .active {
            TimelineView(.periodic(from: .now, by: 4)) { tick in
                bandRow(session.deviceTelemetry(at: tick.date))
            }
        } else {
            bandRow(telemetry)
        }
    }

    private func bandRow(_ telemetry: MeminaDeviceTelemetry) -> some View {
        row(.device, icon: "watch", telemetry: telemetry)
            .accessibilityLabel("Memina band")
            .accessibilityValue(MeminaMoreStatus.device(telemetry.status))
    }

    private func row(_ route: MeminaMoreRoute, icon: String,
                     telemetry: MeminaDeviceTelemetry? = nil) -> some View {
        destination(route) {
            HStack(spacing: 16) {
                T3LoginIcon(name: icon, size: 20)
                    .foregroundStyle(MeminaT3.muted)
                Text(route.title).meminaText(.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let telemetry {
                    MeminaBandReading(telemetry: telemetry)
                }
                T3LoginIcon(name: website(for: route) == nil ? "chevron-right" : "arrow-up-right", size: 16)
                    .foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 4).padding(.vertical, 12)
            .frame(minHeight: 48)
            .contentShape(.rect).accessibilityElement(children: .combine)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: 0))
        .foregroundStyle(MeminaPieceTheme.text)
        .accessibilityHint("Opens \(route.title)")
        .accessibilityIdentifier("more-\(route.rawValue)")
    }
}

/// The stored name remains complete; only this compact navigation label chooses a fitting form.
private struct MeminaMoreProfileName: View {
    let profile: AccountProfile

    private var full: String { profile.fullName.isEmpty ? String(memina: "Your profile") : profile.fullName }
    private var compact: String {
        let first = profile.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = profile.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, let initial = last.first else { return full }
        return "\(first) \(String(initial).uppercased())."
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(full).fixedSize(horizontal: true, vertical: false)
            Text(compact).fixedSize(horizontal: true, vertical: false)
            // The user's alternate full-name truncation covers exceptionally long first names.
            Text(full).lineLimit(1).truncationMode(.tail)
        }
        .meminaText(.title)
        .foregroundStyle(MeminaPieceTheme.text)
    }
}

private struct MeminaBandReading: View {
    let telemetry: MeminaDeviceTelemetry

    var body: some View {
        if telemetry.status.connected, let percent = telemetry.status.validBatteryPercent {
            T3HomeBatteryPercentage(percent: percent, charging: telemetry.charging, role: .label,
                                    chargingIconSize: 12, chargingSpacing: 4, chargingIconColor: T3LoginTheme.success)
                .foregroundStyle(T3DeviceTone.battery(percent))
        } else {
            Text(memina: telemetry.status.connected ? "Connected" : "Not connected")
                .meminaText(.caption).foregroundStyle(MeminaT3.muted)
        }
    }
}

private struct MeminaMorePressStyle: ButtonStyle {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .brightness(configuration.isPressed ? 0.03 : 0)
            .animation(reduceMotion ? nil : configuration.isPressed
                ? .easeOut(duration: 0.10) : .spring(duration: 0.28, bounce: 0.06),
                value: configuration.isPressed)
    }
}

struct MeminaMorePage<Content: View>: View {
    let title: String
    let identifier: String
    let backLabel: String
    var titleRole: MeminaTextRole = .title
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                BandBackButton(label: .verbatim(backLabel)) { dismiss() }
                    .accessibilityIdentifier("more-back")
                Text(title).meminaText(titleRole)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("more-page-title")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .buttonStyle(MeminaMorePressStyle())
            .meminaPageHeaderInsets()
            .accessibilityElement(children: .contain)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(MeminaPieceTheme.background.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .accessibilityElement(children: .contain).accessibilityIdentifier("more-page-\(identifier)")
    }
}
