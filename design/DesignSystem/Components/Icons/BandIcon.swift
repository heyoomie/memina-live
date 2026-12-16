import SwiftUI

/// Render the same glyph for current and previously saved icon names.
struct BandIcon: View {
    let name: String
    private let baseSize: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    nonisolated init(_ name: String, size: CGFloat = 20) {
        self.name = name
        baseSize = size
    }

    var body: some View {
        Image(Self.asset(for: name))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: baseSize * min(scale, 1.6), height: baseSize * min(scale, 1.6))
            .overlay(alignment: .bottomTrailing) {
                if name == "mic.badge.plus" {
                    BandIcon("plus", size: baseSize * 0.48)
                        .padding(1).background(Palette.background, in: RoundedRectangle(cornerRadius: 3))
                        .offset(x: baseSize * 0.12, y: baseSize * 0.05)
                }
            }
            .accessibilityHidden(true)
    }

    static func asset(for name: String) -> String { BandIconCatalog.asset(for: name) }
}

extension Label where Title == Text, Icon == BandIcon {
    nonisolated init(_ title: String, bandIcon: String) {
        self.init { Text(title) } icon: { BandIcon(bandIcon) }
    }
}

extension Button where Label == SwiftUI.Label<Text, BandIcon> {
    init(_ title: String, bandIcon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, bandIcon: bandIcon) }
    }
}
