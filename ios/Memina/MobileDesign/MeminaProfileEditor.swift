import SwiftUI
import PhotosUI

struct MeminaProfileEditor: View {
    let store: AccountStore
    let people: PeopleStore
    @State private var editor: ProfileEditEntry?
    @State private var panelHeight: CGFloat = 328
    @State private var saves = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ProfileIdentity(profile: store.profile, openPhoto: { editor = .photo }, edit: { editor = .name })
                if let message = store.errorMessage, editor == nil { profileError(message) }
                MeminaProfileSections(people: people)
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 32)
        }
        .accessibilityIdentifier("profile-scroll")
        .scrollIndicators(.hidden)
        .foregroundStyle(T3LoginTheme.text)
        .tint(T3LoginTheme.primary)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .accessibilityHidden(editor != nil)
        .bandSheet(item: $editor, onDismiss: store.dismissIdentityValidationError,
                   compactHeight: panelHeight, attached: true) { entry in
            ProfileEditPanel(store: store, entry: entry, height: $panelHeight) { saves += 1 }
        }
        .sensoryFeedback(.success, trigger: saves)
    }
}

private enum ProfileEditEntry: Identifiable {
    case name, photo
    var id: Self { self }
}

private struct ProfileIdentity: View {
    let profile: AccountProfile
    let openPhoto: () -> Void
    let edit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let avatarSize: CGFloat = 64

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button(action: openPhoto) {
                T3HomeAvatar(recipe: profile.avatar, photoData: profile.photoData, size: avatarSize,
                             radius: MeminaMobileCorners.container)
                    .accessibilityHidden(true)
            }
            .buttonStyle(T3HomeControlStyle(opensPopup: true, radius: MeminaMobileCorners.container))
            .accessibilityLabel(profile.photoData == nil ? "Add profile photo" : "Change profile photo")
            .accessibilityIdentifier("profile-avatar")
            VStack(alignment: .leading, spacing: 0) {
                Text(profile.fullName.isEmpty ? String(memina: "Your name") : profile.fullName)
                    .meminaText(.screenTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("profile-name")
                Spacer(minLength: 0)
                Button(action: edit) {
                    HStack(spacing: 6) {
                        T3LoginIcon(name: "pencil", size: 15)
                        Text("Edit").meminaText(.button).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(T3LoginTheme.muted)
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityLabel("Edit profile")
                .accessibilityIdentifier("profile-edit")
                .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -6)
            }
            .frame(maxWidth: .infinity, minHeight: avatarSize, alignment: .topLeading)
        }
    }
}

private func profileError(_ message: String) -> some View {
    Text(message).meminaText(.secondary).foregroundStyle(T3LoginTheme.error)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("account-error")
}

private struct ProfileEditPanel: View {
    let store: AccountStore
    let entry: ProfileEditEntry
    @Binding var height: CGFloat
    let onSave: () -> Void
    @BandDismiss private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: AccountProfile
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var isLoadingPhoto = false
    @State private var photoError: String?
    @State private var started = false
    @FocusState private var focusedField: Field?
    private enum Field: Hashable { case firstName, lastName }

