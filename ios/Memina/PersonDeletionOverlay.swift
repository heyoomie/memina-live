import SwiftUI

struct PersonDeletionOverlay: View {
    let person: PersonProfile
    var isDeleting = false
    var errorMessage: String?
    var cancel: () -> Void
    var confirm: () -> Void
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var crumble = MeminaHoldCrumble()
    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { if !isDeleting { cancel() } }.accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel.fixedSize(horizontal: false, vertical: true)
                ScrollView { panel }
            }.frame(maxWidth: 390).padding(20)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { if !isDeleting { cancel() } }
        }.ignoresSafeArea(.keyboard).onAppear { titleFocused = true }
            // A deletion that fails after the hold brings the words back.
            .onChange(of: errorMessage) { _, error in if error != nil { crumble.release(at: ProcessInfo.processInfo.systemUptime) } }
    }
    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    PersonAvatar(recipe: person.avatar, photoData: person.photoData, size: 44).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Delete person").meminaText(.section).accessibilityFocused($titleFocused).accessibilityAddTraits(.isHeader)
                        Text(person.fullName).meminaText(.item).foregroundStyle(MeminaPieceTheme.muted)
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Text("Profile and saved voice will be removed\nYour talks stay saved")
                    .meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
            }.meminaHoldCrumble(crumble)
            if let errorMessage { Text(Copy.clean(errorMessage)).meminaText(.caption).accessibilityIdentifier("person-delete-error") }
            // Red marks the one action here that removes data
            MeminaHoldToConfirm(title: String(memina: "Hold to delete"), icon: "trash", committedTitle: String(memina: "Removed"), tint: MeminaPieceTheme.error, crumble: crumble, action: confirm)
                .disabled(isDeleting).accessibilityIdentifier("confirm-delete-person")
            Button("Keep person", action: cancel).meminaText(.button)
                .frame(maxWidth: .infinity, minHeight: 44).buttonStyle(MeminaSoftPressStyle())
                .disabled(isDeleting).accessibilityIdentifier("cancel-delete-person")
        }.padding(20).foregroundStyle(MeminaPieceTheme.text)
            .meminaPanel(radius: MeminaMobileCorners.largeContainer)
    }
}
