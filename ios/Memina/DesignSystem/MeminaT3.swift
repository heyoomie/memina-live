import SwiftUI

/// Painted T3 Code dark palette shared by the iPhone shell, onboarding and compatibility roles.
enum MeminaT3 {
    static let background = Color.black
    static let text = Color(hex: 0xF5F5F5)
    static let muted = Color(hex: 0xA1A1A1)
    static let primaryHex: UInt = 0x346BF1
    static let primary = Color(hex: primaryHex)
    static let link = Color(hex: 0x51A2FF)
    static let success = Color(hex: 0x00D492)
    static let error = Color(hex: 0xFF6467)
    static let destructiveFill = Color(hex: 0xC10007)
    static let border = Color.white.opacity(0.08)
    static let input = Color.white.opacity(0.11)
    static let surface = Color(hex: 0x111111)
    static let raised = Color(hex: 0x1E1E1E)
    static let warning = Color(hex: 0xFFB900)
    static let control = Color.white.opacity(0.04)
    static let radius: CGFloat = 8
    static let transition = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.15)
}

/// Existing screen components use this name for the shared palette.
typealias T3LoginTheme = MeminaT3

extension View {
    func meminaPanel(radius: CGFloat = MeminaMobileCorners.container, fill: Color = MeminaT3.surface) -> some View {
        meminaPanel(shape: MeminaSquircle(cornerRadius: radius), fill: fill)
    }

    func meminaPanel(shape: MeminaSquircle, fill: Color = MeminaT3.surface) -> some View {
        containerShape(shape)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(MeminaT3.border).allowsHitTesting(false) }
    }
}
