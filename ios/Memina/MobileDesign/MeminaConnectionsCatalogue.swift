import SwiftUI

enum MeminaConnectionEntry: String, CaseIterable, Identifiable {
    case apple, google, outlook, telegram, slack, gmail, outlookMail, reminders, todoist, notion, drive

    var id: String { rawValue }
    var title: String {
        switch self {
        case .apple: "Apple Calendar"
        case .google: "Google Calendar"
        case .outlook: "Outlook Calendar"
        case .telegram: "Telegram"
        case .slack: "Slack"
        case .gmail: "Gmail"
        case .outlookMail: "Outlook Mail"
        case .reminders: "Apple Reminders"
        case .todoist: "Todoist"
        case .notion: "Notion"
        case .drive: "Google Drive"
        }
    }
    var summary: String {
        switch self {
        case .apple: String(memina: "Bring your meetings into your iPhone calendar")
        case .google: String(memina: "Plan meetings around your Google calendars")
        case .outlook: String(memina: "Keep work meetings and availability together")
        case .telegram: String(memina: "Message your contacts from your own account")
        case .slack: String(memina: "Share updates and follow-ups with your team")
        case .gmail: String(memina: "Turn your conversations into email drafts")
        case .outlookMail: String(memina: "Prepare follow-up emails for work")
        case .reminders: String(memina: "Keep promises and to-dos in your lists")
        case .todoist: String(memina: "Turn next steps into tasks with due dates")
        case .notion: String(memina: "Save summaries to your workspace")
        case .drive: String(memina: "Keep transcripts and summaries in your files")
        }
    }
    var category: String {
        switch self {
        case .apple, .google, .outlook: String(memina: "Calendars")
        case .telegram, .slack: String(memina: "Messages")
        case .gmail, .outlookMail: String(memina: "Email")
        case .reminders, .todoist: String(memina: "Tasks")
        case .notion, .drive: String(memina: "Summaries & files")
        }
    }
    /// The same localized strings as `category`, so grouping compares like with like.
    static var categories: [String] {
        [String(memina: "Calendars"), String(memina: "Messages"), String(memina: "Email"), String(memina: "Tasks"), String(memina: "Summaries & files")]
    }
    var calendarProvider: MeminaCalendarProvider? {
        switch self {
        case .apple: .apple
        case .google: .google
        case .outlook: .outlook
        default: nil
        }
    }
    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || (title + " " + summary + " " + category).localizedCaseInsensitiveContains(term)
    }
}

