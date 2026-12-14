import SwiftUI

/// Participant dots open this anchored picker directly, without pushing a page.
struct MeminaTalkParticipantMenu: View {
    let talkID: UUID
    let selection: MeminaTalkParticipantSelection
    @Bindable var store: PeopleStore
    let anchor: CGRect
    let stage: CGSize
    let close: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduceMotion: Bool { appReduced }
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 44
    /// Search, scope line and Save grow with text too, so their share of the height scales.
    @ScaledMetric(relativeTo: .subheadline) private var chrome: CGFloat = 156
    @State private var suggestions: [MeminaTalkParticipantSuggestion]
    @State private var offersRestore: Bool
    @State private var revealed = false
    @State private var closingStage: CGSize?

    init(talkID: UUID, selection: MeminaTalkParticipantSelection, store: PeopleStore,
         anchor: CGRect, stage: CGSize, close: @escaping () -> Void) {
        self.talkID = talkID; self.selection = selection; self.store = store
        self.anchor = anchor; self.stage = stage; self.close = close
        let candidates = store.visiblePeople.filter { !store.deletingPersonIDs.contains($0.id) }
        let suggested = store.profileTalks.first { $0.id == talkID }.map {
            MeminaTalkParticipantSuggestion.ranked(selection: selection, talk: $0, people: candidates, history: store.profileTalks)
        } ?? []
        _suggestions = State(initialValue: suggested)
        _offersRestore = State(initialValue: store.hasTalkParticipantCorrection(talkID: talkID, lineIDs: selection.lineIDs))
    }

    private var layoutStage: CGSize { closingStage ?? stage }
    private var width: CGFloat { min(360, max(44, layoutStage.width - 32)) }
    private var height: CGFloat {
        let natural = chrome + CGFloat(min(6, store.visiblePeople.count + 1)) * (rowHeight + 4)
            + (suggestions.isEmpty ? 28 : 56)
            + (offersRestore ? rowHeight + 8 : 0)
        return min(natural, max(100, layoutStage.height - 24))
    }
    private var left: CGFloat { max(16, min(layoutStage.width - width - 16, anchor.maxX - width)) }
    private var top: CGFloat { max(12, min(anchor.maxY + 6, layoutStage.height - height - 12)) }
    private var revealOrigin: UnitPoint {
        UnitPoint(x: min(1, max(0, (anchor.midX - left) / width)),
                  y: min(1, max(0, (anchor.midY - top) / height)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: dismiss) { Color.black.opacity(revealed ? 0.16 : 0).contentShape(.rect) }
                .buttonStyle(.plain).ignoresSafeArea()
                .accessibilityLabel("Close participant actions")
                .accessibilityIdentifier("talk-participant-menu-dismiss")
            MeminaTalkParticipantPicker(talkID: talkID, selection: selection, store: store,
                                        suggestions: suggestions, offersRestore: offersRestore, close: dismiss)
                .frame(width: width, height: height)
                .meminaPanel(radius: MeminaMobileCorners.largeContainer)
                .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.largeContainer))
                .scaleEffect(revealed || reduceMotion ? 1 : 0.98, anchor: revealOrigin)
                .opacity(revealed ? 1 : 0)
                .offset(x: left, y: top)
                .animation(reduceMotion ? nil : T3LoginTheme.transition, value: layoutStage.height)
                .allowsHitTesting(revealed && closingStage == nil)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
        .task {
            await Task.yield()
            guard !Task.isCancelled, closingStage == nil else { return }
            withAnimation(reduceMotion ? nil : T3LoginTheme.transition) {
                revealed = true
            }
        }
    }

    private func dismiss() {
        guard closingStage == nil else { return }
        closingStage = stage
        withAnimation(reduceMotion ? nil : T3LoginTheme.transition, completionCriteria: .logicallyComplete) {
            revealed = false
        } completion: {
            close()
        }
    }
}

struct MeminaTalkParticipantPicker: View {
    let talkID: UUID
    let selection: MeminaTalkParticipantSelection
    @Bindable var store: PeopleStore
    let suggestions: [MeminaTalkParticipantSuggestion]
    let offersRestore: Bool
    let close: () -> Void
    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    private var reduceMotion: Bool { appReduced }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var selectedID: String
    @State private var page = MeminaPageWindow(size: 20)
    @State private var error: String?
    @FocusState private var searchFocused: Bool
    @AccessibilityFocusState private var searchAnnounced: Bool
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 24

    init(talkID: UUID, selection: MeminaTalkParticipantSelection, store: PeopleStore,
         suggestions: [MeminaTalkParticipantSuggestion], offersRestore: Bool, close: @escaping () -> Void) {
        self.talkID = talkID; self.selection = selection; self.store = store
        self.suggestions = suggestions; self.offersRestore = offersRestore; self.close = close
        _selectedID = State(initialValue: selection.id)
    }

