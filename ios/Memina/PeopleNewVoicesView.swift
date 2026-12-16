import SwiftUI

struct PeopleNewVoicesSection: View {
    let voices: [UnassignedVoice]
    let talks: [ProfileTalk]
    @Binding var collapsed: Bool
    var identify: (UnassignedVoice) -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : T3HomeMotion.transition) {
                    collapsed.toggle()
                }
            } label: {
                MeminaLibraryGroupHeading(title: Text(memina: "New"), count: voices.count, expanded: !collapsed)
            }.buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityLabel(collapsed ? "Show new voices" : "Hide new voices")
                .accessibilityValue(collapsed ? String(memina: "\(voices.count) voices, collapsed") : String(memina: "\(voices.count) voices, expanded"))
                .accessibilityIdentifier("people-toggle-new-voices")
            if !collapsed {
                let context = talkContext
                LazyVStack(spacing: 6) {
                    MeminaPagedRows(voices, pageSize: 3, resetsOnFirstChange: false, identifier: "people-voices-load-more") { voice in
                        let source = context[voice.id]
                        NewVoiceCard(voice: voice, talkCount: source?.count ?? 0,
                                     sourceTitle: source?.latest.map { TalkCardContent.displayTitle($0.title) }) {
                            identify(voice)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-new-voices")
    }

    private struct TalkContext {
        var count = 0
        var latest: ProfileTalk?
    }

    private var talkContext: [UUID: TalkContext] {
        let visibleVoices = Set(voices.map(\.id))
        return talks.reduce(into: [:]) { context, talk in
            for id in visibleVoices.intersection(talk.voiceIDs) {
                var match = context[id, default: TalkContext()]
                match.count += 1
                if match.latest.map({ $0.startedAt < talk.startedAt }) ?? true { match.latest = talk }
                context[id] = match
            }
        }
    }
}

struct NewVoiceCard: View {
    let voice: UnassignedVoice
    let talkCount: Int
    let sourceTitle: String?
    var open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                PeopleIdentityHeader(recipe: voice.avatar) {
                    titleRow
                } detail: {
                    TimelineView(.everyMinute) { tick in metadata(at: tick.date) }
                }
                if let sourceTitle {
                    HStack(spacing: 6) {
                        Text(memina: "From")
                            .foregroundStyle(T3LoginTheme.muted)
                            .fixedSize()
                        MeminaSourceIcon()
                            .foregroundStyle(T3LoginTheme.muted)
                            .accessibilityHidden(true)
                        Text(verbatim: sourceTitle)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .meminaText(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(radius: MeminaMobileCorners.cardFace))
        .foregroundStyle(T3LoginTheme.text)
        .background(T3LoginTheme.surface, in: MeminaSquircle(cornerRadius: MeminaMobileCorners.cardFace))
        .padding(MeminaMobileCorners.cardInset)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer, fill: T3LoginTheme.control)
        .accessibilityLabel("Name \(voice.temporaryName)")
        .accessibilityValue(accessibilityContext)
        .accessibilityHint("Check the conversation and add a name or choose someone from People")
        .accessibilityIdentifier("new-voice-\(voice.number)")
    }

    private var titleRow: some View {
        let title = Text(verbatim: voice.temporaryName)
        let name = HStack(spacing: 4) {
            Text(memina: "Name").meminaText(.button)
            T3LoginIcon(name: "chevron-right", size: 12)
        }.foregroundStyle(T3LoginTheme.link)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title.fixedSize()
                Spacer(minLength: 0)
                name.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) { title; name }
        }
    }

    private func metadata(at date: Date) -> some View {
        let heard = HStack(spacing: 5) {
            MeminaInlineIcon("clock", beside: .caption)
            Text(verbatim: PersonMetricFormat.recency(voice.lastConversationAt, now: date))
        }
        let count = HStack(spacing: 5) {
            MeminaInlineIcon("audio-lines", beside: .caption)
            Text(memina: "\(talkCount) talks")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                heard.fixedSize()
                if talkCount > 0 { count.fixedSize() }
            }
            VStack(alignment: .leading, spacing: 4) {
                heard
                if talkCount > 0 { count }
            }
        }
    }

    private var accessibilityContext: String {
        let heardAt = PersonMetricFormat.dateTime(voice.lastConversationAt, .long)
        let metadata = String(memina: "\(talkCount) saved conversations, last heard \(heardAt)")
        return sourceTitle.map { metadata + ", " + String(memina: "From") + " " + $0 } ?? metadata
    }
}

