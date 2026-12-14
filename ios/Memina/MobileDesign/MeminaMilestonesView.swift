import SwiftUI

struct MeminaMilestonesView: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Milestones").meminaProfileSectionHeading()
                .accessibilityIdentifier("milestones-heading")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4),
                      spacing: 16) {
                ForEach(MeminaMilestone.all.indices, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: MeminaMobileCorners.control)
                        .strokeBorder(T3LoginTheme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .aspectRatio(1.15, contentMode: .fit)
                }
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("milestones-placeholders")
    }
}
