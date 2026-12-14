import SwiftUI

private enum MeminaMoreRoute: String, Hashable {
    case account, security, changelog, preferences, device, privacy, help, about, connection, connections
    case voice
    case calendarApple, calendarGoogle
    /// Keep the Memina band name in every language.
    var title: String {
        switch self {
        case .voice: String(memina: "Voice profile")
        case .account: String(memina: "Your profile")
        case .security: String(memina: "Account & security")
        case .changelog: String(memina: "Changelog")
        case .preferences: String(memina: "App settings")
        // One title for the band screen, whether it opens from More or from Talks.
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    @State private var path: [MeminaMoreRoute]
    @State private var securityModel = MeminaAccountSecurityModel.forCurrentLaunch()
    @ScaledMetric(relativeTo: .largeTitle) private var avatarBaselineOffset: CGFloat = 10
    private let storeOverride: PeopleStore?
    private let selectTab: (AppTab) -> Void

    private func website(for route: MeminaMoreRoute) -> URL? {
        return route.website(in: locale)
    }

    init(showAppSettings: Bool = false, store: PeopleStore? = nil, selectTab: @escaping (AppTab) -> Void = { _ in }) {
        storeOverride = store
        self.selectTab = selectTab
        let routes: [MeminaMoreRoute] = showAppSettings ? [.preferences] : []
        _path = State(initialValue: routes)
    }
    private var store: PeopleStore { storeOverride ?? session.people }

    private func preferencesPage(focusExport: Bool = false) -> some View {
        MeminaAppSettingsView(focusExport: focusExport)
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                        featuredCards(width: geometry.size.width - 40)
                        VStack(spacing: 0) {
                            row(.security, icon: "user-round")
                            divider
                            row(.preferences, icon: "sliders-horizontal")
                            divider
                            row(.connections, icon: "cable")
                        }
                        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
                        .meminaPanel()

                        MeminaMoreGroup(title: "Information") {
                            row(.privacy, icon: "shield-lock")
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
            }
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
                    case .security: MeminaAccountSettingsView(model: securityModel)
                    case .connections:
                        MeminaAgentConnectionsView(openPairing: { path.append(.connection) },
                                                   openCalendar: openCalendar)
                    case .calendarApple: MeminaCalendarProviderSettings(provider: .apple)
                    case .calendarGoogle: MeminaCalendarProviderSettings(provider: .google)
                    case .connection: LocalServerConnectionView(pairing: session.serverPairing, showsHeader: false)
                    case .changelog, .privacy, .help, .about: EmptyView()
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
        guard let index = path.lastIndex(of: route), index > 0 else { return String(memina: "Back to More") }
        return String(memina: "Back to \(path[index - 1].title)")
    }

    private var header: some View {
        let baselineOffset = avatarBaselineOffset
        return HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("More").meminaText(.screenTitle)
                .fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8).layoutPriority(-1)
            NavigationLink(value: MeminaMoreRoute.account) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    MeminaMoreProfileName(profile: session.account.profile)
                    PersonAvatar(recipe: session.account.profile.avatar, photoData: session.account.profile.photoData, size: 36)
                        .frame(width: 44, height: 44).contentShape(.rect)
                        .alignmentGuide(.firstTextBaseline) { dimensions in
                            dimensions[VerticalAlignment.center] + baselineOffset
                        }
                }.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(MeminaMorePressStyle())
            .accessibilityLabel("Your profile")
            .accessibilityValue(session.account.profile.fullName)
            .accessibilityHint("Opens your profile")
            .accessibilityIdentifier("more-account")
        }.padding(.horizontal, 4)
    }

    private func featuredCards(width: CGFloat) -> some View {
        let stacked = typeSize >= .xxLarge || width < 312
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            NavigationLink(value: MeminaMoreRoute.device) {
                MeminaMoreBandCard()
            }
            .buttonStyle(MeminaMorePressStyle())
            .accessibilityIdentifier("more-device")

            destination(.changelog) {
                MeminaCompactChangelogInvitation()
            }
            .buttonStyle(MeminaMorePressStyle())
            .accessibilityIdentifier("more-changelog")
        }
    }

    private var divider: some View {
        Rectangle().fill(T3LoginTheme.border).frame(height: 1)
            .padding(.leading, 54).padding(.trailing, 16).accessibilityHidden(true)
    }

    @ViewBuilder private func destination<Label: View>(_ route: MeminaMoreRoute, @ViewBuilder label: () -> Label) -> some View {
        if let url = website(for: route) {
            Link(destination: url, label: label)
        } else {
            NavigationLink(value: route, label: label)
        }
    }

    private func row(_ route: MeminaMoreRoute, subtitle: LocalizedStringResource? = nil, icon: String) -> some View {
        destination(route) {
            HStack(spacing: 12) {
                T3LoginIcon(name: icon, size: 20)
                    .foregroundStyle(MeminaT3.muted).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(route.title).meminaText(.label)
                    if let subtitle {
                        Text(memina: subtitle).meminaText(.caption)
                            .foregroundStyle(MeminaT3.muted)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                T3LoginIcon(name: website(for: route) == nil ? "chevron-right" : "arrow-up-right", size: 16)
                    .foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: subtitle == nil ? 48 : 56)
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
        .meminaText(.rowTitle)
        .foregroundStyle(MeminaPieceTheme.text)
    }
}

private struct MeminaMoreGroup<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(memina: title).meminaText(.counter)
                .foregroundStyle(MeminaPieceTheme.muted)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
                .meminaPanel()
        }
    }
}

