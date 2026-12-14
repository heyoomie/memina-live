import SwiftUI
import PhotosUI

enum PersonEditorTarget: Identifiable {
    case newVoice(UnassignedVoice)
    case person(PersonProfile)
    var id: String {
        switch self {
        case .newVoice(let voice): "voice-\(voice.id)"
        case .person(let person): "person-\(person.id)"
        }
    }
    var isEditing: Bool {
        if case .person = self { true } else { false }
    }
}

struct PersonEditorView: View {
    let target: PersonEditorTarget
    @Bindable var store: PeopleStore
    @BandDismiss private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var controlHeight = 44.0
    @State private var draft: PersonProfile
    private let original: PersonProfile
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoError: String?
    @State private var photoLoadID: UUID?
    @State private var choosingLanguages = false
    @State private var confirmsDeletion = false
    @State private var confirmsDiscard = false
    @FocusState private var focusedField: Field?
    private enum Field: Hashable { case firstName, lastName, connection, detail(String) }

    init(target: PersonEditorTarget, store: PeopleStore) {
        self.target = target
        self.store = store
        let initial = switch target {
        case .newVoice(let voice):
            PersonProfile(voiceProfileIDs: [voice.id], firstName: "", languages: voice.languages, lastConversationAt: voice.lastConversationAt, avatar: voice.avatar)
        case .person(let person):
            person
        }
        original = initial
        _draft = State(initialValue: initial)
    }

    private var hasChanges: Bool { draft != original || photoLoadID != nil }

    /// Typed edits are never dropped silently: Cancel asks first once anything changed
    private func requestCancel() {
        focusedField = nil
        if hasChanges { confirmsDiscard = true } else { dismiss() }
    }

