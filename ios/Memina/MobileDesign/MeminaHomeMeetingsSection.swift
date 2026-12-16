import SwiftUI

struct MeminaHomeMeetingsSection: View {
    @Environment(AppSession.self) private var session
    @Environment(\.meminaLaunchOptions) private var launchOptions
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    let reminders: MeminaMeetingReminders
    var showsFullSchedule = false
    let previewSource: (MeminaMeetingConversationSource) -> Void

    var body: some View {
        let store = session.people
        let plans = store.activeProfilePlans.filter { $0.kind == .meeting }
        let taskReminders = store.profilePlans.filter(\.isPendingTask).compactMap(MeminaMeetingReminderTarget.init(localPlan:))
        let connection = !session.demoEnabled && session.calendars.connected ? session.calendars : nil
        let scope = reminderScope
        TimelineView(.everyMinute) { tick in
            let now = MeminaTestClock.fixtureNow(tick.date)
            let day = Calendar.current.startOfDay(for: now)
            let entries = MeminaAgendaEntry.schedule(plans: plans, connection: connection, now: now)
            let plansByID = Dictionary(plans.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let agenda = showsFullSchedule || scope == .preview || !isVisible || scenePhase != .active ? nil : MeminaMeetingReminders.Agenda(
                scope: scope,
                targets: entries.filter { entry in
                    !entry.allDay && (entry.planID.flatMap { plansByID[$0] }?.isDone != true)
                }.map(MeminaMeetingReminderTarget.init) + taskReminders, calendar: reminderCalendarScope(connection),
                localIsAuthoritative: !launchOptions.isIsolated && (scope == .demo || session.usesOwnLibrary) && store.errorMessage == nil)
            let visibleEntries = showsFullSchedule ? entries : MeminaAgendaEntry.homeSchedule(entries, now: now)
            MeminaMeetingDay(entries: visibleEntries, hasLaterMeetings: visibleEntries.count < entries.count,
                             plans: plansByID, store: store, now: now,
                             reminders: reminders, scope: scope, layout: showsFullSchedule ? .fullSchedule : .home,
                             previewSource: previewSource)
                .id(day)
                .task(id: connection != nil) { connection?.refreshForHomeAgenda(now: tick.date) }
                .task(id: agenda) { if let agenda { await reminders.reconcile(agenda) } }
        }
        .id(ObjectIdentifier(store))
    }

    private var reminderScope: MeminaMeetingReminders.Scope {
        #if DEBUG && targetEnvironment(simulator)
        if launchOptions.contains(.homeFixture), launchOptions.contains(.homeReminderDelivery) { return .demo }
        #endif
        if launchOptions.isIsolated { return .preview }
        return session.demoEnabled ? .demo : .library
    }

    private func reminderCalendarScope(_ connection: MeminaCalendarConnection?) -> MeminaMeetingReminders.CalendarScope {
        guard let connection else { return .disconnected }
        return connection.loadedInterval.map { .visible($0) } ?? .loading
    }
}

struct MeminaMeetingDay: View {
    enum Layout {
        case home, fullSchedule
        #if DEBUG
        case expandedPreview, cardsPreview
        #endif
    }

    let entries: [MeminaAgendaEntry]
    let hasLaterMeetings: Bool
    let plans: [UUID: ProfilePlan]
    let store: PeopleStore
    let now: Date
    let reminders: MeminaMeetingReminders
    let scope: MeminaMeetingReminders.Scope
    let layout: Layout
    let previewSource: (MeminaMeetingConversationSource) -> Void

    @State private var expandedDay = false
    @State private var collapsedDays: Set<Date> = []
    @State private var showsHistory = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var animation: Animation? { appReduced ? nil : MeminaMotion.expansion }

    var body: some View {
        switch layout {
        case .home: homePreview(expanded: expandedDay)
        case .fullSchedule: fullSchedule
        #if DEBUG
        case .expandedPreview: homePreview(expanded: true)
        case .cardsPreview:
            VStack(spacing: 6) {
                ForEach(entries) { entry in meetingCard(entry, showsJoin: true) }
            }
        #endif
        }
    }