    init(store: AccountStore, entry: ProfileEditEntry, height: Binding<CGFloat>, onSave: @escaping () -> Void) {
        self.store = store
        self.entry = entry
        _height = height
        self.onSave = onSave
        _draft = State(initialValue: store.profile)
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    photoInput
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                    layout {
                        field("First name", text: $draft.firstName, kind: .firstName)
                        field("Last name", text: $draft.lastName, kind: .lastName)
                    }
                    if let message = photoError ?? store.errorMessage { profileError(message) }
                    saveBar
                }
                .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 16)
            }
            .accessibilityIdentifier("profile-editor-scroll")
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, measured in
                height = measured
            }
            .onChange(of: focusedField) { _, field in
                if let field { scroll.scrollTo(field, anchor: .center) }
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .bandInteractiveDismissDisabled(draft != store.profile || isLoadingPhoto)
        .photosPicker(isPresented: $showsPhotoPicker, selection: $selectedPhoto, matching: .images)
        .task {
            // Returning from Photos must not reopen the picker or steal keyboard focus.
            guard !started else { return }
            started = true
            await Task.yield()
            switch entry {
            case .name: focusedField = .firstName
            case .photo: openPhotoPicker()
            }
        }
        .task(id: selectedPhoto) { await loadPhoto() }
        .onChange(of: store.profile.languages) { _, languages in draft.languages = languages }
    }

    private var photoInput: some View {
        let shape = MeminaSquircle(cornerRadius: MeminaMobileCorners.container)
        return ZStack(alignment: .topTrailing) {
            Button(action: openPhotoPicker) {
                VStack(spacing: 8) {
                    if isLoadingPhoto {
                        MeminaProgressMessage(title: String(memina: "Adding photo"))
                    } else if let photo = draft.photoData {
                        T3HomeAvatar(recipe: draft.avatar, photoData: photo, size: 76,
                                     radius: MeminaMobileCorners.container)
                        HStack(spacing: 6) {
                            T3LoginIcon(name: "camera", size: 16)
                            Text("Change photo")
                        }
                    } else {
                        Text(memina: LocalizedStringResource("Tap here to add a photo", table: "MiProfile"))
                    }
                }
                .meminaText(.button)
                .foregroundStyle(T3LoginTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 136)
                .contentShape(.rect)
                .overlay {
                    shape.strokeBorder(T3LoginTheme.muted.opacity(0.55),
                                       style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 5]))
                        .allowsHitTesting(false)
                }
            }
            .buttonStyle(T3HomeControlStyle(opensPopup: true, panelShape: shape))
            .accessibilityIdentifier("account-photo")
            if draft.photoData != nil && !isLoadingPhoto {
                Button {
                    selectedPhoto = nil
                    draft.photoData = nil
                    photoError = nil
                } label: {
                    T3LoginIcon(name: "x", size: 18)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(T3HomeControlStyle.disclosure)
                .accessibilityLabel("Remove photo")
                .accessibilityIdentifier("account-use-gradient")
            }
        }
        .disabled(isLoadingPhoto)
    }

    private func openPhotoPicker() {
        focusedField = nil
        showsPhotoPicker = true
    }

    private func cancelEditing() {
        focusedField = nil
        dismiss()
    }

    private func field(_ title: LocalizedStringResource, text: Binding<String>, kind: Field) -> some View {
        T3LoginField(label: title, focused: focusedField == kind, error: nil, messages: [],
                     messageIdentifier: "account-field-error", reservesMessageSpace: false, focus: { focusedField = kind }) {
            nameInput(title, text: text, kind: kind)
        }.frame(maxWidth: .infinity, alignment: .leading).id(kind)
    }

    private func nameInput(_ title: LocalizedStringResource, text: Binding<String>, kind: Field) -> some View {
        TextField("", text: nameBinding(text), axis: .horizontal)
            .lineLimit(1).padding(.vertical, 8)
            .meminaText(.body).textFieldStyle(.plain).foregroundStyle(T3LoginTheme.text)
            .textContentType(kind == .firstName ? .givenName : .familyName)
            .textInputAutocapitalization(.words).autocorrectionDisabled()
            .focused($focusedField, equals: kind)
            .submitLabel(kind == .firstName ? .next : .done)
            .onSubmit { focusedField = kind == .firstName ? .lastName : nil }
            .accessibilityLabel(Text(memina: title))
            .accessibilityIdentifier(kind == .firstName ? "account-first-name" : "account-last-name")
    }

    // Pasted line breaks must not become part of the stored name.
    private func nameBinding(_ value: Binding<String>) -> Binding<String> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.filter { !$0.isNewline } })
    }

    private var saveBar: some View {
        let canSave = draft != store.profile && !isLoadingPhoto
        let cancel = Button("Cancel", action: cancelEditing)
            .buttonStyle(T3LoginButtonStyle(variant: .ghost))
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
            onSave()
            dismiss()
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
