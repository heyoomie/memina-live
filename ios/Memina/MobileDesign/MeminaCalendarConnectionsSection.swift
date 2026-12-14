import SwiftUI
import UIKit

struct MeminaCalendarConnectionsSection: View {
    @Environment(AppSession.self) private var session
    let open: (MeminaCalendarProvider) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Calendars").meminaText(.section).accessibilityAddTraits(.isHeader)
            providerCard(.apple)
            providerCard(.google)
        }
    }

    private func providerCard(_ provider: MeminaCalendarProvider) -> some View {
        let status = session.calendars.isConnected(provider)
            ? String(memina: "Connected") : String(memina: "Not connected")
        return Button { open(provider) } label: {
            HStack(spacing: 16) {
                MeminaCalendarProviderIcon(provider: provider).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.title).meminaText(.label)
                    Text(status)
                        .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                T3LoginIcon(name: "chevron-right", size: 16)
                    .foregroundStyle(MeminaT3.muted).accessibilityHidden(true)
            }
            .padding(12)
            .frame(minHeight: 56).contentShape(.rect)
            .foregroundStyle(MeminaT3.text)
        }
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.cardFace))
        .background(MeminaT3.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.cardFace))
        .accessibilityLabel(provider.title)
        .accessibilityValue(status)
        .accessibilityIdentifier("calendar-connection-\(provider.rawValue)")
        .padding(MeminaMobileCorners.cardInset)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer, fill: MeminaT3.control)
    }
}

struct MeminaCalendarProviderSettings: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var attemptedConnection = false
    let provider: MeminaCalendarProvider

    private var connection: MeminaCalendarConnection { session.calendars }
    private var sources: [MeminaCalendarSource] { connection.sources.filter { $0.provider == provider } }
    private var writable: [MeminaCalendarSource] { sources.filter(\.writable) }
    private var writesHere: Bool { writable.contains { $0.id == connection.settings.destination } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if connection.isConnected(provider) {
                    calendarPanel("Show events on Home") {
                        ForEach(sources) { source in
                            if source.id != sources.first?.id { calendarDivider }
                            option(source.title, selected: connection.settings.selected.contains(source.id), multiple: true) {
                                connection.select(source.id)
                            }
                            .accessibilityIdentifier("calendar-read-\(source.id)")
                        }
                    }
                    if !writable.isEmpty { destinationPanel }
                    Button("Disconnect") {
                        attemptedConnection = false
                        connection.disconnect(provider)
                    }
                    .buttonStyle(T3LoginButtonStyle(variant: .outline))
                    .accessibilityIdentifier("calendar-disconnect")
                } else {
                    connectionSetup
                }
                if let error = connection.error, attemptedConnection || writesHere {
                    Text(error).meminaText(.secondary).foregroundStyle(MeminaT3.error)
                        .accessibilityIdentifier("calendar-connection-error")
                    if !connection.authorized, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { openURL(settingsURL) }
                            .buttonStyle(T3LoginButtonStyle(variant: .outline))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { connection.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            let wasAuthorized = connection.authorized
            connection.refresh()
            if !wasAuthorized && connection.authorized && attemptedConnection {
                connection.error = nil
                attemptedConnection = false
            }
        }
    }

    private var connectionSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            if provider == .google {
                Text("Add your Google account in iPhone Settings → Apps → Calendar → Calendar Accounts, then turn on Calendars.")
                    .meminaText(.secondary).foregroundStyle(MeminaT3.muted)
            } else if attemptedConnection && connection.authorized {
                Text("Create a calendar in the Calendar app or turn on iCloud Calendar in iPhone Settings.")
                    .meminaText(.secondary).foregroundStyle(MeminaT3.muted)
            }
            Button {
                attemptedConnection = true
                Task { await connection.connect(provider: provider) }
            } label: {
                HStack(spacing: 10) {
                    if connection.requesting { T3OnboardingLoader(size: 16).accessibilityHidden(true) }
                    Text("Connect calendar")
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(T3LoginButtonStyle())
            .disabled(connection.requesting)
            .accessibilityIdentifier("calendar-connect")
        }
    }

    private var destinationPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            calendarPanel("Add meetings to") {
                option(String(memina: "None"), selected: !writesHere) {
                    if writesHere { connection.setDestination(nil) }
                }
                .accessibilityIdentifier("calendar-destination-none")
                ForEach(writable) { source in
                    calendarDivider
                    option(source.title, selected: source.id == connection.settings.destination) {
                        connection.setDestination(source.id)
                    }
                    .accessibilityIdentifier("calendar-destination-\(source.id)")
                }
            }
            if writesHere {
                Toggle("Automatically add confirmed meetings", isOn: Binding(
                    get: { connection.settings.automatic },
                    set: {
                        connection.setAutomatic($0)
                        if $0 { connection.synchronize(plans: session.calendarPlans) }
                    }
                ))
                .toggleStyle(MDSToggleStyle())
                .meminaText(.navigation)
                .accessibilityIdentifier("calendar-automatic")
            } else if let destination = connection.destinationName {
                Text("Current calendar for new meetings: \(destination)")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
            }
        }
    }

    private func calendarPanel<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).meminaText(.section).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content)
                .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
                .meminaPanel()
        }
    }

    private func option(_ title: String, selected: Bool, multiple: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(verbatim: title).meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if multiple {
                    T3OnboardingCheck(selected: selected)
                } else {
                    T3OnboardingRadio(selected: selected)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: 0))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private var calendarDivider: some View {
    Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true)
}