struct PeopleVoiceIdentificationView: View {
    let voiceID: UUID
    @Bindable var store: PeopleStore
    @BandDismiss private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var mode = Mode.newPerson
    @State private var name = ""
    @State private var query = ""
    @State private var selectedPersonID: UUID?
    @State private var sourceTalkID: UUID?
    @State private var failure: String?
    /// Plays the voice's own words, because a voice is recognized by ear.
    @State private var player = AudioPlayerService()
    @FocusState private var inputFocused: Bool
    private enum Mode: String, CaseIterable {
        case newPerson = "New person", existingPerson = "Existing person"
        var title: LocalizedStringResource { self == .newPerson ? "New person" : "Existing person" }
    }
    private var voice: UnassignedVoice? { store.newVoices.first { $0.id == voiceID } }
    private var sourceTalk: ProfileTalk? { store.profileTalks.filter { $0.voiceIDs.contains(voiceID) }.max { $0.startedAt < $1.startedAt } }
    private var sourceLine: ProfileTranscriptLine? {
        sourceTalk?.transcript.filter { $0.voiceID == voiceID && $0.confirmedPersonID == nil && !TalkVoicesContent.isUnresolvedOverlap($0) }
            .min { $0.offset < $1.offset }
    }
    private var matches: [PersonProfile] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.visiblePeople.filter { $0.matchesSearch(search) }
            .sorted { $0.fullName.localizedStandardCompare($1.fullName) == .orderedAscending }
    }
    private var selectedPerson: PersonProfile? { store.visiblePeople.first { $0.id == selectedPersonID } }
    private var canSave: Bool {
        guard voice != nil else { return false }
        return mode == .newPerson ? !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.trimmingCharacters(in: .whitespacesAndNewlines).count <= 80 : selectedPerson != nil
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
            VStack(spacing: 0) {
                MeminaPersonEditorHeader(title: String(memina: "Who is this?"), closeLabel: String(memina: "Cancel")) { dismiss() }
                    .accessibilityIdentifier("voice-identification-header")
                ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let voice {
                            let showsContext = mode == .newPerson || !inputFocused
                            if showsContext {
                                PeopleIdentityHeader(recipe: voice.avatar) {
                                    Text(voice.temporaryName)
                                } detail: {
                                    TimelineView(.everyMinute) { tick in
                                        Label {
                                            Text(verbatim: PersonMetricFormat.recency(voice.lastConversationAt, now: tick.date))
                                                .fixedSize(horizontal: false, vertical: true)
                                        } icon: {
                                            MeminaPieceIcon("clock", size: 12)
                                        }
                                    }
                                }
                            }
                            modeControl
                            input.id("voice-identification-input")
                            if showsContext { conversationContext }
                            if mode == .existingPerson { existingPeople }
                            if let failure {
                                Text(Copy.clean(failure)).meminaText(.secondary).foregroundStyle(MeminaPieceTheme.error)
                                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("voice-identification-error")
                            }
                        } else {
                            MeminaEmptyCard(title: Text(memina: "This voice already has a name"))
                                .accessibilityIdentifier("voice-identification-unavailable")
                        }
                    }.padding(20).id("voice-identification-content")
                }.scrollDismissesKeyboard(.interactively)
                    .frame(maxHeight: .infinity)
                    .onChange(of: inputFocused) { _, focused in
                        scroll.scrollTo(focused ? "voice-identification-input" : "voice-identification-content", anchor: focused ? .center : .top)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                        if inputFocused { scroll.scrollTo("voice-identification-input", anchor: .center) }
                    }
                }
                if voice != nil && (mode == .newPerson || !matches.isEmpty) {
                    saveAction.fixedSize(horizontal: false, vertical: true)
                }
            }.frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                .background(MeminaPieceTheme.background).foregroundStyle(MeminaPieceTheme.text)
            }.toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $sourceTalkID) { id in
                    MeminaTalkDetailView(talkID: id, store: store, opensTranscript: true,
                                         initialSourceLine: sourceLine?.id, backAccessibilityLabel: String(memina: "Back to new voice"))
                }
        }.tint(MeminaPieceTheme.ice)
            .onChange(of: query) { _, _ in selectedPersonID = nil }
            .onChange(of: mode) { _, _ in failure = nil; inputFocused = false }
            .onChange(of: sourceTalkID) { _, id in if id != nil { player.pause() } }
            .onChange(of: player.progress) { _, _ in stopAtLineEnd() }
            .onChange(of: player.errorMessage) { _, message in if let message { failure = message } }
            .onDisappear { player.stop() }
    }

    @ViewBuilder private var conversationContext: some View {
        if let talk = sourceTalk {
            let title = TalkCardContent.displayTitle(talk.title)
            VStack(alignment: .leading, spacing: 4) {
                Divider().overlay(T3LoginTheme.input)
                    .padding(.bottom, 6)
                if let sourceLine {
                    let excerpt = sourceLine.text.split(whereSeparator: \.isWhitespace).prefix(24).joined(separator: " ")
                    if canListen { listenButton(excerpt) }
                    else { quoteText(excerpt) }
                }
                Button {
                    inputFocused = false
                    sourceTalkID = talk.id
                } label: {
                    HStack(spacing: 8) {
                        MeminaPieceIcon("file-text", size: 14)
                        Text(verbatim: title).meminaText(.caption)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        MeminaPieceIcon("chevron-right", size: 14)
                    }
                    .foregroundStyle(MeminaPieceTheme.muted)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
                .accessibilityLabel("Open conversation")
                .accessibilityValue(Text(verbatim: title))
                .accessibilityIdentifier("new-voice-source-talk")
            }
        } else {
            MeminaEmptyCard(title: Text(memina: "No recording for this voice"))
                .accessibilityIdentifier("new-voice-no-source")
        }
    }

    private func quoteText(_ excerpt: String) -> some View {
        Text(verbatim: "“\(excerpt)”").meminaText(.secondary)
            .foregroundStyle(MeminaPieceTheme.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var canListen: Bool {
        guard sourceLine != nil, let filename = sourceTalk?.audioFilename else { return false }
        return FileManager.default.fileExists(atPath: AudioService.playbackURL(filename: filename).path)
    }

    private func listenButton(_ excerpt: String) -> some View {
        Button(action: toggleListening) {
            HStack(spacing: 10) {
                MeminaPlaybackGlyph(progress: player.isPlaying ? 1 : 0)
                    .fill(MeminaT3.link)
                    .frame(width: 15, height: 15)
                    .animation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0), value: player.isPlaying)
                    .frame(width: 34, height: 34)
                    .background(T3LoginTheme.surface, in: Circle())
                quoteText(excerpt)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(hoverFeedback: false))
        .accessibilityLabel(player.isPlaying ? "Stop this voice" : "Listen to this voice")
        .accessibilityValue(Text(verbatim: excerpt))
        .accessibilityIdentifier("new-voice-listen")
    }

    /// Plays only the excerpted line.
    private func toggleListening() {
        guard let filename = sourceTalk?.audioFilename, let sourceLine else { return }
        if player.isPlaying { player.pause(); return }
        player.prepare(filename: filename)
        guard player.duration > 0 else { return }
        player.seek(to: sourceLine.offset / player.duration)
        player.toggle(filename: filename)
    }

    private func stopAtLineEnd() {
        guard player.isPlaying, let sourceLine else { return }
        if player.currentTime >= sourceLine.endOffset ?? sourceLine.offset + 8 { player.pause() }
    }

    private var modeControl: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            ForEach(Mode.allCases, id: \.self) { candidate in
                Button { mode = candidate } label: {
                    Text(memina: candidate.title).meminaText(.segment(selected: mode == candidate))
                        .foregroundStyle(mode == candidate ? T3LoginTheme.text : T3LoginTheme.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if mode == candidate {
                                RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(
                                    outerRadius: MeminaMobileCorners.container, inset: 6))
                                    .fill(T3LoginTheme.input)
                            }
                        }
                }.buttonStyle(MeminaSoftPressStyle())
                    .accessibilityAddTraits(mode == candidate ? .isSelected : [])
                    .accessibilityIdentifier(candidate == .newPerson ? "voice-mode-new" : "voice-mode-existing")
            }
        }.padding(6).meminaPanel()
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(mode == .newPerson ? "Name" : "Person").meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
            TextField(mode == .newPerson ? "Name" : "Search people", text: mode == .newPerson ? $name : $query,
                      prompt: Text(mode == .newPerson ? "First and last name" : "Search people").foregroundStyle(MeminaPieceTheme.muted))
                .meminaText(.body).textInputAutocapitalization(.words).autocorrectionDisabled()
                .textContentType(.name).focused($inputFocused).submitLabel(mode == .newPerson ? .done : .search)
                .padding(14).frame(minHeight: 48)
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                        .strokeBorder(inputFocused ? T3LoginTheme.primary : T3LoginTheme.input, lineWidth: inputFocused ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .accessibilityIdentifier(mode == .newPerson ? "voice-name-input" : "voice-person-search")
                .onSubmit {
                    if mode == .newPerson && canSave { save() }
                    else { inputFocused = false }
                }
            if mode == .newPerson && name.trimmingCharacters(in: .whitespacesAndNewlines).count > 80 {
                Text("Use 80 characters or fewer")
                    .meminaText(.caption)
                    .foregroundStyle(MeminaPieceTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("voice-name-limit")
            }
        }
    }

    private var existingPeople: some View {
        VStack(alignment: .leading, spacing: 8) {
            if matches.isEmpty {
                if store.visiblePeople.isEmpty {
                    MeminaEmptyCard(title: Text(memina: "No profiles to link yet"))
                        .accessibilityIdentifier("voice-people-empty")
                    Button("New person") { mode = .newPerson }
                        .buttonStyle(T3LoginButtonStyle(variant: .link))
                } else {
                    MeminaEmptyLookup(title: Text(memina: "No one matches this name"), query: $query)
                        .accessibilityIdentifier("voice-people-empty")
                }
            } else {
                MeminaPagedRows(matches, pageSize: 12, identifier: "voice-people-load-more") { person in
                    Button { selectedPersonID = person.id; inputFocused = false } label: {
                        HStack(spacing: 8) {
                            PeopleIdentityHeader(recipe: person.avatar, photoData: person.photoData) {
                                Text(MeminaSearchHighlight.text(person.fullName, query: query))
                                    .fixedSize(horizontal: false, vertical: true)
                            } detail: {
                                // Two people can share a name; the connection tells them apart.
                                if !person.relationship.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(MeminaSearchHighlight.text(person.relationship, query: query))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .accessibilityIdentifier("voice-existing-connection-\(person.id)")
                                }
                            }
                            if selectedPersonID == person.id { MeminaPieceIcon("checkmark", size: 18).foregroundStyle(MeminaPieceTheme.ice) }
                        }.foregroundStyle(MeminaPieceTheme.text).padding(10).frame(maxWidth: .infinity, minHeight: 56)
                            .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)).contentShape(.rect)
                    }.buttonStyle(MeminaSoftPressStyle()).accessibilityAddTraits(selectedPersonID == person.id ? .isSelected : [])
                        .meminaGlyphSearch(query)
                        .accessibilityIdentifier("voice-existing-\(person.id)")
                }
            }
        }
    }

    private var saveAction: some View {
        VStack(alignment: .leading, spacing: 6) {
            if mode == .existingPerson, let selectedPerson {
                Text("Link this voice to \(selectedPerson.fullName)").meminaText(.caption)
                    .foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Button(action: save) {
                Text(mode == .newPerson ? "Save name" : "Link voice")
            }.buttonStyle(MDSActionStyle(role: .primary, expands: true)).disabled(!canSave).accessibilityIdentifier("voice-identification-save")
        }.padding(.horizontal, 20).padding(.vertical, 12).background(MeminaPieceTheme.background)
    }

    private func save() {
        guard canSave else { return }
        let saved: Bool
        if mode == .newPerson { saved = store.nameNewVoice(voiceID, name: name) != nil }
        else if let selectedPerson { saved = store.linkNewVoice(voiceID, to: selectedPerson.id) }
        else { return }
        if saved { inputFocused = false; dismiss() }
        else { failure = store.errorMessage ?? String(memina: "Could not save this name"); store.errorMessage = nil }
    }
}