struct MeminaConnectionsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var searchOpen = false
    @State private var connectedOnly = false
    /// The connected calendar whose Disconnect choice is open.
    @State private var managing: MeminaConnectionEntry?

    private var entries: [MeminaConnectionEntry] {
        MeminaConnectionEntry.allCases.filter { $0.matches(query) && (!connectedOnly || isConnected($0)) }
    }
    private func isConnected(_ entry: MeminaConnectionEntry) -> Bool {
        entry.calendarProvider.map { session.calendars.isConnected($0) } ?? false
    }
    private var motion: Animation? { reduceMotion ? nil : .spring(duration: 0.3, bounce: 0) }

    var body: some View {
        VStack(spacing: 0) {
            MeminaConnectionsToolbar(query: $query, isOpen: $searchOpen, connectedOnly: $connectedOnly)
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if entries.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "No connections yet" : "No matching connections")
                                .meminaText(.section)
                            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "Explore the apps in All" : "Try an app name or another word")
                                .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                        }.fixedSize(horizontal: false, vertical: true).padding(.top, 20)
                            .accessibilityIdentifier("connections-empty")
                    }
                    ForEach(MeminaConnectionEntry.categories, id: \.self) { category in
                        let group = entries.filter { $0.category == category }
                        if !group.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(category).meminaText(.badge)
                                    .foregroundStyle(MeminaPieceTheme.muted).accessibilityAddTraits(.isHeader)
                                VStack(spacing: 0) {
                                    ForEach(group) { entry in
                                        if entry != group.first {
                                            Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true)
                                        }
                                        row(entry)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .meminaPanel(radius: MeminaMobileCorners.largeContainer)
                            }
                        }
                    }
                }.padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 32)
                    .meminaGlyphSearch(query)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively).clipped()
            .accessibilityIdentifier("connections-scroll")
        }
        .foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
        // Existing connection state stays truthful; browsing never requests access or writes.
        .task {
            #if DEBUG
            if MeminaLaunchOptions.current.contains(.calendarConnectedFixture), !session.calendars.connected {
                await session.calendars.connect(provider: .apple)
            }
            #endif
            session.calendars.refresh()
        }
    }

    /// Connected calendars keep a way to stop automatic sync. Apps that are not available yet stay
    /// in the list, dimmed in place, so nothing opens an empty page.
    private func row(_ entry: MeminaConnectionEntry) -> some View {
        let connected = isConnected(entry)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                guard connected else { return }
                withAnimation(motion) { managing = managing == entry ? nil : entry }
            } label: {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                layout {
                    MeminaConnectionLogo(entry: entry).frame(width: 36, height: 36)
                        .saturation(connected ? 1 : 0.15).opacity(connected ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(MeminaSearchHighlight.text(entry.title, query: query)).meminaText(.item)
                            .foregroundStyle(connected ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
                        Text(entry.summary).meminaText(.secondary)
                            .foregroundStyle(MeminaPieceTheme.muted)
                    }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    MeminaConnectionChip(connected: connected)
                }.padding(.vertical, 13).frame(minHeight: 76).contentShape(.rect)
            }
            .buttonStyle(MeminaSoftPressStyle()).disabled(!connected)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("connection-\(entry.id)")
            .accessibilityValue(connected ? "Connected" : "Coming soon")
            .accessibilityHint(connected ? "Shows the option to disconnect" : "")
            if connected, managing == entry, let provider = entry.calendarProvider {
                disconnectChoice(entry, provider: provider)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func disconnectChoice(_ entry: MeminaConnectionEntry, provider: MeminaCalendarProvider) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Memina adds your confirmed meetings to \(provider.title) on its own\nDisconnecting stops that, and events already added stay in your calendar\nConnecting again is not available yet")
                .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            MDSButtonGroup {
                Button("Disconnect") { disconnect(provider) }
                    .buttonStyle(MDSActionStyle(role: .destructive))
                    .accessibilityLabel("Disconnect \(provider.title)")
                    .accessibilityIdentifier("connection-\(entry.id)-disconnect")
                Button("Keep connected") { withAnimation(motion) { managing = nil } }
                    .buttonStyle(MDSActionStyle(role: .secondary))
                    .accessibilityIdentifier("connection-\(entry.id)-keep")
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .meminaPanel(radius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.largeContainer, inset: 12), fill: MeminaT3.raised)
        .padding(.bottom, 12)
    }

    /// Stops automatic sync for this provider. When no listed calendar stays connected, the whole
    /// calendar connection ends, so background sync stops writing events.
    private func disconnect(_ provider: MeminaCalendarProvider) {
        let calendars = session.calendars
        calendars.disconnect(provider)
        let listed = MeminaConnectionEntry.allCases.compactMap(\.calendarProvider)
        if !listed.contains(where: { calendars.isConnected($0) }) { calendars.disconnect() }
        withAnimation(motion) { managing = nil }
    }
}

/// Shows at a glance which apps are connected; apps not available yet read as dimmed.
private struct MeminaConnectionChip: View {
    let connected: Bool
    var body: some View {
        HStack(spacing: 6) {
            if connected {
                Circle().fill(MeminaPieceTheme.ice).frame(width: 6, height: 6)
            }
            Text(connected ? "Connected" : "Coming soon").meminaText(.counter)
                .fixedSize()
        }
        .foregroundStyle(connected ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(connected ? MDSTheme.adaptive(\.wash) : MeminaPieceTheme.control.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct MeminaConnectionLogo: View {
    let entry: MeminaConnectionEntry
    var body: some View {
        Group {
            if let provider = entry.calendarProvider {
                MeminaCalendarProviderIcon(provider: provider)
            } else if entry == .outlookMail {
                Image("ConnectionOutlook").resizable().scaledToFit()
            } else {
                Image("Connection-\(entry.rawValue)").resizable().scaledToFit()
            }
        }.accessibilityHidden(true)
    }
}

/// The provider mark itself, with no surrounding tile, border or container fill.
struct MeminaCalendarProviderIcon: View {
    let provider: MeminaCalendarProvider
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            Group {
                switch provider {
                case .google: Image("ConnectionGoogleCalendar").resizable().scaledToFit()
                case .outlook: Image("ConnectionOutlook").resizable().scaledToFit()
                case .apple:
                    VStack(spacing: 0) {
                        Text(ProfileCopy.date(.now, format: "MMM").uppercased())
                            .font(.custom("Sora-SemiBold", fixedSize: size * 0.18)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: size * 0.29)
                            .background(Color(hex: 0xEE5153), in: Rectangle())
                        Text(ProfileCopy.date(.now, format: "d"))
                            .font(.custom("Sora-Regular", fixedSize: size * 0.46)).foregroundStyle(Color(hex: 0x1A1A1A))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(hex: 0xF3F2EE), in: Rectangle())
                    }.clipShape(RoundedRectangle(cornerRadius: size * 0.12))
                case .other: MeminaPieceIcon("calendar-event", size: size, scales: false)
                }
            }.frame(width: size, height: proxy.size.height)
        }.accessibilityHidden(true)
    }
}
