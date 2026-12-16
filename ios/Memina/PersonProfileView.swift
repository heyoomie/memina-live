import SwiftUI

struct PersonProfileView: View {
    let personID: UUID
    @Bindable var store: PeopleStore
    var backTitle = String(memina: "Back to People")
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var editor: PersonEditorTarget?
    @State private var selectedTalkID: UUID?
    @State private var selectedPlan: MeminaMeetingConversationSource?
    @State private var draftReview = MeminaHomeDraftReview()
    @State private var earlierTalksExpanded = false
    @State private var memory = MeminaPersonMemory()
    @State private var preparedFixture = false
    @State private var headerHeight: CGFloat = 52
    private var person: PersonProfile? { store.person(personID) }
    private let iconTargetSize: CGFloat = 44
    private let avatarSize: CGFloat = 76
    private let likeIconSize: CGFloat = 18
    @ScaledMetric(relativeTo: .caption) private var recencyLineHeight = MeminaTextRole.caption.line

    var body: some View {
        ScrollView {
            if let person {
                let talks = store.talks(for: person)
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        identity(person, last: talks.first?.startedAt ?? person.lastConversationAt)
                            .padding(.vertical, 12)
                        PersonProfilePlans(personID: person.id, talks: talks, store: store, selectedDraft: $selectedPlan)
                        PersonProfileAbout(person: person, talks: talks, memory: memory)
                    }
                    latestTalk(talks.first, of: person)
                    earlierTalks(talks.dropFirst())
                }
                .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
                .padding(.top, 8)
                .padding(.bottom, 24)
            } else {
                MeminaEmptyCard(title: Text(memina: "Profile unavailable"))
                    .padding(16)
            }
        }
        .contentMargins(.top, headerHeight, for: .scrollContent)
        .scrollEdgeEffectHidden(for: .top)
        .accessibilityIdentifier("person-profile")
        .modifier(MeminaPlanReviewHost(store: store, review: draftReview, preview: $selectedPlan))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if person != nil, store === session.people {
                MeminaQuestionBar(personID: personID)
                    .padding(.horizontal, MeminaHomeSectionLayout.pageInset)
                    .padding(.vertical, 8)
            }
        }
        .meminaScrollHeaderFade(height: headerHeight)
        .overlay(alignment: .top) {
            toolbar
                .background {
                    Color.clear.contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                .accessibilityElement(children: .contain)
                .accessibilitySortPriority(1)
        }
        .navigationDestination(item: $selectedTalkID) { id in
            MeminaTalkDetailView(talkID: id, store: store, opensTranscript: true,
                                 backAccessibilityLabel: String(memina: "Back to person"))
        }
        .foregroundStyle(MeminaT3.text)
        .background(MeminaT3.background.ignoresSafeArea())
        .preference(key: BandDockHiddenPreference.self, value: true)
        .buttonStyle(MeminaSoftPressStyle())
        .toolbar(.hidden, for: .navigationBar)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
        .bandSheet(item: $editor, onDismiss: { store.activateEditUndo() }) { PersonEditorView(target: $0, store: store) }
        .bandNotice(String(memina: "Could not update person"), message: Binding(get: { editor == nil ? store.errorMessage : nil }, set: { store.errorMessage = $0 }))
        .task(id: memoryScope) {
            #if DEBUG
            if !preparedFixture, let person {
                preparedFixture = true
                PersonProfileFixtures.apply(person: person, store: store, session: session)
            }
            #endif
            guard person != nil, store === session.people else { return }
            await memory.connect(person: personID, pairing: session.serverPairing,
                                 demo: session.demoEnabled, observesChanges: false)
        }
        .onChange(of: store.visiblePeople.map(\.id)) { _, ids in if !ids.contains(personID) { dismiss() } }
    }

    private var memoryScope: String {
        "\(personID)-\(session.demoEnabled)-\(session.serverPairing.baseURLText)-\(session.serverPairing.token)"
    }

    // "Back to talk" reads as "Talk" beside the chevron, matching "People".
    // Callers pass the label in the app language, so a known place is found by its whole phrase.
    private var backDestination: String {
        let known: [(back: LocalizedStringResource, place: LocalizedStringResource)] =
            [("Back to People", "People"), ("Back to talk", "Talk"), ("Back to assistant", "Assistant")]
        if let match = known.first(where: { backTitle == String(memina: $0.back) }) { return String(memina: match.place) }
        let place = backTitle.hasPrefix("Back to ") ? String(backTitle.dropFirst(8)) : backTitle
        return place.prefix(1).uppercased() + place.dropFirst()
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    T3LoginIcon(name: "chevron-left", size: 16)
                        .accessibilityHidden(true)
                    Text(verbatim: backDestination)
                        .meminaText(.label)
                }.frame(minHeight: 44).padding(.horizontal, 8).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityLabel(backTitle)
            .accessibilityIdentifier("profile-back")
            Spacer(minLength: 8)
        }.padding(.horizontal, 12).padding(.vertical, 4)
    }

    private func likeButton(_ person: PersonProfile) -> some View {
        Button {
            withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .easeInOut(duration: 0.3)) {
                _ = store.setFavorite(person.id, to: !person.isFavorite)
            }
        } label: {
            MeminaFavoriteGlyph(isOn: person.isFavorite, size: likeIconSize)
                .foregroundStyle(MeminaLikeStyle.color)
                .frame(width: iconTargetSize, height: iconTargetSize)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel(person.isFavorite ? "Remove like" : "Like person")
        .accessibilityValue(person.isFavorite ? "Liked" : "Not liked")
        .accessibilityIdentifier("profile-like")
    }

    private func editButton(_ person: PersonProfile) -> some View {
        Button { editor = .person(person) } label: {
            T3LoginIcon(name: "pencil", size: 17)
                .frame(width: iconTargetSize, height: iconTargetSize)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityLabel("Edit person")
        .accessibilityIdentifier("profile-edit")
    }

    private func detailsLink(_ person: PersonProfile) -> some View {
        NavigationLink {
            MeminaPersonMemoryPage(person: person, store: store)
        } label: {
            HStack(spacing: 5) {
                MeminaInlineIcon("book-marked", beside: .badge)
                Text(memina: "Details")
                    .meminaText(.badge)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 2 * iconTargetSize, minHeight: iconTargetSize)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle.disclosure)
        .accessibilityIdentifier("person-details")
        .accessibilityLabel("Details")
    }

    private func latestTalk(_ talk: ProfileTalk?, of person: PersonProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MeminaHomeSectionTitle(text: Text(memina: "Latest talk"))
                .accessibilityIdentifier("profile-latest-heading")
                .padding(.horizontal, 4)
            if let talk {
                talkCard(talk, plans: store.activeProfilePlans)
            } else {
                MeminaHomeEmptyState(title: Text(memina: "Talks with \(person.firstName) will appear here"),
                                     followedBySection: false)
                    .accessibilityIdentifier("profile-recent-empty")
            }
        }
    }

    @ViewBuilder private func earlierTalks(_ talks: ArraySlice<ProfileTalk>) -> some View {
        if !talks.isEmpty {
            let title = String(memina: "Earlier talks")
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : T3HomeMotion.transition) { earlierTalksExpanded.toggle() }
                } label: {
                    MeminaLibraryGroupHeading(title: Text(verbatim: title), count: talks.count, expanded: earlierTalksExpanded)
                }
                .buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityLabel(Text(verbatim: "\(title), \(talks.count.formatted())"))
                .accessibilityValue(Text(memina: earlierTalksExpanded ? "Expanded" : "Collapsed"))
                .accessibilityIdentifier("profile-earlier-talks-heading")

                if earlierTalksExpanded {
                    let plansByTalk = Dictionary(grouping: store.activeProfilePlans, by: \.sourceTalkID)
                    LazyVStack(spacing: 6) {
                        MeminaPagedRows(talks, pageSize: 8, identifier: "profile-earlier-talks-more") { talk in
                            talkCard(talk, plans: plansByTalk[talk.id] ?? [], showsDate: true)
                        }
                    }
                    .transition(.opacity)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-earlier-talks")
        }
    }

    private func talkCard(_ talk: ProfileTalk, plans: [ProfilePlan], showsDate: Bool = false) -> some View {
        MeminaTalkCard(talk: talk, people: store.people, plans: plans, open: { selectedTalkID = talk.id },
                       unviewed: !store.viewedTalkIDs.contains(talk.id) && MeminaTalkOverviewContent.hasReadySummary(talk),
                       showsDate: showsDate)
            .meminaPanel(radius: MeminaMobileCorners.largeContainer, fill: MeminaT3.control)
    }

    @ViewBuilder private func identity(_ person: PersonProfile, last: Date?) -> some View {
        let relationship = person.relationship.trimmingCharacters(in: .whitespacesAndNewlines)
        let roleAndCompany = [person.details.role, person.details.company].filter { !$0.isEmpty }
        let work = roleAndCompany.count == 2 ? [roleAndCompany[0], String(memina: "at"), roleAndCompany[1]].joined(separator: " ") : roleAndCompany.joined()
        let context = relationship.isEmpty ? work : relationship
        let rows = identityRows(person, context: context, last: last)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                avatar(person, size: avatarSize)
                rows
            }
            .padding(.horizontal, 12)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    avatar(person, size: avatarSize)
                    rows
                }
                .padding(.horizontal, 12)
                // Give longer names and localized actions the remaining horizontal space.
                HStack(alignment: .top, spacing: 12) {
                    avatar(person, size: avatarSize)
                    rows
                }
                .padding(.horizontal, 4)
            }
        }
    }

    private func avatar(_ person: PersonProfile, size: CGFloat) -> some View {
        PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: size)
            .overlay(alignment: .bottomTrailing) {
                if let language = person.languages.first {
                    LanguageIcon(language: language, size: 20, showsFullFlag: true)
                        .padding(3)
                        .background(MeminaT3.surface, in: .rect(cornerRadius: 8))
                        .padding(4)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Person photo")
            .accessibilityValue(person.languages.first.map { String(memina: "Primary conversation language: \($0.title)") } ?? "")
            .accessibilityIdentifier("profile-avatar")
            .padding(.top, typeSize.isAccessibilitySize ? 0 : (iconTargetSize - likeIconSize) / 2)
    }

    @ViewBuilder private func identityRows(_ person: PersonProfile, context: String, last: Date?) -> some View {
        let name = Text(verbatim: person.fullName)
            .meminaText(.screenTitle).meminaBalancedLines()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("profile-name")
        let actions = HStack(spacing: 0) { likeButton(person); editButton(person) }
        let recency = HStack(spacing: 5) {
            MeminaInlineIcon("clock", beside: .caption)
            Text(verbatim: last.map { String(memina: "Last talked \(PersonMetricFormat.recency($0, now: .now).lowercased())") }
                ?? String(memina: "No conversations yet"))
                .meminaText(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile-recency")
        }.foregroundStyle(MeminaT3.muted)
        let details = detailsLink(person)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                name
                actions.frame(maxWidth: .infinity, alignment: .trailing)
                connection(person, context: context)
                recency
                details.frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            // Match the visible edges to the avatar. The middle button and the
            // outer controls occupy different columns, so their targets stay separate.
            let centerDistance = avatarSize - (likeIconSize + recencyLineHeight) / 2
            let rowSpacing = centerDistance / 2 - iconTargetSize
            Grid(alignment: .leading, horizontalSpacing: 4, verticalSpacing: rowSpacing) {
                GridRow(alignment: .top) {
                    // Center Sora’s visible capitals with the heart and the top of the avatar.
                    name.padding(.top, 2)
                        .frame(minHeight: iconTargetSize, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    actions.gridColumnAlignment(.trailing)
                }
                GridRow {
                    connection(person, context: context)
                        .frame(minHeight: iconTargetSize)
                }
                GridRow {
                    recency
                    details
                }
            }
        }
    }

    @ViewBuilder private func connection(_ person: PersonProfile, context: String) -> some View {
        if context.isEmpty {
            Button { editor = .person(person) } label: {
                HStack(spacing: 6) {
                    T3LoginIcon(name: "plus", size: 14).accessibilityHidden(true)
                    Text(memina: "Add a connection")
                        .meminaText(.navigation)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(MeminaT3.link)
                .padding(.vertical, 10)
                .frame(minHeight: iconTargetSize)
                .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityIdentifier("profile-add-connection")
        } else {
            Text(verbatim: context)
                .meminaText(.secondary)
                .foregroundStyle(MeminaT3.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 13)
                .accessibilityIdentifier("profile-context")
        }
    }
}