#if DEBUG
/// Explicit fileless UI fixture. replaceExamples refuses disk-backed user stores.
enum PeopleVoiceIdentificationFixture {
    static func apply(to store: PeopleStore) {
        let options = MeminaLaunchOptions.current
        guard options.contains(.peopleIdentificationFixture) else { return }
        let requested = options.integer(after: .peopleIdentificationCount) ?? 8
        let count = max(0, min(60, requested))
        let known = UUID(uuidString: "D7100000-0000-4000-8000-000000000099")!
        let person = PersonProfile(id: UUID(uuidString: "D7200000-0000-4000-8000-000000000099")!, voiceProfileIDs: [known],
                                   firstName: "Emma", lastName: "Wilson", avatar: AvatarRecipe(voiceID: known))
        var voices: [UnassignedVoice] = []
        var talks = [ProfileTalk(title: "Design review", startedAt: .now.addingTimeInterval(-7200), duration: 90, voiceIDs: [known])]
        for number in 1...max(1, count) where number <= count {
            let id = UUID(uuidString: String(format: "D7100000-0000-4000-8000-%012d", number))!
            let date = Date.now.addingTimeInterval(-Double(number) * 2700)
            voices.append(.init(id: id, number: number, languages: [.english], lastConversationAt: date, avatar: AvatarRecipe(voiceID: id)))
            if !options.contains(.peopleIdentificationNoSource) {
                var talk = ProfileTalk(title: number == 1 ? "Coffee after the design review" : "Conversation \(number)", startedAt: date,
                                       duration: 90, voiceIDs: [id], languages: [.english],
                                       transcript: [.init(offset: 2, voiceID: id, text: "The coffee shop next to the studio opens early", endOffset: 6)])
                // The latest talk has a recording, so Listen can be tried on it.
                if number == 1, let source = Bundle.main.url(forResource: "voices-narrator", withExtension: "m4a") {
                    let name = "memina-voice-identification-audio.m4a"
                    let url = AudioService.recordingURL(filename: name)
                    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if !FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.copyItem(at: source, to: url) }
                    talk.audioFilename = name
                }
                talks.append(talk)
            }
        }
        store.replaceExamples(with: .init(people: [person], voices: voices, talks: talks, plans: []))
    }
}
#endif
