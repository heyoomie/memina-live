import SwiftUI
import UIKit

struct AccountView: View {
    @Environment(AppSession.self) private var session
    @Bindable var store: AccountStore
    var people: PeopleStore? = nil
    var backLabel = String(memina: "Back")
    var backIdentifier = "profile-back"
    var titleIdentifier = "profile-page-title"

    var body: some View {
        VStack(spacing: 0) {
            MeminaProfilePageHeader(backLabel: backLabel, backIdentifier: backIdentifier,
                                    titleIdentifier: titleIdentifier)
            MeminaProfileEditor(store: store, people: people ?? session.people)
        }
        .foregroundStyle(T3LoginTheme.text)
        .background(T3LoginTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
    }
}

/// The same compact title and optical arrow alignment as the adopted band page.
private struct MeminaProfilePageHeader: View {
    let backLabel: String
    let backIdentifier: String
    let titleIdentifier: String
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .title3) private var titlePointSize = MeminaTextRole.title.size

    var body: some View {
        let capHeight = (UIFont(name: MDSFont.name(.semibold), size: titlePointSize)?.capHeight ?? titlePointSize)
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                MeminaNavigationArrow.back
                    .offset(y: -0.5).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel(Text(verbatim: backLabel))
            .accessibilityIdentifier(backIdentifier)
            Text("Your profile").meminaText(.title)
                .fixedSize(horizontal: false, vertical: true)
                .alignmentGuide(VerticalAlignment.center) { dimensions in
                    dimensions[.firstTextBaseline] - capHeight / 2
                }
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleIdentifier)
            Spacer(minLength: 0)
        }
        .meminaPageHeaderInsets()
    }
}

#if DEBUG
#Preview("Your profile") {
    @Previewable @State var session: AppSession = {
        let value = AppSession(kind: .canvas)
        value.livePeople.replaceExamples(with: ProfileDemo.make(now: .now))
        return value
    }()
    NavigationStack {
        AccountView(store: session.account)
    }.environment(session).preferredColorScheme(.dark)
}
#endif