    var body: some View {
        VStack(spacing: 0) {
            MeminaPersonEditorHeader(title: target.isEditing ? String(memina: "Edit person") : String(memina: "Create person"), closeLabel: String(memina: "Cancel")) { requestCancel() }
                .accessibilityIdentifier("person-editor-header")
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        photoRow.padding(.bottom, 8)
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(spacing: 14) {
                                field("First name", value: $draft.firstName, kind: .firstName, contentType: .givenName, identifier: "person-first-name")
                                field("Last name", value: $draft.lastName, kind: .lastName, contentType: .familyName, identifier: "person-last-name")
                                field("Connection", value: $draft.relationship, kind: .connection, placeholder: "How you know each other", identifier: "person-relationship")
                            }
                        }
                        languageSelection
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Details").meminaText(.section)
                            detailField("Company", placeholder: "Where they work", identifier: "person-detail-company", value: $draft.details.company)
                            detailField("Role", placeholder: "What they do", identifier: "person-detail-role", value: $draft.details.role)
                            detailField("Projects", placeholder: "What they work on", identifier: "person-detail-projects", value: $draft.details.projects)
                            detailField("Phone", placeholder: "Phone number", identifier: "person-detail-phone", value: $draft.details.phone, keyboard: .phonePad, contentType: .telephoneNumber)
                            detailField("Email", placeholder: "Email address", identifier: "person-detail-email", value: $draft.details.email, keyboard: .emailAddress, contentType: .emailAddress)
                            detailField("Website", placeholder: "Link to their site", identifier: "person-detail-website", value: $draft.details.website, keyboard: .URL, contentType: .URL)
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 16)
                    .padding(.bottom, focusedField == nil ? 24 : 120)
                }
                .contentMargins(.bottom, focusedField == nil ? 0 : 72, for: .scrollContent)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: focusedField) { _, field in if let field { scroll.scrollTo(field, anchor: .center) } }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                    if let focusedField { scroll.scrollTo(focusedField, anchor: .center) }
                }
                .onScrollGeometryChange(for: EdgeInsets.self) { $0.contentInsets } action: { _, _ in
                    if let focusedField { scroll.scrollTo(focusedField, anchor: .center) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize || focusedField == nil { actionBar }
        }
        .background(MeminaPieceTheme.background)
        .foregroundStyle(MeminaPieceTheme.text)
        .tint(MeminaPieceTheme.ice)
        .bandInteractiveDismissDisabled(hasChanges)
        .accessibilityAction(.escape) { if !confirmsDiscard && !confirmsDeletion { requestCancel() } }
        .bandSheet(isPresented: $choosingLanguages) {
            PersonLanguagesView(selection: $draft.languages)
        }
        .bandNotice(String(memina: "Could not save person"), message: Binding(get: { photoError ?? store.errorMessage }, set: { _ in photoError = nil; store.errorMessage = nil }))
        .task(id: selectedPhoto) { await loadSelectedPhoto() }
        .overlay {
            if confirmsDeletion {
                PersonDeletionOverlay(person: draft, isDeleting: store.deletingPersonIDs.contains(draft.id),
                                      errorMessage: store.deletionErrorMessage, cancel: { confirmsDeletion = false }) {
                    if store.stagePersonDeletion(draft.id) { confirmsDeletion = false; dismiss() }
                }
                .transition(.opacity)
            } else if confirmsDiscard {
                BandConfirmationOverlay(title: String(memina: "Discard changes"),
                                        message: target.isEditing ? String(memina: "Your edits to this person will not be saved") : String(memina: "This person will not be created"),
                                        confirmTitle: String(memina: "Discard"), cancelTitle: String(memina: "Keep editing"), identifier: "person-discard",
                                        cancel: { confirmsDiscard = false }) {
                    confirmsDiscard = false
                    dismiss()
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: confirmsDeletion)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: confirmsDiscard)
        .onChange(of: confirmsDeletion) { _, shown in if shown { store.deletionErrorMessage = nil } }
    }

    private var photoRow: some View {
        let photoTitle: LocalizedStringResource = photoLoadID != nil ? "Adding photo" : draft.photoData == nil ? "Add photo" : "Change photo"
        return HStack(alignment: .top, spacing: 12) {
            PersonAvatar(recipe: draft.avatar, photoData: draft.photoData, size: 52).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // One line, so a long name never pushes the field being typed in down the page.
                Text(draft.fullName.isEmpty ? String(memina: "New person") : draft.fullName).meminaText(.section)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1).truncationMode(.tail)
                    .accessibilityIdentifier("person-live-name")
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Text(memina: photoTitle)
                }.buttonStyle(MDSActionStyle(role: .text)).disabled(photoLoadID != nil).accessibilityIdentifier("person-photo")
                if draft.photoData != nil {
                    Button("Remove photo") { draft.photoData = nil; selectedPhoto = nil }
                        .buttonStyle(MDSActionStyle(role: .quiet))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            MeminaFavoriteButton(isOn: draft.isFavorite, identifier: "person-favorite") {
                withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.28, bounce: 0.08)) { draft.isFavorite.toggle() }
            }
        }
    }

    private func detailField(_ title: LocalizedStringResource, placeholder: LocalizedStringResource, identifier: String, value: Binding<String>, keyboard: UIKeyboardType = .default, contentType: UITextContentType? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(memina: title).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
            TextField(String(memina: title), text: value, prompt: Text(memina: placeholder).foregroundStyle(MeminaPieceTheme.muted))
                .meminaText(.body).keyboardType(keyboard)
                .textContentType(contentType)
                .textInputAutocapitalization(keyboard == .default ? .sentences : .never)
                .autocorrectionDisabled(keyboard != .default)
                .focused($focusedField, equals: .detail(identifier))
                .modifier(MDSInputSurface(focused: focusedField == .detail(identifier)))
                .accessibilityIdentifier(identifier)
        }
        .id(Field.detail(identifier))
    }

    private func field(_ title: LocalizedStringResource, value: Binding<String>, kind: Field, placeholder: LocalizedStringResource? = nil, contentType: UITextContentType? = nil, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(memina: title).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
            TextField(String(memina: title), text: value, prompt: Text(memina: placeholder ?? title).foregroundStyle(MeminaPieceTheme.muted))
                .meminaText(.body)
                .textContentType(contentType)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled(kind != .connection)
                .focused($focusedField, equals: kind)
                .submitLabel(kind == .connection ? .done : .next)
                .onSubmit {
                    focusedField = switch kind {
                    case .firstName: .lastName
                    case .lastName: .connection
                    default: nil
                    }
                }
                .modifier(MDSInputSurface(focused: focusedField == kind))
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(kind)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: focusedField == kind)
    }

    private var languageSelection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Conversation languages").meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
            Button { focusedField = nil; choosingLanguages = true } label: {
                HStack(spacing: 8) {
                    if draft.languages.isEmpty {
                        Text("Select languages").meminaText(.button).foregroundStyle(MeminaPieceTheme.muted)
                    } else {
                        ForEach(Array(draft.languages.prefix(7))) { LanguageIcon(language: $0, size: 16) }
                        if draft.languages.count > 7 { Text("+\(draft.languages.count - 7)").meminaText(.caption) }
                    }
                    Spacer(minLength: 8)
                    MeminaPieceIcon("chevron-right", size: 16)
                }.padding(.horizontal, 14).frame(height: controlHeight)
                    .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
            }.buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier("person-languages")
                .accessibilityLabel("Conversation languages, \(draft.languages.map(\.title).joined(separator: ", "))")
        }
    }

    private var actionBar: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            saveButton.frame(maxWidth: .infinity)
            if target.isEditing {
                Button { focusedField = nil; confirmsDeletion = true } label: {
                    Text("Delete").fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(MDSActionStyle(role: .secondary, expands: true))
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 104)
                .accessibilityIdentifier("person-delete")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 6).background(MeminaPieceTheme.background)
    }

    private var saveButton: some View {
        let canSave = !draft.firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photoLoadID == nil
            && (hasChanges || !target.isEditing)
        return Button {
            focusedField = nil
            let saved = switch target {
            case .newVoice(let voice): store.createPerson(from: voice.id, draft: draft)
            case .person(let person): store.savePersonEdits(person.id, draft: draft)
            }
            if saved { dismiss() }
        } label: {
            Text(target.isEditing ? "Save changes" : "Create person")
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(MDSActionStyle(role: .primary, expands: true))
        .disabled(!canSave)
        .accessibilityIdentifier(target.isEditing ? "person-save" : "person-create")
    }

    private func loadSelectedPhoto() async {
        guard let selectedPhoto else { photoLoadID = nil; return }
        let requestID = UUID()
        photoLoadID = requestID
        defer { if photoLoadID == requestID { photoLoadID = nil } }
        do {
            guard let data = try await selectedPhoto.loadTransferable(type: Data.self) else {
                photoError = String(memina: "This photo could not be opened")
                return
            }
            // The same off-main loader as your own profile photo: downsampled to 720 px, metadata removed
            let photo = try await AccountPhotoLoader.shared.prepare(data)
            guard !Task.isCancelled else { return }
            draft.photoData = photo
        } catch AccountPhotoLoader.PhotoError.unreadable {
            if !Task.isCancelled { photoError = String(memina: "This photo could not be opened") }
        } catch {
            if !Task.isCancelled { photoError = String(memina: "Could not load this photo\nTry another image") }
        }
    }
}