    private var people: [PersonProfile] {
        store.visiblePeople.filter { !store.deletingPersonIDs.contains($0.id) }
            .sorted { $0.fullName.localizedStandardCompare($1.fullName) == .orderedAscending }
    }
    private var suggested: [PersonProfile] {
        suggestions.compactMap { suggestion in people.first { $0.id == suggestion.id } }
            .filter { MeminaTalkParticipantSearch.matches($0.fullName, query: query) }
    }
    private var others: [PersonProfile] {
        let suggestedIDs = Set(suggested.map(\.id))
        return people.filter { !suggestedIDs.contains($0.id) && MeminaTalkParticipantSearch.matches($0.fullName, query: query) }
    }
    private var showsOwner: Bool { MeminaTalkParticipantSearch.matches(String(memina: "You") + " " + session.account.profile.fullName, query: query) }
    private var canSave: Bool {
        selectedID != selection.id && !selection.lineIDs.isEmpty
            && (selectedID == "owner" || people.contains { $0.id.uuidString == selectedID })
    }
    private var filterMotion: Animation? { reduceMotion ? nil : T3LoginTheme.transition }
    private var selectionMotion: Animation? { reduceMotion ? nil : T3HomeMotion.transition }
    private var scope: String {
        let count = selection.lineIDs.count
        return String(memina: "Changes \(count) passages in this talk")
    }
    private var rowTransition: AnyTransition { reduceMotion ? .identity : .opacity }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                search
                Button(action: close) {
                    T3LoginIcon(name: "x", size: 16).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(visualHeight: 36))
                .accessibilityLabel("Close person picker")
                .accessibilityIdentifier("participant-picker-close")
            }.padding(.leading, 12).padding(.trailing, 4).padding(.top, 12).padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if !suggested.isEmpty {
                            section("Suggested match", identifier: "participant-suggested-heading")
                            ForEach(suggested) { person in
                                personRow(id: person.id.uuidString, name: person.fullName, avatar: person.avatar,
                                          photo: person.photoData, reason: suggestions.first { $0.id == person.id }?.reason)
                                    .transition(rowTransition)
                            }
                        }
                        if showsOwner || !others.isEmpty {
                            section("All people", identifier: "participant-all-heading")
                                .padding(.top, suggested.isEmpty ? 0 : 8)
                            if showsOwner {
                                personRow(id: "owner", name: String(memina: "You"), avatar: session.account.profile.avatar,
                                          photo: session.account.profile.photoData).transition(rowTransition)
                            }
                            ForEach(Array(others.prefix(page.limit).enumerated()), id: \.element.id) { index, person in
                                personRow(id: person.id.uuidString, name: person.fullName, avatar: person.avatar,
                                          photo: person.photoData).transition(rowTransition)
                                    .meminaGlyphArrival(page.arrivalOrder(index))
                            }
                            MeminaPageFooter(page: page, total: others.count, identifier: "participant-picker-more", t3: true)
                        }
                        if !showsOwner && others.isEmpty && suggested.isEmpty {
                            MeminaEmptyLookup(title: Text(memina: "No people found"), query: $query)
                                .accessibilityIdentifier("participant-picker-empty").transition(.opacity)
                        }
                    }
                    .backgroundPreferenceValue(ParticipantSelectionBounds.self) { anchor in
                        GeometryReader { proxy in
                            if let anchor {
                                let bounds = proxy[anchor]
                                RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                                    .fill(T3LoginTheme.input.opacity(0.72))
                                    .frame(width: bounds.width, height: bounds.height)
                                    .position(x: bounds.midX, y: bounds.midY)
                                    .animation(selectionMotion, value: selectedID)
                            }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    .meminaGlyphSearch(query)
                    .environment(\.meminaPieceReduceMotion, reduceMotion)
                    .id("people-top").padding(.horizontal, 12).padding(.bottom, 8)
                    .animation(filterMotion, value: query)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("participant-picker-list")
                .onChange(of: query) { _, _ in
                    page.reset()
                    proxy.scrollTo("people-top", anchor: .top)
                }
            }
            .frame(maxHeight: .infinity)

            VStack(spacing: 6) {
                if let error {
                    Text(error)
                        .meminaText(.caption).foregroundStyle(T3LoginTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("participant-picker-error")
                } else if selection.lineIDs.isEmpty {
                    MeminaEmptyCard(title: Text(memina: "No passages to reassign"))
                        .accessibilityIdentifier("participant-picker-scope")
                } else {
                    Text(scope)
                        .meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("participant-picker-scope")
                }
                if offersRestore {
                    Button(action: restoreAutomatic) {
                        Text("Use automatic result")
                            .meminaText(.button)
                            .fixedSize(horizontal: false, vertical: true)
                    }.buttonStyle(T3LoginButtonStyle(variant: .outline))
                        .accessibilityIdentifier("participant-picker-restore")
                }
                Button(action: save) {
                    Text("Save changes")
                        .meminaText(.button)
                        .fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(T3LoginButtonStyle(variant: canSave ? .primary : .outline)).disabled(!canSave)
                    .accessibilityIdentifier("participant-picker-save")
            }.padding(12)
                // When space is short the list scrolls; the scope line and actions stay whole.
                .layoutPriority(1)
        }
        .foregroundStyle(T3LoginTheme.text)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("participant-inline-picker")
        .onAppear { searchAnnounced = true }
        .onDisappear { page.cancel() }
    }

    private func section(_ title: LocalizedStringResource, identifier: String) -> some View {
        Text(title).meminaText(.counter).foregroundStyle(T3LoginTheme.muted)
            .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier(identifier)
    }

    private var search: some View {
        HStack(spacing: 8) {
            T3LoginIcon(name: "search", size: 16).foregroundStyle(T3LoginTheme.muted).accessibilityHidden(true)
            TextField("Search people", text: $query, prompt: Text("Search people").foregroundStyle(T3LoginTheme.muted))
                .meminaText(.secondary).textInputAutocapitalization(.never).autocorrectionDisabled()
                .tint(T3LoginTheme.primary).focused($searchFocused).accessibilityFocused($searchAnnounced)
                .submitLabel(.search).onSubmit { searchFocused = false }.frame(minHeight: 44)
                .accessibilityIdentifier("participant-picker-search")
            Button { query = ""; searchFocused = true } label: {
                T3LoginIcon(name: "x", size: 14)
                    .foregroundStyle(T3LoginTheme.muted)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle(visualHeight: 36))
            .opacity(query.isEmpty ? 0 : 1)
            .allowsHitTesting(!query.isEmpty)
            .accessibilityHidden(query.isEmpty)
            .accessibilityLabel("Clear search")
            .accessibilityIdentifier("participant-picker-clear")
            .animation(filterMotion, value: query.isEmpty)
        }.padding(.leading, 12)
            .background(T3LoginTheme.control, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control))
            .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                .strokeBorder(searchFocused ? T3LoginTheme.primary : T3LoginTheme.input, lineWidth: searchFocused ? 2 : 1)
                .allowsHitTesting(false)
            }
            .animation(filterMotion, value: searchFocused)
    }

    private func personRow(id: String, name: String, avatar: AvatarRecipe, photo: Data?,
                           reason: MeminaTalkParticipantSuggestion.Reason? = nil) -> some View {
        Button {
            withAnimation(selectionMotion) { selectedID = id; error = nil }
            searchFocused = false
        } label: {
            HStack(spacing: 10) {
                PersonAvatar(recipe: avatar, photoData: photo, size: avatarSize)
                VStack(alignment: .leading, spacing: 2) {
                    Text(highlighted(name)).meminaText(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if typeSize.isAccessibilitySize, let reason {
                        Text(reason.title).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if let reason, !typeSize.isAccessibilitySize {
                    Text(reason.title).meminaText(.caption).foregroundStyle(T3LoginTheme.muted)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 8).frame(minHeight: 44)
            .contentShape(.rect)
        }.buttonStyle(T3HomeControlStyle(opensPopup: true))
            .anchorPreference(key: ParticipantSelectionBounds.self, value: .bounds) { selectedID == id ? $0 : nil }
            .accessibilityLabel(name)
            .accessibilityValue([id == selection.id ? String(memina: "Current participant") : nil, reason?.title].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(selectedID == id ? .isSelected : [])
            .accessibilityIdentifier("participant-choice-\(id)")
    }

    private func highlighted(_ name: String) -> AttributedString {
        var text = AttributedString(name)
        for range in MeminaTalkParticipantSearch.highlightedRanges(in: name, query: query) {
            guard let lower = AttributedString.Index(range.lowerBound, within: text),
                  let upper = AttributedString.Index(range.upperBound, within: text) else { continue }
            text[lower..<upper].foregroundColor = T3LoginTheme.primary
            text[lower..<upper].backgroundColor = T3LoginTheme.primary.opacity(0.14)
        }
        return text
    }

    private func save() {
        guard canSave else { return }
        searchFocused = false
        let failure = withAnimation(selectionMotion) {
            store.applyTalkParticipantChange(talkID: talkID, lineIDs: selection.lineIDs,
                                             personID: UUID(uuidString: selectedID), owner: selectedID == "owner")
        }
        finish(failure)
    }

    private func restoreAutomatic() {
        searchFocused = false
        let failure = withAnimation(selectionMotion) {
            store.restoreAutomaticTalkParticipant(talkID: talkID, lineIDs: selection.lineIDs)
        }
        finish(failure)
    }

    /// Failures stay inside the picker and are read by VoiceOver where they appear.
    private func finish(_ failure: String?) {
        guard let failure else { close(); return }
        withAnimation(filterMotion) { error = failure }
        AccessibilityNotification.Announcement(failure).post()
    }
}

private struct ParticipantSelectionBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}
