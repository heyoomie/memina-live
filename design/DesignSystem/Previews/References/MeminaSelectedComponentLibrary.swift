#if DEBUG
import SwiftUI

/// Stable reference numbers link the component catalogue and motion previews.
struct MeminaSelectedComponentLibrary: View {
    struct Entry: Identifiable {
        let id: Int
        let title: String
    }
    static let entries: [Entry] = [
        .init(id: 2, title: "Meaningful success"), .init(id: 6, title: "Save status"),
        .init(id: 8, title: "Time wheels"), .init(id: 13, title: "Morphing actions"),
        .init(id: 24, title: "Findings panel"), .init(id: 25, title: "Shared search"),
        .init(id: 29, title: "Field feedback"), .init(id: 38, title: "Conversation timeline"),
        .init(id: 39, title: "Audio quote"), .init(id: 43, title: "Speaker channels"),
        .init(id: 61, title: "Personal greeting"), .init(id: 66, title: "Day highlights"),
        .init(id: 69, title: "Memory empty state"), .init(id: 74, title: "Onboarding window"),
        .init(id: 75, title: "Memory archive"), .init(id: 78, title: "Brand introduction"),
        .init(id: 80, title: "Paged footer"), .init(id: 90, title: "Collapsing header")
    ]
    @State private var selected: Int?
    @State private var still = false
    @State private var large = false
    @Environment(\.meminaPieceReduceMotion) private var systemStill
    init(initial: Int? = nil) { _selected = State(initialValue: initial) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                if selected != nil {
                    Button { selected = nil } label: {
                        MeminaPieceIcon("chevron-left").frame(width: 44, height: 44)
                    }.accessibilityLabel("All selected components").accessibilityIdentifier("selected-library-back")
                }
                Text(Self.entries.first { $0.id == selected }?.title ?? "Selected components")
                    .font(MeminaPieceFont.title3).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("selected-library-title")
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).padding(.top, 12)
            HStack(spacing: 8) {
                preference("Reduce motion", active: still || systemStill, id: "selected-library-still") { still.toggle() }
                preference("Large text", active: large, id: "selected-library-large") { large.toggle() }
            }.padding(.horizontal, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let selected {
                        Self.study(selected)
                            .environment(\.meminaPieceReduceMotion, still || systemStill)
                            .environment(\.dynamicTypeSize, large ? .accessibility2 : .large)
                            .id(selected).accessibilityIdentifier("selected-library-study")
                    } else {
                        ForEach(Self.entries) { entry in
                            Button { selected = entry.id } label: {
                                HStack(spacing: 12) {
                                    Text(String(entry.id)).font(MeminaPieceFont.caption)
                                        .foregroundStyle(MeminaPieceTheme.muted).frame(width: 28, alignment: .leading)
                                    Text(entry.title).font(MeminaPieceFont.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 12)
                                    MeminaPieceIcon("chevron-right", size: 16)
                                }.padding(.horizontal, 16).padding(.vertical, 12)
                                    .frame(minHeight: 52).background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                            }.accessibilityIdentifier("selected-library-\(entry.id)")
                        }
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }.accessibilityIdentifier("selected-library-scroll")
        }.foregroundStyle(MeminaPieceTheme.text).background(MeminaPieceTheme.background)
            .buttonStyle(MeminaSoftPressStyle()).preferredColorScheme(.dark)
    }
    private func preference(_ label: String, active: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(MeminaPieceFont.caption).padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(active ? MeminaPieceTheme.ink : MeminaPieceTheme.text)
                .background(active ? MeminaPieceTheme.ice : MeminaPieceTheme.control, in: RoundedRectangle(cornerRadius: 12))
        }.accessibilityValue(active ? "On" : "Off").accessibilityIdentifier(id)
    }
    @ViewBuilder static func study(_ number: Int) -> some View {
        switch number {
        case 6, 25, 29, 13, 24, 80: MeminaSelectedControlsStudy(number: number)
        case 2, 8, 66, 69: MeminaSelectedPhysicalStudy(number: number)
        case 61, 74, 75, 78, 90: MeminaSelectedScenesStudy(number: number)
        case 38, 39, 43: MeminaSelectedAudioStudy(number: number)
        default: EmptyView()
        }
    }
}

#Preview("Selected motion library") { MeminaSelectedComponentLibrary() }
#Preview("Selected search motion") { MeminaSelectedComponentLibrary(initial: 25) }
#endif
