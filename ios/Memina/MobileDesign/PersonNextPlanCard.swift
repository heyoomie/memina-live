import SwiftUI

struct PersonNextPlanCard<Destination: View>: View {
    let plan: ProfilePlan
    let participants: [PersonProfile]
    let requester: PersonProfile?
    let owner: AccountProfile?
    let summary: String?
    let importance: Int?
    let now: Date
    @ViewBuilder let destination: () -> Destination
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.locale) private var locale

    var body: some View {
        let radius = MeminaMobileCorners.largeContainer
        let joinURL = joinURL
        let schedule = schedule
        VStack(spacing: 0) {
            NavigationLink(destination: destination) {
                content(footer: joinURL == nil ? schedule : nil)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: spokenContext(schedule: schedule)))
            .accessibilityIdentifier("profile-next-plan")

            if let joinURL {
                onlineFooter(url: joinURL, schedule: schedule)
            }
        }
        .foregroundStyle(MeminaT3.text)
        .background {
            MeminaSquircle(cornerRadius: MeminaMobileCorners.cardFace)
                .fill(T3LoginTheme.surface)
                .padding(MeminaMobileCorners.cardInset)
                .allowsHitTesting(false)
        }
        .meminaPanel(radius: radius, fill: MeminaT3.control)
    }

    private var joinURL: URL? {
        guard plan.kind == .meeting else { return nil }
        return MeminaAgendaEntry.meetingJoinURL(location: plan.location)
    }

    private var title: String {
        plan.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? plan.kind.title : plan.title
    }

    private var peopleTitle: String {
        if plan.kind == .task {
            if let requester {
                return String(memina: LocalizedStringResource("Asked by \(requester.fullName)", table: "HomeTasks"))
            }
            if owner != nil { return String(memina: "You") }
            return String(memina: LocalizedStringResource("Requester unknown", table: "HomeTasks"))
        }
        return participants.isEmpty ? String(memina: "Participants unavailable")
            : participants.map(\.fullName).formatted(.list(type: .and).locale(locale))
    }

    private func spokenContext(schedule: String) -> String {
        var context = [plan.kind.title, peopleTitle]
        if let summary { context.append(summary) }
        context.append(schedule)
        if let importance {
            let number = PlanImportanceValue.formatted(importance, locale: locale)
            context.append(String(memina: LocalizedStringResource("Importance \(number) out of 10", table: "HomeTasks")))
        }
        return context.joined(separator: ", ")
    }

    private func content(footer: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            VStack(alignment: .leading, spacing: 9) {
                Text(verbatim: title)
                    .meminaText(.title).meminaBalancedLines()
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .truncationMode(.tail)
                    .accessibilityHidden(true)
                if footer == nil { peopleLine }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let summary {
                MeminaTalkCardSummary(summary: summary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                    .padding(.top, 4)
            }
            if let footer {
                peopleAndSchedule(footer)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    private var header: some View {
        let kind = HStack(spacing: 7) {
            MeminaTalkResultIcon(kind: plan.kind == .meeting ? .meeting : .task)
                .accessibilityHidden(true)
            Text(verbatim: plan.kind.title)
                .meminaText(.counter)
        }
        .foregroundStyle(MeminaT3.muted)
        let meter = PlanImportanceMeter(tenths: importance, showsLabel: true)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                kind.fixedSize()
                Spacer(minLength: 0)
                meter
            }
            VStack(alignment: .leading, spacing: 8) {
                kind
                if let importance {
                    ViewThatFits(in: .horizontal) {
                        meter
                        VStack(alignment: .leading, spacing: 4) {
                            Text(memina: LocalizedStringResource("Importance", table: "HomeTasks"))
                                .meminaText(.caption)
                                .foregroundStyle(MeminaT3.muted)
                            PlanImportanceMeter(tenths: importance)
                        }
                    }
                }
            }
        }
    }

    private var peopleLine: some View {
        Group {
            if plan.kind == .meeting {
                MeminaMeetingPeopleLabel(people: Array(participants.prefix(2)), participants: peopleTitle)
            } else {
                HStack(spacing: 6) {
                    if let requester {
                        PersonAvatar(recipe: requester.avatar, photoData: requester.photoData, size: 18)
                    } else if let owner {
                        PersonAvatar(recipe: owner.avatar, photoData: owner.photoData, size: 18)
                    } else {
                        MeminaInlineIcon("user-round")
                    }
                    Text(verbatim: peopleTitle).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .meminaText(.counter)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        .foregroundStyle(MeminaT3.muted)
        .accessibilityHidden(true)
    }

    private func peopleAndSchedule(_ schedule: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                peopleLine.fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                scheduleLabel(schedule).fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                peopleLine
                scheduleLabel(schedule)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func scheduleLabel(_ schedule: String) -> some View {
        HStack(spacing: 5) {
            MeminaInlineIcon("clock")
            Text(verbatim: schedule)
                .meminaText(.counter)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(deadline?.color ?? MeminaT3.muted)
        .accessibilityHidden(true)
    }

    private var deadline: MeminaTaskDeadline? {
        plan.kind == .task ? MeminaTaskDeadline(plan, now: now, calendar: calendar) : nil
    }

    private func onlineFooter(url: URL, schedule: String) -> some View {
        let join = Link(destination: url) {
            HStack(spacing: 6) {
                Text(memina: LocalizedStringResource("Join meeting", table: "HomePlaceholders"))
                    .meminaText(.button)
                T3LoginIcon(name: "arrow-up-right", size: 16).accessibilityHidden(true)
            }
            .foregroundStyle(MeminaT3.link)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityIdentifier("profile-next-join")

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                join.fixedSize()
                Spacer(minLength: 0)
                scheduleLabel(schedule).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                join
                scheduleLabel(schedule)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, 8)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(MeminaT3.border).frame(height: 1 / displayScale)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
    }

    private var schedule: String {
        if let deadline { return deadline.text }
        guard let date = plan.date else { return String(memina: "Meeting time not set") }
        let time = ProfileCopy.date(date, format: "HH:mm")
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        let day = ProfileCopy.date(date, format: isThisYear ? "MMM d" : "MMM d, yyyy")
        let start = String(memina: "At \(time)")
        return isToday ? start : "\(start) · \(day)"
    }
}