    private func homePreview(expanded: Bool) -> some View {
        let showsSchedule = expanded && !entries.isEmpty
        let upcomingMeeting = showsSchedule ? nil : nextMeeting

        return VStack(alignment: .leading, spacing: 8) {
            heading(showsSchedule: showsSchedule).meminaHomeArrival(.label)
            Group {
                if showsSchedule {
                    VStack(spacing: 6) {
                        MeminaPagedRows(entries, id: \.id, pageSize: 12, identifier: "home-meetings-more", t3: true) { entry in
                            meetingCard(entry, showsJoin: true, onHome: true)
                                .meminaHomeArrival(.row, order: 1)
                        }
                    }
                } else if let upcomingMeeting {
                    nextCard(upcomingMeeting)
                } else {
                    let message: LocalizedStringResource = hasLaterMeetings
                        ? .init("No meetings today", table: "HomePlaceholders")
                        : .init("No upcoming meetings", table: "HomePlaceholders")
                    MeminaHomeEmptyState(title: Text(memina: message))
                        .accessibilityIdentifier("home-meetings-empty")
                }
            }
            .meminaHomeArrival(.row, order: 1)
        }
        .padding(.top, 4)
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-meetings")
    }

    private var fullSchedule: some View {
        let past = MeminaAgendaEntry.past(plans: Array(plans.values), now: now)
        return MeminaHomeSectionList(section: .meetings, revealsHistory: showsHistory && !past.isEmpty) {
            if entries.isEmpty {
                MeminaHomeEmptyState(title: Text(memina: LocalizedStringResource("No upcoming meetings", table: "HomePlaceholders")))
            }
            dayGroups(entries)
            if !past.isEmpty {
                MeminaHomeHistory(section: .meetings, expanded: $showsHistory) {
                    dayGroups(past, past: true)
                }
            }
        }
    }

