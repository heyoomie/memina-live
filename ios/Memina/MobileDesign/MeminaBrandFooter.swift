import SwiftUI

/// The last item in the profile's scroll content, never screen chrome.
/// Letterforms extend below the content bounds and are cropped only by the viewport.
struct MeminaBrandFooter: View {
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size.width * 0.265
            Text("Memina")
                .font(.custom("Sora-SemiBold", fixedSize: size))
                .tracking(-size * 0.065)
                .foregroundStyle(Color(hex: 0x292A28))
                .fixedSize()
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                .offset(y: -size * 0.20)
        }
        .aspectRatio(1 / 0.135, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
