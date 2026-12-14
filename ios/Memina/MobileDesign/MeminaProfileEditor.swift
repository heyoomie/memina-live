import SwiftUI
import PhotosUI

struct MeminaProfileEditor: View {
    let recordedLanguages: [ConversationLanguage]
    let people: PeopleStore?
    let onSave: () -> Void
    @Bindable var store: AccountStore
    @State private var draft: AccountProfile
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var isLoadingPhoto = false
    @State private var photoError: String?
    @State private var isEditing = false
    @State private var saved = false
    @FocusState private var focusedField: Field?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var appReduceMotion
    private var editingAnimation: Animation? {
        appReduceMotion ? nil : T3LoginTheme.transition
    }
    private enum Field: Hashable { case firstName, lastName }
    /// With accessibility type the stacked Cancel and Save leave no room for the field above the keyboard,
    /// so while typing they follow the fields inside the scroll and float again once the keyboard closes.
    private var actionsFloat: Bool { !(typeSize.isAccessibilitySize && focusedField != nil) }

    init(store: AccountStore, recordedLanguages: [ConversationLanguage] = [], people: PeopleStore? = nil,
         onSave: @escaping () -> Void = {}) {
        self.recordedLanguages = recordedLanguages
        self.people = people
        self.onSave = onSave
        self.store = store
        _draft = State(initialValue: store.profile)
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 24) {
                        identity
                        if isEditing {
                            VStack(spacing: 12) {
                                let nameLayout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(spacing: 10))
                                    : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                                nameLayout {
                                    field("First name", text: $draft.firstName, kind: .firstName)
                                    field("Last name", text: $draft.lastName, kind: .lastName)
                                }
                                if !actionsFloat { saveBar.padding(.top, 12) }
                            }
                            .transition(.opacity)
                        }
                        if let message = photoError ?? store.errorMessage {
                            Text(message).meminaText(.secondary).foregroundStyle(T3LoginTheme.error)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("account-error")
                        }
                        if !isEditing, let people {
                            MeminaProfileSections(people: people)
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 24)
                    // Leave room to lift the final field above the keyboard accessory panel
                    .padding(.bottom, focusedField == nil ? 32 : 120)
                }
            }
            .accessibilityIdentifier("profile-scroll")
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, focusedField == nil || !actionsFloat ? 0 : 72, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focusedField) { _, field in
                if let field { scroll.scrollTo(field, anchor: .center) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                // Keep the complete field group clear of the header and keyboard
                if let focusedField { scroll.scrollTo(focusedField, anchor: .center) }
            }
            .onScrollGeometryChange(for: EdgeInsets.self) { $0.contentInsets } action: { _, _ in
                if let focusedField { scroll.scrollTo(focusedField, anchor: .center) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isEditing && actionsFloat {
                saveBar
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 12)
                    .background(T3LoginTheme.background)
            }
        }
        .background(T3LoginTheme.background)
        .foregroundStyle(T3LoginTheme.text)
        .tint(T3LoginTheme.primary)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .task(id: selectedPhoto) { await loadPhoto() }
        .onChange(of: draft) { _, _ in if draft != store.profile { saved = false } }
        .onChange(of: store.profile) { _, profile in
            if !isEditing { draft = profile }
            else { draft.languages = profile.languages }
        }
        .sensoryFeedback(.success, trigger: saved) { _, newValue in newValue }
    }

    private var identity: some View {
        let profile = isEditing ? draft : store.profile
        return VStack(alignment: .leading, spacing: 0) {
            identityHeader(for: profile)
            if isEditing { photoControls }
        }
        .photosPicker(isPresented: $showsPhotoPicker, selection: $selectedPhoto, matching: .images)
    }

    private func identityHeader(for profile: AccountProfile) -> some View {
        HStack(alignment: .top, spacing: 16) {
            avatarButton(for: profile)
            VStack(alignment: .leading, spacing: 8) {
                Text(profile.fullName.isEmpty ? String(memina: "Your name") : profile.fullName)
                    .meminaText(.screenTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("profile-name")
                if !recordedLanguages.isEmpty {
                    MeminaInlineFlow(horizontalSpacing: 12, verticalSpacing: 8) {
                        ForEach(recordedLanguages) { language in
                            HStack(spacing: 6) {
                                LanguageIcon(language: language, size: 16)
                                    .accessibilityIdentifier("profile-flag-\(language.rawValue)")
                                Text(language.title).meminaText(.caption)
                                    .foregroundStyle(T3LoginTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .topLeading)
            if !isEditing {
                editButton.accessibilityIdentifier("profile-edit")
            }
        }
    }

    private func avatarButton(for profile: AccountProfile) -> some View {
        Button(action: openPhotoPicker) {
            T3HomeAvatar(recipe: profile.avatar, photoData: profile.photoData, size: 64,
                         radius: MeminaMobileCorners.container)
                .accessibilityHidden(true)
        }
        .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: MeminaMobileCorners.container))
        .disabled(isLoadingPhoto)
        .accessibilityLabel(profile.photoData == nil ? "Add profile photo" : "Change profile photo")
        .accessibilityIdentifier("profile-avatar")
    }

    @ViewBuilder private var editButton: some View {
        Button(action: beginEditing) {
            Text("Edit").meminaText(.button)
                .padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel("Edit profile")
    }

    private var photoControls: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            let title: LocalizedStringResource = isLoadingPhoto ? "Adding photo" : draft.photoData == nil ? "Add photo" : "Change photo"
            photoAction(title, icon: "paperclip", action: openPhotoPicker)
                .disabled(isLoadingPhoto)
                .accessibilityIdentifier("account-photo")
            if draft.photoData != nil {
                photoAction("Use gradient") {
                    selectedPhoto = nil; draft.photoData = nil; photoError = nil
                }.accessibilityIdentifier("account-use-gradient")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func photoAction(_ title: LocalizedStringResource, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { T3LoginIcon(name: icon, size: 16) }
                Text(memina: title)
                    .meminaText(.button)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
            .frame(minHeight: 44, alignment: .topLeading)
        }.buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
    }

    private func openPhotoPicker() {
        beginEditing()
        focusedField = nil
        showsPhotoPicker = true
    }

    private func beginEditing() {
        guard !isEditing else { return }
        draft = store.profile
        saved = false
        withAnimation(editingAnimation) { isEditing = true }
    }

    private func cancelEditing() {
        focusedField = nil
        selectedPhoto = nil
        photoError = nil
        draft = store.profile
        store.dismissIdentityValidationError()
        withAnimation(editingAnimation) { isEditing = false }
    }

    private func field(_ title: LocalizedStringResource, text: Binding<String>, kind: Field) -> some View {
        T3LoginField(label: title, focused: focusedField == kind, error: nil, messages: [],
                     messageIdentifier: "account-field-error", focus: { focusedField = kind }) {
            nameInput(title, text: text, kind: kind)
        }.frame(maxWidth: .infinity, alignment: .leading).id(kind)
    }

    private func nameInput(_ title: LocalizedStringResource, text: Binding<String>, kind: Field) -> some View {
        TextField(String(memina: title), text: nameBinding(text, kind: kind), prompt: Text(memina: title).foregroundStyle(T3LoginTheme.muted), axis: .vertical)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .meminaText(.body).textFieldStyle(.plain).foregroundStyle(T3LoginTheme.text)
            .textContentType(kind == .firstName ? .givenName : .familyName)
            .textInputAutocapitalization(.words).autocorrectionDisabled()
            .focused($focusedField, equals: kind)
            .submitLabel(kind == .firstName ? .next : .done)
            .onSubmit { focusedField = kind == .firstName ? .lastName : nil }
            .accessibilityLabel(Text(memina: title))
            .accessibilityIdentifier(kind == .firstName ? "account-first-name" : "account-last-name")
    }

    // Vertical fields keep long names visible; Return still means Next / Done.
    private func nameBinding(_ value: Binding<String>, kind: Field) -> Binding<String> {
        Binding(get: { value.wrappedValue }, set: { updated in
            if updated.contains(where: \.isNewline) {
                value.wrappedValue = updated.filter { !$0.isNewline }
                focusedField = kind == .firstName ? .lastName : nil
            } else {
                value.wrappedValue = updated
            }
        })
    }

    private var saveBar: some View {
        let canSave = draft != store.profile && !isLoadingPhoto
        let cancel = Button("Cancel", action: cancelEditing)
            .buttonStyle(T3LoginButtonStyle(variant: .outline))
            .accessibilityIdentifier("account-cancel")
        let save = Button("Save changes", action: saveChanges)
            .buttonStyle(T3LoginButtonStyle())
            .disabled(!canSave).accessibilityLabel("Save changes").accessibilityIdentifier("account-save")
        return ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 12) {
                    cancel.fixedSize(horizontal: true, vertical: false)
                    save
                }
            }
            VStack(spacing: 8) { cancel; save }
        }
    }

    private func saveChanges() {
        focusedField = nil
        if store.save(draft) {
            draft = store.profile
            selectedPhoto = nil
            withAnimation(editingAnimation) { saved = true; isEditing = false }
            onSave()
        }
    }

    private func loadPhoto() async {
        guard let selectedPhoto else { isLoadingPhoto = false; return }
        isLoadingPhoto = true
        photoError = nil
        defer { if self.selectedPhoto == selectedPhoto { isLoadingPhoto = false } }
        do {
            guard let data = try await selectedPhoto.loadTransferable(type: Data.self) else {
                throw AccountPhotoLoader.PhotoError.unreadable
            }
            let photo = try await AccountPhotoLoader.shared.prepare(data)
            guard !Task.isCancelled else { return }
            draft.photoData = photo
        } catch {
            guard !Task.isCancelled else { return }
            photoError = String(memina: "Could not load this photo\nChoose another image")
        }
    }
}
