import SwiftUI

/// Compatibility names use the same Sora roles as the iPhone screens.
nonisolated enum BandTextRole {
    case title, heading, body, bodyMedium, label, detail, detailAction
    case action, section, footnote, caption, captionStrong, badge, tab, profileName

    var role: MeminaTextRole {
        switch self {
        case .title, .profileName: .screenTitle
        case .heading, .section: .section
        case .body: .body
        case .bodyMedium: .item
        case .action, .detailAction: .button
        case .label, .tab: .navigation
        case .detail, .footnote: .secondary
        case .caption: .caption
        case .captionStrong, .badge: .counter
        }
    }

    var font: Font { role.font }
}

extension View {
    func bandFont(_ role: BandTextRole) -> some View { meminaText(role.role) }

    /// Own page chrome with native navigation underneath it.
    func bandNavigationTitle(_ title: String, isRoot: Bool = false) -> some View {
        bandPage(title, isRoot: isRoot) { EmptyView() }
    }
}

enum MeminaMobileType {
    case page, heading, item, body, action, metadata, caption

    var role: MeminaTextRole {
        switch self {
        case .page: .screenTitle
        case .heading: .section
        case .item: .item
        case .body: .body
        case .action: .button
        case .metadata: .secondary
        case .caption: .caption
        }
    }
}

extension View {
    func mobileType(_ role: MeminaMobileType) -> some View { meminaText(role.role) }
}
