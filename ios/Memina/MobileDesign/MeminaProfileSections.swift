import SwiftUI

struct MeminaProfileSections: View {
    let people: PeopleStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stats = MeminaPersonalStats(talks: people.profileTalks, people: people.visiblePeople,
                                        plans: people.profilePlans)
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 14) {
                memoryLink
                conversationStats(stats)
            }
            #if DEBUG
            let options = MeminaLaunchOptions.current
            if options.contains(.milestonesFixture) || options.contains(.milestoneGalleryFixture) || options.contains(.openMilestone) {
                MeminaMilestoneGallery(people: people)
            } else {
                MeminaMilestonesView(people: people)
            }
            #else
            MeminaMilestonesView(people: people)
            #endif
        }
    }

    private var memoryLink: some View {
        let title = String(memina: LocalizedStringResource("Mi’s memory and personalization", table: "MiProfile"))
        let parent = String(memina: "Your profile")
        return NavigationLink {
            MeminaMorePage(title: title, identifier: "mi-memory",
                           backLabel: String(memina: "Back to \(parent)"), titleRole: .section) {
                Spacer(minLength: 0)
            }
        } label: {
            HStack(spacing: 0) {
                T3LoginIcon(name: "brain", size: 22).accessibilityHidden(true)
                Text(verbatim: title).meminaText(.label)
                    .lineLimit(typeSize >= .xxLarge ? 2 : 1)
                    .allowsTightening(true).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 12).padding(.trailing, 6)
                MeminaNavigationArrow.forward.frame(width: 32, height: 32)
            }
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityIdentifier("profile-mi-memory")
    }

    private func conversationStats(_ stats: MeminaPersonalStats) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your conversations").meminaProfileSectionHeading()
            VStack(spacing: 0) {
                relationship("Talks recorded", value: stats.talkCount.formatted())
                    .accessibilityIdentifier("profile-talks-recorded")
                separator
                relationship("Time recorded", value: MeminaPersonalStats.duration(stats.recordedSeconds))
                    .accessibilityIdentifier("profile-time-recorded")
                separator
                relationship("Saved from talks", value: savedOutcomes(stats))
                    .accessibilityIdentifier("profile-saved-from-talks")
                separator
                relationship("Most frequent", value: stats.mostFrequent?.person.fullName ?? String(memina: "Not enough data"))
                    .accessibilityIdentifier("profile-frequent-person")
                separator
                relationship("Longest talk", value: stats.longest.map { MeminaPersonalStats.duration($0.seconds) }
                             ?? String(memina: "No talks yet"))
                    .accessibilityIdentifier("profile-longest-talk")
            }
        }
    }

    private func savedOutcomes(_ stats: MeminaPersonalStats) -> String {
        let tasks = String(memina: "\(stats.savedTaskCount) tasks")
        let meetings = String(memina: "\(stats.savedMeetingCount) meetings")
        return String(memina: "\(tasks), \(meetings)")
    }

    private var separator: some View {
        Rectangle().fill(T3LoginTheme.border).frame(height: 1).accessibilityHidden(true)
    }

    private func relationship(_ title: LocalizedStringResource, value: String) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 0))
        return layout {
            Text(memina: title).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 36) }
            Text(value).meminaText(.navigation)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func meminaProfileSectionHeading() -> some View {
        meminaText(.section)
            .foregroundStyle(T3LoginTheme.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}
