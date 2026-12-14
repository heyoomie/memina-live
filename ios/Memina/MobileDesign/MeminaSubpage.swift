import SwiftUI

struct MeminaSubpage<Content: View>: View {
    let title: String
    var backLabel = "Back"
    var contextTitle: String? = nil
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(spacing: 0) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 10))
            header {
                Button { dismiss() } label: { MeminaPieceIcon("arrow-left", size: 21, scales: false).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(backLabel).accessibilityIdentifier("library-back")
                Text(title).font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let contextTitle {
                    Text(contextTitle).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .accessibilityIdentifier("library-context-title")
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar).preference(key: BandDockHiddenPreference.self, value: true)
            .background(BandNavigationGestures().frame(width: 0, height: 0))
    }
}
