import SwiftUI

struct ProfilePlanDetailView: View {
    @Environment(AppSession.self) private var session
    @Bindable var store: PeopleStore
    let planID: UUID
    @BandDismiss private var dismiss
    @State private var source: TalkRoute?
    private var plan: ProfilePlan? { store.activeProfilePlans.first { $0.id == planID } }

    var body: some View {
        Group {
            if let plan, plan.kind == .task {
                MeminaMeetingConversationSheet(source: .forTask(plan, in: store), store: store,
                    owner: session.account.profile)
            } else {
                planPage
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
    }

    private var planPage: some View {
        VStack(spacing: 0) {
            MeminaPersonEditorHeader(title: plan?.kind.title ?? String(memina: "Agreement"), closeLabel: String(memina: "Close agreement")) { dismiss() }
            ScrollView {
                if let plan {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 12) {
                            TimelineView(.everyMinute) { tick in
                                let score = store.importanceIndex(at: tick.date).score(talkID: plan.sourceTalkID, resultID: plan.id, scheduledAt: plan.date)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(plan.title).meminaText(.title).foregroundStyle(MeminaPieceTheme.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    PlanImportanceValue(tenths: score?.tenths ?? plan.ratedTaskImportanceTenths)
                                }
                            }
                            if plan.dismissedAt != nil || plan.isDone || !plan.isConfirmed {
                                Text(plan.dismissedAt != nil ? "Dismissed" : plan.isDone ? "Completed" : "Suggested from a conversation")
                                    .meminaText(.secondary).foregroundStyle(Palette.muted)
                            }
                        }
                        VStack(alignment: .leading, spacing: 22) {
                            detail(String(memina: "With"), value: plan.personIDs.isEmpty ? String(memina: "Not identified") : plan.personIDs.map { store.person($0)?.fullName ?? String(memina: "Unknown person") }.joined(separator: ", "), icon: "users")
                            detail(plan.kind == .meeting ? String(memina: "When") : String(memina: "Due"),
                                   value: plan.date.map { dueDate($0, dateOnly: plan.taskDueDateOnly == true) }
                                       ?? String(memina: "Not agreed, plan date"), icon: "calendar-event")
                            if plan.date != nil, plan.taskDueDateOnly != true {
                                Text("Times shown in \(Self.timeZoneName())").meminaText(.caption).foregroundStyle(Palette.muted)
                            }
                            if !plan.location.isEmpty { detail(String(memina: "Where"), value: plan.location, icon: "pin") }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if !plan.notes.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Details").meminaText(.section)
                                Text(plan.notes).meminaText(.body).foregroundStyle(Palette.ink).textSelection(.enabled)
                            }
                        }
                        if MeminaCalendarConnection.eligible(plan), session.calendarPlans.contains(where: { $0.id == plan.id }) {
                            if session.calendars.connected, session.calendars.destinationName != nil {
                                Button(session.calendars.contains(plan.id) ? "Added to Calendar" : "Add to Calendar") { session.calendars.export(plan) }
                                    .buttonStyle(MDSActionStyle(role: .secondary))
                                    .disabled(session.calendars.contains(plan.id))
                                if let error = session.calendars.error { Text(error).meminaText(.caption).foregroundStyle(Palette.destructive) }
                            } else {
                                NavigationLink("Connect a calendar") { MeminaConnectionsPage() }
                                    .buttonStyle(MDSActionStyle(role: .text))
                            }
                        }
                        sourceSection(for: plan)
                        if let error = store.errorMessage {
                            Text(Copy.clean(error)).meminaText(.secondary).foregroundStyle(Palette.destructive)
                        }
                        reviewActions
                    }.padding(20)
                }
            }
        }
        .background(Palette.background)
        // A source opens the shared talk screen at its quoted line; there is no plan editor (decision of 14 Oct).
        .navigationDestination(item: $source) { talk in
            MeminaTalkDetailView(talkID: talk.id, store: store, opensTranscript: true,
                                 initialSourceLine: talk.lineID, backAccessibilityLabel: String(memina: "Back to plan"))
        }
    }

    /// A readable zone name such as "Moscow Standard Time" instead of the raw identifier.
    static func timeZoneName(_ zone: TimeZone = .current, locale: Locale = MeminaLanguage.shared.locale) -> String {
        zone.localizedName(for: .generic, locale: locale) ?? zone.localizedName(for: .standard, locale: locale) ?? zone.identifier
    }
    private func dueDate(_ date: Date, dateOnly: Bool) -> String {
        let day = ProfileCopy.date(date, format: "EEEE, MMM d, yyyy")
        return dateOnly ? day : String(memina: "\(day) at \(ProfileCopy.date(date, format: "HH:mm"))")
    }

    @ViewBuilder private var reviewActions: some View {
        if let plan, !plan.isDone, !plan.isConfirmed, plan.dismissedAt == nil {
                VStack(spacing: 10) {
                    Text("Save this suggestion in Memina").meminaText(.caption).foregroundStyle(Palette.muted)
                    Button {
                        if store.reviewPlan(plan.id, confirmed: true) { dismiss() }
                    } label: {
                        Text("Confirm plan")
                    }.buttonStyle(MDSActionStyle(role: .primary, expands: true)).accessibilityIdentifier("home-confirm-plan")
                    Button("Dismiss suggestion") {
                        if store.reviewPlan(plan.id, confirmed: false) { dismiss() }
                    }.buttonStyle(MDSActionStyle(role: .quiet)).accessibilityIdentifier("home-dismiss-plan")
                }
        } else if let plan, plan.isConfirmed, plan.dismissedAt == nil {
            Button {
                if store.setPlanCompleted(plan.id, completed: !plan.isDone) { dismiss() }
            } label: {
                Text(plan.isDone ? "Reopen" : "Mark as done")
                    .fixedSize(horizontal: false, vertical: true)
            }.buttonStyle(MDSActionStyle(role: .primary, expands: true))
                .accessibilityIdentifier("inbox-complete-plan")

        }
    }
    private func detail(_ title: String, value: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MeminaPieceIcon(icon, size: 20).foregroundStyle(MeminaPieceTheme.muted).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).meminaText(.caption).foregroundStyle(Palette.muted)
                Text(value).meminaText(.label).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private func sourceSection(for plan: ProfilePlan) -> some View {
        if let evidence = plan.evidence, !evidence.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(evidence.count == 1 ? "Source" : "Sources").meminaText(.section)
                LazyVStack(spacing: 0) {
                    MeminaPagedRows(evidence.indices, id: \.self) { index in
                        let item = evidence[index]
                        let talk = store.profileTalks.first { $0.id == item.talkID }
                        if index > 0 {
                            Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 20)
                        }
                        if let talk {
                            Button { source = TalkRoute(id: talk.id, lineID: item.lineID) } label: {
                                evidenceContent(item, talk: talk)
                            }
                            .buttonStyle(PeoplePressStyle())
                            .accessibilityIdentifier("profile-plan-source-\(index)")
                        } else {
                            evidenceContent(item, talk: nil)
                        }
                    }
                }
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous))
            }
            if let originalID = plan.sourceTalkID,
               !evidence.contains(where: { $0.talkID == originalID }) {
                legacySourceSection(originalID)
            }
        } else if let id = plan.sourceTalkID {
            legacySourceSection(id)
        }
    }

    @ViewBuilder private func legacySourceSection(_ id: UUID) -> some View {
        if let talk = store.profileTalks.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Conversation").meminaText(.section)
                Button { source = TalkRoute(id: talk.id) } label: {
                    HStack(spacing: 14) {
                        MeminaPieceIcon("waveform", size: 20).foregroundStyle(MeminaPieceTheme.muted)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(talk.title).meminaText(.label).foregroundStyle(Palette.ink)
                            Text(ProfileCopy.date(talk.startedAt)).meminaText(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 0)
                        MeminaPieceIcon("arrow-up-right", size: 16).foregroundStyle(MeminaPieceTheme.muted)
                    }.padding(14).background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous))
                }.buttonStyle(PeoplePressStyle()).accessibilityIdentifier("profile-plan-source")
            }
        } else {
            Text("Source conversation unavailable").meminaText(.secondary).foregroundStyle(Palette.muted)
        }
    }

    private func evidenceContent(_ item: ProfilePlanEvidence, talk: ProfileTalk?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                MeminaPieceIcon("waveform", size: 20).foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
                Text(talk?.title ?? String(memina: "Conversation unavailable"))
                    .meminaText(.label).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if talk != nil {
                    MeminaPieceIcon("arrow-up-right", size: 16).foregroundStyle(MeminaPieceTheme.muted)
                        .accessibilityHidden(true)
                }
            }
            Text(item.quote).meminaText(.body).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
