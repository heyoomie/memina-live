import SwiftUI
import UIKit

/// iPhone text roles. Point sizes and line heights refer to the default Dynamic Type setting.
nonisolated enum MeminaTextRole: CaseIterable {
    case caption, counter, badge
    case segment, selectedSegment
    case secondary, planTitle, navigation, label, button
    case body, item, rowTitle
    case section, title, screenTitle, metric

    static func segment(selected: Bool) -> Self {
        selected ? .selectedSegment : .segment
    }

    private var metrics: (size: CGFloat, line: CGFloat, tracking: CGFloat, style: Font.TextStyle) {
        switch self {
        case .caption, .counter, .badge: (12, 15, 0, .caption)
        // The compact date and tab controls retain their original Sora size.
        case .segment, .selectedSegment: (13, 17, 0, .subheadline)
        case .navigation, .label, .button: (14, 18, 0, .subheadline)
        case .secondary, .planTitle: (14, 19, 0, .subheadline)
        case .item, .rowTitle: (16, 20, 0, .body)
        case .body: (16, 23, 0, .body)
        case .section: (18, 24, -0.18, .headline)
        case .title: (20, 26, -0.2, .title3)
        case .screenTitle: (24, 31, -0.48, .title2)
        case .metric: (44, 54, -1.5, .largeTitle)
        }
    }

    var size: CGFloat { metrics.size }
    var line: CGFloat { metrics.line }
    var tracking: CGFloat { metrics.tracking }
    var style: Font.TextStyle { metrics.style }
    var weight: Font.Weight {
        switch self {
        case .caption, .secondary, .body: .regular
        case .counter, .segment, .navigation, .planTitle, .item: .medium
        case .badge, .selectedSegment, .label, .rowTitle, .button, .section, .title, .screenTitle, .metric: .semibold
        }
    }

    /// For Text composition and APIs that take a Font rather than a View.
    var font: Font { MDSFont.text(size, relativeTo: style, weight: weight) }

    /// Measure once at the base size. The layout applies the same Dynamic Type scale as the label.
    @MainActor func labelWidth(_ text: String) -> CGFloat {
        let font = UIFont(name: MDSFont.name(weight), size: size)
            ?? .systemFont(ofSize: size, weight: .semibold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

struct MeminaTextStyle: ViewModifier {
    let role: MeminaTextRole
    @ScaledMetric private var size: CGFloat

    init(_ role: MeminaTextRole) {
        self.role = role
        _size = ScaledMetric(wrappedValue: role.size, relativeTo: role.style)
    }

    func body(content: Content) -> some View {
        let scale = size / role.size
        content
            .font(MDSFont.fixed(size, weight: role.weight))
            .tracking(role.tracking * scale)
            .lineHeight(.exact(points: role.line * scale))
    }
}

extension View {
    func meminaText(_ role: MeminaTextRole) -> some View {
        modifier(MeminaTextStyle(role))
    }

    /// Keep the original text, highlighting and selection. Apply to a single, self-sizing text view.
    func meminaBalancedLines(previewLimit: Int? = nil) -> some View {
        modifier(MeminaLineWrapping(previewLimit: previewLimit))
    }
}

/// Keep the native size and leading edge. Only shorten a line if SwiftUI can lay out
/// the same text without adding a line. Full paragraphs keep their natural measure.
private struct MeminaLineWrapping: ViewModifier {
    @Environment(\.lineLimit) private var limit
    let previewLimit: Int?

    func body(content: Content) -> some View {
        MeminaBalancedLines(limit: limit, previewLimit: previewLimit) { content }
    }
}

private struct MeminaBalancedLines: Layout {
    let limit: Int?
    let previewLimit: Int?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        let ideal = text.dimensions(in: .unspecified)
        let width = MeminaLineBalance.width(
            ideal: CGSize(width: ideal.width, height: ideal.height), available: bounds.size,
            hardBreaks: ideal[.lastTextBaseline] > ideal[.firstTextBaseline],
            limit: limit, previewLimit: previewLimit
        ) {
            text.sizeThatFits(.init(width: $0, height: nil))
        }
        let fitted = width < bounds.width ? ProposedViewSize(width: width, height: nil) : proposal
        text.place(at: bounds.origin, anchor: .topLeading, proposal: fitted)
    }
}

nonisolated enum MeminaLineBalance {
    static func width(ideal: CGSize, available: CGSize, hardBreaks: Bool = false,
                      limit: Int? = nil, previewLimit: Int? = nil, measure: (CGFloat) -> CGSize) -> CGFloat {
        let width = available.width
        guard !hardBreaks, width > 0, ideal.width > width, ideal.height > 0 else { return width }
        let lines = (available.height / ideal.height).rounded()
        guard lines == 2 || lines == 3 else { return width }
        // A capped measurement cannot tell truncation from a successful fit.
        if let limit, lines >= CGFloat(limit) { return width }
        // A preview clips the full text after layout. Never move a word below the visible rows.
        if let previewLimit, lines > CGFloat(previewLimit) { return width }
        // Leave room for whole words. Use at most two extra measurements for short, uneven lines.
        let target = ceil(max(width * 0.72, ideal.width / lines * 1.08))
        guard target < width * 0.94 else { return width }
        for candidate in [target, ceil((target + width) / 2)] {
            let size = measure(candidate)
            if size.height <= available.height, size.width <= candidate { return candidate }
        }
        return width
    }
}

/// T3 artwork follows the adjacent Sora role, including the first baseline of a multiline label.
struct MeminaInlineIcon: View {
    let name: String
    private let role: MeminaTextRole
    @ScaledMetric private var pointSize: CGFloat

    init(_ name: String, beside role: MeminaTextRole = .counter) {
        self.name = name
        self.role = role
        _pointSize = ScaledMetric(wrappedValue: role.size, relativeTo: role.style)
    }

    var body: some View {
        let height = UIFont(name: MDSFont.name(role.weight), size: pointSize)?.capHeight ?? pointSize * 0.72
        let side = pointSize * (role.size + 1) / role.size
        T3LoginIcon(name: name, size: side)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + height / 2 }
    }
}
