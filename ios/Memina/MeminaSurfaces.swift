import SwiftUI

struct MeminaAppHeader: View {
    var close: (() -> Void)? = nil
    @Environment(AppSession.self) private var session
    @Environment(\.bandIsVisible) private var isVisible
    @State private var showsAccount = false
    var body: some View {
        Group {
            if isVisible { header }
        }
        .navigationDestination(isPresented: $showsAccount) {
            AccountView(store: session.account)
        }
    }

    private var header: some View {
        HStack {
            Spacer()
            Button { showsAccount = true } label: {
                PersonAvatar(recipe: session.account.profile.avatar,
                    photoData: session.account.profile.photoData, size: 38)
                    .frame(width: 44, height: 44)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PeoplePressStyle())
            .accessibilityLabel("Your profile")
            .accessibilityIdentifier("memina-account")
            if let close {
                BandCloseButton(action: close)
                    .accessibilityIdentifier("chat-close")
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
        .background(Palette.background)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isVisible)
        .allowsHitTesting(isVisible)
    }
}

extension View {
    func meminaRootHeader() -> some View {
        meminaLibraryHeader()
    }
}

/// The outer card and inset face share a corner center, as on the Home dashboard.
enum MeminaRim {
    static let outer = MeminaMobileCorners.largeContainer
    static let width: CGFloat = 4
    static let inner = MeminaMobileCorners.innerRadius(outerRadius: outer, inset: width)
}

extension View {
    func meminaRim() -> some View {
        let outline = RoundedRectangle(cornerRadius: MeminaRim.outer, style: .continuous)
        return background(MeminaT3.surface, in: .rect(cornerRadius: MeminaRim.inner))
            .padding(MeminaRim.width)
            .background(MeminaT3.control, in: outline)
            .overlay { outline.strokeBorder(MeminaT3.border).allowsHitTesting(false) }
    }
}
