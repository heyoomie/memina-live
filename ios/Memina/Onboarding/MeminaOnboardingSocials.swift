import SwiftUI

struct MeminaOnboardingSocials: View {
    @ScaledMetric(relativeTo: .caption) private var logoSize = 18

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(named: true)
            row(named: false)
        }
        .foregroundStyle(T3LoginTheme.text)
    }

    private func row(named: Bool) -> some View {
        HStack(spacing: 24) {
            destination("Telegram", url: URL(string: "https://t.me/meminaio")!,
                        asset: "MeminaSocialTelegram", size: logoSize, id: "signin-social-telegram", named: named)
            destination("memina.tech", url: URL(string: "https://memina.tech")!,
                        asset: "MeminaOnboardingBrandMark", size: logoSize * 4 / 3, id: "signin-social-website", named: named)
        }
    }

    private func destination(_ title: String, url: URL, asset: String, size: CGFloat, id: String, named: Bool) -> some View {
        Link(destination: url) {
            HStack(spacing: 6) {
                Image(asset).resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .accessibilityHidden(true)
                if named {
                    Text(verbatim: title)
                        .meminaText(.button)
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .frame(minWidth: 44, minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityIdentifier(id)
    }
}