    private func dayGroups(_ entries: [MeminaAgendaEntry], past: Bool = false) -> some View {
        let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.start) }
            .sorted { past ? $0.key > $1.key : $0.key < $1.key }
        return ForEach(days, id: \.key) { date, meetings in
            dayGroup(date, meetings: meetings, past: past)
        }
    }

    private func dayGroup(_ date: Date, meetings: [MeminaAgendaEntry], past: Bool) -> some View {
        let id = ProfileCopy.date(date, format: "yyyyMMdd")
        let dateFormat = Date.FormatStyle.dateTime.weekday(.wide).month(.abbreviated).day().locale(locale)
        let title = date.formatted(Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
                                   ? dateFormat : dateFormat.year())
        let expanded = !collapsedDays.contains(date)
        let state = expanded ? String(memina: "Expanded") : String(memina: "Collapsed")
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(animation) {
                    if expanded { collapsedDays.insert(date) } else { collapsedDays.remove(date) }
                }
            } label: {
                MeminaLibraryGroupHeading(title: Text(verbatim: title), count: meetings.count, expanded: expanded)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: "\(meetings.count.formatted()), \(state)"))
            .accessibilityIdentifier("meetings-toggle-\(id)")

            if expanded {
                LazyVStack(spacing: 6) {
                    MeminaPagedRows(meetings, pageSize: 12, identifier: "meetings-load-more-\(id)") { entry in
                        meetingCard(entry, showsJoin: !past)
                    }
                }
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meetings-day-\(id)")
    }

    private var nextMeeting: MeminaAgendaEntry? {
        let calendar = Calendar.current
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let pending = entries.filter { entry in
            plan(for: entry)?.isDone != true && (entry.start >= minute || (entry.end ?? entry.start) > now)
        }
        return pending.first { !$0.allDay && calendar.isDate($0.start, inSameDayAs: now) } ?? pending.first
    }

    private func heading(showsSchedule: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            MeminaHomeSectionTitle(text: showsSchedule ? Text(memina: "Meetings")
                : Text(memina: LocalizedStringResource("Your next meeting", table: "HomePlaceholders")))
                .accessibilityIdentifier("home-meetings-heading")
            if !entries.isEmpty {
                Button {
                    withAnimation(animation) { expandedDay = !showsSchedule }
                } label: {
                    MeminaHomeSectionAction(title: showsSchedule ? Text(memina: "Show less")
                        : Text(memina: LocalizedStringResource("Schedule", table: "HomePlaceholders")))
                }
                .buttonStyle(T3HomeControlStyle(scalesOnPress: false))
                .frame(height: typeSize.isAccessibilitySize ? nil : MeminaHomeSectionLayout.headerHeight, alignment: .bottom)
                .accessibilityIdentifier("home-meetings-all")
                .layoutPriority(1)
            }
            if showsSchedule || entries.isEmpty {
                allMeetingsLink
                    .frame(height: typeSize.isAccessibilitySize ? nil : MeminaHomeSectionLayout.headerHeight, alignment: .bottom)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, MeminaHomeSectionLayout.layerInset * 3)
    }

    private var allMeetingsLink: some View {
        NavigationLink(value: MeminaHomeSectionRoute.meetings) {
            MeminaHomeSectionAction(title: Text(memina: LocalizedStringResource("All meetings", table: "HomePlaceholders")))
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityIdentifier("home-meetings-view-all")
    }

    private func nextCard(_ entry: MeminaAgendaEntry) -> some View {
        let plan = plan(for: entry)
        let source = meetingPreview(entry)
        let note = shortNote(entry.notes) ?? plan.flatMap { shortNote($0.notes) }
        let quote = source.evidence.flatMap { shortNote($0.quote) }.map { "“\($0)”" }
        let joinURL = entry.joinURL
        let knownPeople = people(for: entry)
        let reminder = joinURL == nil && !entry.allDay && entry.start > now ? MeminaMeetingReminderTarget(entry) : nil
        let day = dayLabel(entry)
        return MeminaNextMeetingCard(title: title(entry), time: time(entry), day: day,
            countdown: day == nil ? countdown(entry) : nil,
            people: knownPeople, participants: participants(entry), place: displayPlace(entry), brief: note ?? quote,
            joinURL: joinURL, source: source.talk == nil ? nil : source,
            reminder: reminder, reminders: reminders, now: now, scope: scope,
            previewSource: previewSource, showSchedule: {
                withAnimation(animation) { expandedDay = true }
            })
    }

    private func meetingPreview(_ entry: MeminaAgendaEntry) -> MeminaMeetingConversationSource {
        let plan = plan(for: entry)
        let source = source(for: plan)
        let notes = entry.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return .init(talk: source.talk, evidence: source.evidence,
                     kind: .meeting(.init(planID: plan?.id, title: title(entry), date: entry.start, allDay: entry.allDay,
                         notes: notes.isEmpty ? plan?.notes ?? "" : notes,
                         participants: participantSummary(participants(entry)), location: displayPlace(entry))),
                     importance: importance(for: entry))
    }

    private func shortNote(_ text: String) -> String? {
        guard let paragraph = text.split(whereSeparator: \.isNewline)
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: { !$0.isEmpty }) else { return nil }
        if paragraph.count <= 160 { return paragraph }
        var sentence: String?
        paragraph.enumerateSubstrings(in: paragraph.startIndex..<paragraph.endIndex, options: .bySentences) { part, _, _, stop in
            if let part, part.count <= 160 { sentence = part.trimmingCharacters(in: .whitespacesAndNewlines) }
            stop = true
        }
        return sentence
    }

    private func meetingCard(_ entry: MeminaAgendaEntry, showsJoin: Bool, onHome: Bool = false) -> some View {
        let day = onHome ? dayLabel(entry) : nil
        let when = [day, time(entry)].compactMap { $0 }.joined(separator: " ")
        let names = participants(entry)
        let place = displayPlace(entry)
        let score = importance(for: entry)
        return HStack(spacing: 0) {
            Button {
                previewSource(meetingPreview(entry))
            } label: {
                MeminaMeetingCardContent(title: title(entry), when: when, score: score,
                    people: people(for: entry), names: names, place: place)
            }
            .buttonStyle(T3HomeControlStyle.sectionCard)
            .accessibilityIdentifier(onHome ? "home-meeting-row" : "meetings-row-\(entry.id)")

            if showsJoin, let url = entry.joinURL {
                Link(destination: url) {
                    T3LoginIcon(name: "arrow-up-right", size: 15)
                        .foregroundStyle(MeminaT3.link)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                .accessibilityLabel(Text(memina: LocalizedStringResource("Join meeting", table: "HomePlaceholders")))
                .accessibilityHint(Text(verbatim: title(entry)))
                .accessibilityIdentifier("home-meeting-row-join")
            }
        }
        .meminaPanel()
    }

    private func plan(for entry: MeminaAgendaEntry) -> ProfilePlan? { entry.planID.flatMap { plans[$0] } }

    private func importance(for entry: MeminaAgendaEntry) -> Int? {
        guard let plan = plan(for: entry), let talkID = plan.sourceTalkID else { return nil }
        return store.importanceIndex(at: now).score(talkID: talkID, resultID: plan.id, scheduledAt: entry.start)?.tenths
    }

    private func source(for plan: ProfilePlan?) -> (talk: ProfileTalk?, evidence: ProfilePlanEvidence?) {
        let evidence = plan?.evidence ?? []
        let talks = store.profileTalks
        let item = evidence.first { item in
            talks.contains { $0.id == item.talkID && $0.transcript.contains { $0.id == item.lineID } }
        } ?? evidence.first { item in talks.contains { $0.id == item.talkID } } ?? evidence.first
        let talkID = item?.talkID ?? plan?.sourceTalkID
        return (talkID.flatMap { id in talks.first { $0.id == id } }, item)
    }

    private func people(for entry: MeminaAgendaEntry) -> [PersonProfile] {
        Array((plan(for: entry)?.personIDs.compactMap { store.person($0) } ?? []).prefix(2))
    }

    private func displayPlace(_ entry: MeminaAgendaEntry) -> String {
        let place = entry.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if let join = entry.joinURL, URL(string: place) == join { return "" }
        return place
    }

    private func participants(_ entry: MeminaAgendaEntry) -> [String] {
        let known = plan(for: entry)?.personIDs.compactMap { store.person($0)?.fullName } ?? []
        var seen = Set<String>()
        return (known + entry.attendeeNames).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private func participantSummary(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        return names.prefix(2).formatted(.list(type: .and).locale(MeminaLanguage.shared.locale))
            + (names.count > 2 ? " +\(names.count - 2)" : "")
    }

    private func title(_ entry: MeminaAgendaEntry) -> String {
        entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(memina: "Meeting") : entry.title
    }

    private func dayLabel(_ entry: MeminaAgendaEntry) -> String? {
        let calendar = Calendar.current
        if entry.start <= now || calendar.isDate(entry.start, inSameDayAs: now) { return nil }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(entry.start, inSameDayAs: tomorrow) { return String(memina: "Tomorrow") }
        return ProfileCopy.date(entry.start, format: "MMM d")
    }

    private func countdown(_ entry: MeminaAgendaEntry) -> String? {
        guard !entry.allDay, entry.start.timeIntervalSince(now) <= 3600 else { return nil }
        let relative = relativeTime(entry).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return relative.prefix(1).uppercased() + relative.dropFirst()
    }

    private func time(_ entry: MeminaAgendaEntry) -> String {
        entry.allDay ? String(memina: LocalizedStringResource("All day", table: "HomePlaceholders")) : ProfileCopy.date(entry.start, format: "HH:mm")
    }

    private func relativeTime(_ entry: MeminaAgendaEntry) -> String {
        if plan(for: entry)?.isDone == true { return String(memina: "Completed") }
        if entry.allDay { return time(entry) }
        if entry.start <= now, let end = entry.end, end > now { return String(memina: "In progress") }
        if Calendar.current.isDate(entry.start, equalTo: now, toGranularity: .minute) {
            return String(memina: LocalizedStringResource("Starting now", table: "HomePlaceholders"))
        }
        let format = RelativeDateTimeFormatter()
        format.locale = MeminaLanguage.shared.locale
        format.unitsStyle = .short
        return format.localizedString(for: entry.start, relativeTo: now)
    }
}

struct MeminaMeetingCardContent: View {
    let title: String
    let when: String
    let score: Int?
    let people: [PersonProfile]
    let names: [String]
    let place: String

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var minimumTitleWidth: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let time = Text(verbatim: when).meminaText(.navigation).monospacedDigit()
            let meter = PlanImportanceMeter(tenths: score, showsUnrated: true)
            if typeSize.isAccessibilitySize {
                MeminaHomeSectionCardTitle(title: title)
                time.fixedSize(horizontal: false, vertical: true)
                meter
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        MeminaHomeCardDisclosure {
                            Text(verbatim: title).meminaText(.planTitle).lineLimit(1)
                        }
                        .frame(minWidth: minimumTitleWidth, idealWidth: minimumTitleWidth,
                               maxWidth: .infinity, alignment: .leading)
                        time.fixedSize()
                        meter
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        MeminaHomeSectionCardTitle(title: title)
                        HStack(spacing: 10) {
                            time.fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            meter
                        }
                    }
                }
            }
            MeminaMeetingMetadata(people: people, names: names, place: place)
                .meminaText(.caption)
        }
        .foregroundStyle(MeminaT3.text)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct MeminaNextMeetingCard: View {
    let title: String
    let time: String
    let day: String?
    let countdown: String?
    let people: [PersonProfile]
    let participants: [String]
    let place: String
    let brief: String?
    let joinURL: URL?
    let source: MeminaMeetingConversationSource?
    let reminder: MeminaMeetingReminderTarget?
    let reminders: MeminaMeetingReminders
    let now: Date
    let scope: MeminaMeetingReminders.Scope
    let previewSource: (MeminaMeetingConversationSource) -> Void
    let showSchedule: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private var hasActions: Bool { joinURL != nil || source != nil || reminder != nil }

    var body: some View {
        MeminaHomeSection {
            content.padding(.horizontal, 8)
        }
        .contentShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer))
        .onTapGesture(perform: activate)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(memina: source == nil ? "Meetings" : "Open conversation"), activate)
        .accessibilityIdentifier("home-next-meeting")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    heading
                    if !participants.isEmpty || !place.isEmpty || day != nil {
                        metadata
                    }
                }
                if let brief {
                    preparation(brief)
                }
            }
            if hasActions {
                MeminaMeetingCardActions(joinURL: joinURL, source: source, place: reminder == nil ? "" : place,
                                         reminder: reminder, reminders: reminders,
                                         now: now, scope: scope, previewSource: previewSource)
                    .id(reminder?.id)
                    .meminaHomeArrival(.label, order: 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, hasActions ? 0 : MeminaHomeSectionLayout.layerInset)
    }

    private func activate() {
        if let source { previewSource(source) } else { showSchedule() }
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            MeminaHomeCardDisclosure {
                Text(verbatim: title)
                    .meminaText(.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let countdown {
                Text(verbatim: countdown)
                    .meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.link)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            }
            Text(verbatim: time)
                .meminaText(.title)
                .monospacedDigit()
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        }
    }

    private var metadata: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if !participants.isEmpty || !place.isEmpty {
                MeminaMeetingMetadata(people: people, names: participants, place: reminder == nil ? place : "")
                    .meminaText(.secondary)
            }
            if let day {
                Text(verbatim: day)
                    .meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .trailing)
    }

    private func preparation(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            MeminaInlineIcon("file-text", beside: .badge)
                .foregroundStyle(T3LoginTheme.link)
                .padding(.top, 2)
                .meminaHomeArrival(.icon, order: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(memina: LocalizedStringResource("To prepare", table: "HomePlaceholders"))
                    .meminaText(.badge)
                    .foregroundStyle(T3LoginTheme.link)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: text)
                    .meminaText(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-meeting-brief")
    }

}