/// The device screen and this tile read the same telemetry. Only example data needs a clock.
private struct MeminaMoreBandCard: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var visible
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    var body: some View {
        let telemetry = session.deviceTelemetry(at: .now)
        Group {
            if telemetry.demoBattery && visible && scenePhase == .active {
                TimelineView(.periodic(from: .now, by: 4)) { tick in
                    reading(session.deviceTelemetry(at: tick.date))
                }
            } else {
                reading(telemetry)
            }
        }
    }

    private func reading(_ telemetry: MeminaDeviceTelemetry) -> some View {
        let connected = telemetry.status.connected
        let percent = connected ? telemetry.status.validBatteryPercent : 0
        let fillTone = percent.map(T3DeviceTone.battery) ?? MeminaT3.muted
        let numberTone = connected ? (percent.map { $0 <= 30 ? fillTone : MeminaT3.text } ?? MeminaT3.muted)
            : MeminaT3.muted
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(decorative: "MeminaHomeBandMark").resizable().scaledToFit().frame(width: 20, height: 20)
                Text(verbatim: "Memina band").meminaText(.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            VStack(alignment: .leading, spacing: 6) {
                T3HomeBatteryPercentage(percent: percent, charging: connected && telemetry.charging, role: .screenTitle,
                                        chargingIconSize: 14, chargingSpacing: 5)
                    .foregroundStyle(numberTone)
                GeometryReader { geometry in
                    Capsule().fill(MeminaT3.input)
                        .overlay(alignment: .leading) {
                            Capsule().fill(fillTone)
                                .frame(width: geometry.size.width * CGFloat(percent ?? 0) / 100)
                                .animation(appReduced ? nil : T3LoginTheme.transition, value: percent)
                        }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .meminaPanel()
        .contentShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memina band")
        .accessibilityValue(MeminaMoreStatus.device(telemetry.status))
    }
}

private struct MeminaCompactChangelogInvitation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            T3LoginIcon(name: "arrow-up-right", size: 18)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 12)
            Text("Changelog").meminaText(.section)
            Text("The way we build our device").meminaText(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background {
            GeometryReader { geometry in
                let size = geometry.size
                Image(decorative: "MeminaChangelogBlueprint")
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(size.width, size.height * 1038 / 900), height: size.height, alignment: .topTrailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .background(Color(red: 18 / 255, green: 44 / 255, blue: 70 / 255))
        }
        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .overlay { MeminaSquircle(cornerRadius: MeminaMobileCorners.container).strokeBorder(MeminaT3.border) }
        .contentShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Changelog, The way we build our device")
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
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                MDSIconButton(icon: "arrow-left", label: .verbatim(backLabel)) { dismiss() }
                    .accessibilityIdentifier("more-back")
                Text(title).meminaText(.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("more-page-title")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .buttonStyle(MeminaMorePressStyle()).padding(.horizontal, 16).padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(MeminaPieceTheme.background.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .accessibilityElement(children: .contain).accessibilityIdentifier("more-page-\(identifier)")
    }
}
