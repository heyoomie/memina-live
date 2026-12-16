import SwiftUI

#if DEBUG
private struct PersonEditorPreview: View {
    @State private var store = PeopleStore(isDemo: true)
    @State private var session = AppSession.canvas()
    @State private var presented = true

    var body: some View {
        MeminaNavigationCanvas(session: session, stage: .init(initialTab: .people))
            .bandSheet(isPresented: $presented) {
                if let person = store.people.first {
                    PersonEditorView(target: .person(person), store: store)
                }
            }
    }
}

#Preview("Edit light") { PersonEditorPreview() }
#Preview("Edit dark") { PersonEditorPreview().preferredColorScheme(.dark) }
#Preview("Edit large") { PersonEditorPreview().environment(\.dynamicTypeSize, .accessibility2) }
#endif