struct EditorHeader: View {
    let title: String
    let closeLabel: String
    var titleLineLimit: Int? = nil
    var close: () -> Void
    var body: some View {
        HStack(spacing: 16) {
            Text(title).bandFont(.title).foregroundStyle(MeminaPieceTheme.text)
                .lineLimit(titleLineLimit).minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if closeLabel == String(memina: "Done") {
                BandIconButton(icon: "checkmark", label: closeLabel, action: close)
            } else {
                BandCloseButton(label: closeLabel, action: close)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 18)
        .background(MeminaPieceTheme.background)
    }
}

struct PersonLanguagesView: View {
    @Binding var selection: [ConversationLanguage]
    var onDone: (() -> Void)? = nil
    var errorMessage: String? = nil
    @BandDismiss private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            MeminaPersonEditorHeader(title: String(memina: "Languages"), closeLabel: String(memina: "Done")) {
                if let onDone { onDone() } else { dismiss() }
            }
            if let errorMessage {
                Text(errorMessage).meminaText(.secondary).foregroundStyle(MeminaPieceTheme.text)
                    .padding(.horizontal, 20).padding(.bottom, 12)
                    .accessibilityIdentifier("languages-save-error")
            }
            ScrollView {
                VStack(spacing: 0) {
                  VStack(spacing: 0) {
                    ForEach(ConversationLanguage.allCases) { language in
                        let selected = selection.contains(language)
                        Button {
                            if selected { selection.removeAll { $0 == language } }
                            else { selection.append(language) }
                        } label: {
                            HStack(spacing: 14) {
                                LanguageIcon(language: language, size: 18)
                                Text(language.title).meminaText(.item).foregroundStyle(MeminaPieceTheme.text)
                                    .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                                Spacer(minLength: 0)
                                MeminaPieceIcon(selected ? "checkmark" : "plus", size: 18)
                                    .foregroundStyle(selected ? MeminaPieceTheme.ice : MeminaPieceTheme.muted)
                            }
                            .padding(16).frame(minHeight: 56).contentShape(Rectangle())
                        }
                        .buttonStyle(MeminaSoftPressStyle())
                        .accessibilityLabel(language.title)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("person-language-\(language.rawValue)")
                        if language != ConversationLanguage.allCases.last { Rectangle().fill(MeminaPieceTheme.control).frame(height: 1).padding(.horizontal, 14) }
                    }
                  }
                }
                .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.container, style: .continuous))
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .background(MeminaPieceTheme.background)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

extension View {
    func editorSurface() -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous).strokeBorder(Palette.line, lineWidth: 0.5) }
    }
}

struct MeminaPersonEditorHeader: View {
    let title: String
    let closeLabel: String
    var close: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title).meminaText(.section).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
            Button(action: close) { MeminaPieceIcon(closeLabel == String(memina: "Done") ? "checkmark" : "xmark", size: 19).foregroundStyle(MeminaPieceTheme.ice).frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(MeminaSoftPressStyle()).accessibilityLabel(closeLabel)
        }.foregroundStyle(MeminaPieceTheme.text).padding(.horizontal, 20).padding(.vertical, 8)
    }
}