private struct MeminaMeetingMetadata: View {
    let people: [PersonProfile]
    let names: [String]
    let place: String

    @Environment(\.dynamicTypeSize) private var typeSize

    private var shortNames: [String] {
        guard !names.isEmpty else { return [] }
        let first = names.prefix(2).map { String($0.prefix { !$0.isWhitespace }) }
        let count = names.count
        let pair = first.joined(separator: ", ") + (count > 2 ? " +\(count - 2)" : "")
        guard count > 1, let name = first.first else { return [pair] }
        return [pair, "\(name) +\(count - 1)"]
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            MeminaMeetingPeopleLabel(people: people,
                participants: names.isEmpty ? String(memina: "Participants unavailable")
                    : names.formatted(.list(type: .and).locale(MeminaLanguage.shared.locale)),
                shortNames: typeSize.isAccessibilitySize ? nil : shortNames)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !place.isEmpty {
                MeminaMeetingPlace(place: place).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            }
        }
        .frame(minHeight: 18)
        .foregroundStyle(MeminaT3.muted)
    }
}

private struct MeminaMeetingPlace: View {
    let place: String

    var body: some View {
        HStack(spacing: 4) {
            T3LoginIcon(name: "map-pin", size: 14)
            Text(verbatim: place)
        }
    }
}

