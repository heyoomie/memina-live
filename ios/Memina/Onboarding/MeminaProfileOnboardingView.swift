import PhotosUI
import SwiftUI
import UIKit

/// The profile collects names, an optional photo, and summary preferences in the caller's draft.
struct MeminaProfileOnboardingView: View {
    @Binding var draft: MeminaOnboardingProfileDraft
    let back: () -> Void
    let continueOnboarding: () -> Void
    var exitPreview: (() -> Void)?

    @Environment(\.meminaPieceReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Field?
    @State private var submitted = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var loadingPhoto = false
    @State private var photoError: String?
    @State private var photo: UIImage?
    @State private var editing: Editor?
    @State private var zoneQuery = ""
    private enum Field: Hashable { case firstName, lastName }
    private enum Editor: Hashable { case summary, zone }
    private let accent = T3LoginTheme.primary
    private let sectionLabelFont = MeminaTextStyle(.section)
    private var motion: Animation? { still ? nil : T3LoginTheme.transition }
    private var canContinue: Bool { draft.isFilled }

    var body: some View {
        ScrollViewReader { scroll in
            VStack(spacing: 0) {
                MeminaOnboardingHeader(backLabel: exitPreview == nil ? "Back to account entry" : "Back",
                                       backIdentifier: "profile-onboarding-back",
                                       back: { focused = nil; back() }, step: 2)
                if !typeSize.isAccessibilitySize { heading }
                GeometryReader { viewport in
                    ScrollView {
                        VStack(spacing: 0) {
                            if typeSize.isAccessibilitySize { heading }
                            VStack(alignment: .leading, spacing: 24) {
                                form
                                summarySettings
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            Spacer(minLength: 0)
                            actions(scroll: scroll)
                        }
                        .frame(minHeight: viewport.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("profile-onboarding-scroll")
                    .onChange(of: focused) { _, field in
                        guard let field else { return }
                        withAnimation(motion) {
                            editing = nil
                            scroll.scrollTo(field)
                        }
                    }
                    .onChange(of: editing) { _, editor in
                        guard let editor else { return }
                        withAnimation(motion) { scroll.scrollTo(editor, anchor: .center) }
                    }
                    .onChange(of: viewport.size.height) { oldHeight, height in
                        guard height < oldHeight else { return }
                        withAnimation(motion) {
                            if let focused {
                                scroll.scrollTo(focused)
                            } else if editing == .zone {
                                // Leave room for results beneath the search field when the keyboard appears.
                                scroll.scrollTo(Editor.zone, anchor: .top)
                            } else if editing == .summary {
                                scroll.scrollTo(Editor.summary)
                            }
                        }
                    }
                }
            }
        }
        .background(T3LoginTheme.background.ignoresSafeArea())
        .foregroundStyle(T3LoginTheme.text)
        .tint(accent)
        .photosPicker(isPresented: $showsPhotoPicker, selection: $selectedPhoto, matching: .images)
        .task(id: selectedPhoto) { await loadPhoto() }
        .task { if photo == nil, let data = draft.photoData { photo = UIImage(data: data) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-onboarding")
    }

    private var heading: some View {
        Text("A little about you")
            .meminaText(.screenTitle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("profile-onboarding-heading")
            .padding(.horizontal, 24)
            .padding(.top, 20).padding(.bottom, 12)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                photoRow
                if let photoError {
                    Text(photoError).meminaText(.caption)
                        .foregroundStyle(T3LoginTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile-onboarding-photo-error")
                }
            }
            // Both names share one row; accessibility sizes stack them so neither is cut.
            let row = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            row {
                nameField("First name", field: .firstName, text: $draft.firstName,
                          error: submitted ? draft.firstNameError : nil)
                    .id(Field.firstName)
                nameField("Last name", field: .lastName, text: $draft.lastName,
                          error: submitted ? draft.lastNameError : nil)
                    .id(Field.lastName)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-onboarding-form")
    }

    // MARK: Photo

    private var photoRow: some View {
        HStack(alignment: .top, spacing: 14) {
            Button { focused = nil; showsPhotoPicker = true } label: {
                HStack(alignment: .bottom, spacing: 14) {
                    avatar
                    VStack(alignment: .leading, spacing: 12) {
                        if let displayName {
                            Text(verbatim: displayName)
                                .meminaText(.rowTitle)
                                .fixedSize(horizontal: false, vertical: true)
                                .transition(.opacity)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                T3LoginIcon(name: "paperclip", size: 16)
                                Text(draft.photoData == nil ? "Add a photo" : "Change photo")
                            }
                            .meminaText(.button)
                            .foregroundStyle(accent)
                            if photoError != nil {
                                Text("Try another")
                                    .meminaText(.button)
                                    .foregroundStyle(T3LoginTheme.error)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(T3OnboardingRowStyle())
            .disabled(loadingPhoto)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draft.photoData == nil ? "Add a photo" : "Change photo")
            .accessibilityValue(photoError ?? (loadingPhoto ? String(memina: "Adding photo") : displayName ?? ""))
            .accessibilityIdentifier("profile-onboarding-photo")
            if draft.photoData != nil {
                Button("Remove") {
                    selectedPhoto = nil; draft.photoData = nil; photo = nil; photoError = nil
                }
                .meminaText(.button)
                .foregroundStyle(T3LoginTheme.muted)
                .frame(minHeight: 44, alignment: .bottom)
                .contentShape(.rect)
                .buttonStyle(T3OnboardingRowStyle())
                .accessibilityLabel("Remove photo")
                .accessibilityIdentifier("profile-onboarding-photo-remove")
                .frame(minHeight: 64, alignment: .bottom)
            }
        }
        .animation(motion, value: displayName == nil)
    }

    /// The first and last name as they are typed; nil until either has a letter.
    private var displayName: String? {
        let name = [draft.firstName, draft.lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    /// A rounded square like the fields under it.
    private var avatar: some View {
        let shape = RoundedRectangle(cornerRadius: MeminaMobileCorners.control, style: .continuous)
        return ZStack {
            shape.fill(T3LoginTheme.input.opacity(0.32))
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                T3LoginIcon(name: "photo", size: 24).foregroundStyle(T3LoginTheme.muted)
            }
            if loadingPhoto {
                shape.fill(.black.opacity(0.35))
                T3OnboardingLoader(size: 18)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(shape)
        .overlay { shape.strokeBorder(T3LoginTheme.control, lineWidth: 1) }
        .accessibilityHidden(true)
    }

    // MARK: Summary settings

    private var summarySettings: some View {
        VStack(alignment: .leading, spacing: 24) {
            group("Day summary") {
                T3OnboardingTimeRow(icon: "content-summary", title: "Send my summary at", minutes: $draft.summaryMinutes,
                              expanded: editing == .summary, toggle: { toggle(.summary) },
                              identifier: "setup-time-summary")
                    .id(Editor.summary)
            }
            group("Time zone") {
                zone.id(Editor.zone)
            }
        }
    }

    private var zone: some View {
        let inset: CGFloat = 10
        let radius = MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: inset)
        let currentCity = draft.city.displayName(in: draft.appLanguage)
        return VStack(alignment: .leading, spacing: 0) {
            Button { toggle(.zone) } label: {
                T3OnboardingSettingLine(icon: "world", title: .verbatim(currentCity)) {
                    Text(MeminaClock.offset(draft.city.zone))
                }
            }
            .buttonStyle(T3OnboardingRowStyle(radius: MeminaMobileCorners.container))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Time zone")
            .accessibilityValue("\(currentCity), \(MeminaClock.offset(draft.city.zone))")
            .accessibilityHint(editing == .zone ? "Closes the city search" : "Opens the city search")
            .accessibilityIdentifier("setup-zone")
            if editing == .zone {
                let results = MeminaCity.search(zoneQuery)
                VStack(spacing: 4) {
                    T3OnboardingSearch(query: $zoneQuery, radius: radius)
                        .accessibilityIdentifier("setup-zone-search")
                    if !zoneQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       results.isEmpty {
                        MeminaEmptyLookup(title: Text("No cities found", tableName: "MeminaEntry"), query: $zoneQuery)
                            .accessibilityIdentifier("setup-zone-empty")
                    }
                    ForEach(results, id: \.self) { city in
                        Button {
                            draft.city = city
                            withAnimation(motion) { editing = nil; zoneQuery = "" }
                        } label: {
                            HStack {
                                Text(verbatim: city.displayName(in: draft.appLanguage))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(MeminaClock.offset(city.zone)).foregroundStyle(T3LoginTheme.muted)
                            }
                            .meminaText(.secondary)
                            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(T3OnboardingRowStyle(radius: radius))
                    }
                }
                .padding(.horizontal, inset).padding(.bottom, inset)
                .transition(.opacity)
            }
        }
        .t3OnboardingCard(open: editing == .zone)
    }

    private func toggle(_ editor: Editor) {
        focused = nil
        withAnimation(motion) {
            editing = editing == editor ? nil : editor
            zoneQuery = ""
        }
    }

    private func group<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(memina: title).modifier(sectionLabelFont)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8, content: content)
        }
    }

    // MARK: Actions

    private func actions(scroll: ScrollViewProxy) -> some View {
        // Actions follow the fields in the scroll view, including when a list expands.
        VStack(spacing: 4) {
            #if DEBUG
            if let exitPreview {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        previewActions(exitPreview: exitPreview)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 4) {
                        previewActions(exitPreview: exitPreview)
                    }
                }
                .buttonStyle(T3LoginButtonStyle(variant: .link, expands: false))
            }
            #endif
            Button { submit(scroll: scroll) } label: {
                Text("Continue")
            }
            .buttonStyle(T3LoginButtonStyle(variant: .primary))
            .disabled(!canContinue)
            .animation(motion, value: canContinue)
            .accessibilityHint(canContinue ? "" : "Enter your first and last name")
            .accessibilityIdentifier("profile-onboarding-continue")
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    #if DEBUG
    @ViewBuilder private func previewActions(exitPreview: @escaping () -> Void) -> some View {
        Button { focused = nil; exitPreview() } label: {
            Text("Exit preview")
        }
        .accessibilityIdentifier("profile-onboarding-exit")
        Button { focused = nil; continueOnboarding() } label: {
            Text("Skip", tableName: "MeminaEntry")
        }
        .accessibilityIdentifier("profile-onboarding-skip")
    }
    #endif

    private func nameField(_ title: LocalizedStringResource, field: Field, text: Binding<String>,
                           error: String?) -> some View {
        T3LoginField(label: title, focused: focused == field, error: error,
                           messages: [field == .firstName ? MeminaOnboardingProfileDraft.firstNameMessage
                                                          : MeminaOnboardingProfileDraft.lastNameMessage,
                                      MeminaOnboardingProfileDraft.nameLimitMessage],
                           messageIdentifier: field == .firstName ? "onboarding-first-name-error" : "onboarding-last-name-error",
                           reservesMessageSpace: false,
                           highlightsLabelOnFocus: true,
                           labelFont: sectionLabelFont,
                           focus: { focused = field }) {
            TextField(String(memina: title), text: text, prompt: Text(verbatim: ""))
                .textContentType(field == .firstName ? .givenName : .familyName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(field == .firstName ? .next : .done)
                .focused($focused, equals: field)
                .onSubmit { focused = field == .firstName ? .lastName : nil }
                .meminaText(.body).textFieldStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(memina: title))
                .accessibilityHint("Required")
                .accessibilityIdentifier(field == .firstName ? "onboarding-first-name" : "onboarding-last-name")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func submit(scroll: ScrollViewProxy) {
        guard canContinue else { return }
        submitted = true
        guard draft.isValid else {
            let invalidField: Field = draft.firstNameError != nil ? .firstName : .lastName
            if focused != nil {
                focused = invalidField
            }
            withAnimation(motion) {
                editing = nil
                scroll.scrollTo(invalidField, anchor: .center)
            }
            return
        }
        focused = nil
        draft = draft.normalized
        continueOnboarding()
    }

    private func loadPhoto() async {
        guard let selectedPhoto else { loadingPhoto = false; return }
        loadingPhoto = true
        photoError = nil
        defer { if self.selectedPhoto == selectedPhoto { loadingPhoto = false } }
        do {
            guard let data = try await selectedPhoto.loadTransferable(type: Data.self) else {
                throw AccountPhotoLoader.PhotoError.unreadable
            }
            let prepared = try await AccountPhotoLoader.shared.prepare(data)
            guard !Task.isCancelled else { return }
            draft.photoData = prepared
            photo = UIImage(data: prepared)
        } catch {
            guard !Task.isCancelled else { return }
            photoError = String(memina: "Could not load this photo, choose another")
        }
    }
}