struct MeminaMeetingPeopleLabel: View {
    let people: [PersonProfile]
    let participants: String
    var shortNames: [String]? = nil

    var body: some View {
        HStack(spacing: 6) {
            if people.isEmpty {
                T3LoginIcon(name: "users", size: 14).accessibilityHidden(true)
            } else {
                HStack(spacing: -3) {
                    ForEach(people) { person in
                        T3HomeAvatar(recipe: person.avatar, photoData: person.photoData, size: 18, radius: 4)
                    }
                }
                .accessibilityHidden(true)
            }
            if let shortNames {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: participants).fixedSize()
                    if let pair = shortNames.first, shortNames.count > 1 {
                        Text(verbatim: pair).fixedSize()
                    }
                    Text(verbatim: shortNames.last ?? participants).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: participants))
            } else {
                Text(verbatim: participants).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct MeminaMeetingCardActions: View {
    let joinURL: URL?
    let source: MeminaMeetingConversationSource?
    let place: String
    let reminder: MeminaMeetingReminderTarget?
    let reminders: MeminaMeetingReminders
    let now: Date
    let scope: MeminaMeetingReminders.Scope
    let previewSource: (MeminaMeetingConversationSource) -> Void
    @State private var reminderFrame = MeminaTalkFrameBox()

    private var selection: MeminaMeetingReminderChoice? {
        reminder.flatMap { reminders.selection(for: $0, now: now, scope: scope) }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 8) {
                    leadingAction.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    trailingContent.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 0) {
                    leadingAction
                    trailingContent.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if !place.isEmpty { sourceAction }
        }
    }

    @ViewBuilder private var trailingContent: some View {
        if place.isEmpty {
            sourceAction
        } else {
            MeminaMeetingPlace(place: place)
                .meminaText(.secondary)
                .foregroundStyle(MeminaT3.muted)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder private var leadingAction: some View {
        if let joinURL {
            joinAction(joinURL)
        } else if let reminder {
            Button {
                reminders.presentation = .init(target: reminder, scope: scope, now: now, frame: reminderFrame.rect)
            } label: {
                HStack(spacing: 6) {
                    T3LoginIcon(name: "bell", size: 14)
                    Text(verbatim: selection?.label ?? String(memina: LocalizedStringResource("Remind me", table: "HomePlaceholders")))
                        .meminaText(.navigation)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
                .foregroundStyle(selection == nil ? T3LoginTheme.muted : T3LoginTheme.link)
                .padding(.bottom, 8)
                .frame(minWidth: 44, minHeight: 44, alignment: .bottomLeading)
                .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(opensPopup: true))
            .disabled(reminders.isUpdating)
            .meminaTrackFrame(reminderFrame)
            .accessibilityIdentifier("home-meeting-remind")
        }
    }

    private func joinAction(_ url: URL) -> some View {
        Link(destination: url) {
            actionLabel(Text(memina: LocalizedStringResource("Join meeting", table: "HomePlaceholders")))
                .foregroundStyle(T3LoginTheme.link)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityIdentifier("home-meeting-join")
    }

    @ViewBuilder private var sourceAction: some View {
        if let source {
            Button {
                previewSource(source)
            } label: {
                actionLabel(Text(memina: "Open conversation"))
                    .foregroundStyle(T3LoginTheme.muted)
                    .multilineTextAlignment(.trailing)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityIdentifier("home-meeting-source")
        }
    }

    private func actionLabel(_ text: Text) -> some View {
        HStack(spacing: 4) {
            text.meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
            T3LoginIcon(name: "arrow-up-right", size: 13)
        }
        .padding(.bottom, 8)
        .frame(minWidth: 44, minHeight: 44, alignment: .bottomLeading)
        .contentShape(.rect)
    }
}
