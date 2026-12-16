import SwiftUI

extension EnvironmentValues {
    /// Height of the floating dock under the visible root, or 0 while the root hides it.
    @Entry var bandDockHeight: CGFloat = 0
    /// False for tab roots that stay mounted behind the selected one; they skip drawing work.
    @Entry var bandIsVisible: Bool = true
    @Entry var openMeminaAssistant: () -> Void = {}
}

/// A root that shows a full-screen detail asks the shell to hide the dock.
struct BandDockHiddenPreference: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The four places of the product shell, in dock order.
enum AppTab: String, CaseIterable, Identifiable {
    case home, conversations, people, more

    var id: Self { self }
    /// In the app language.
    var title: String {
        switch self {
        case .home: String(memina: "Home")
        case .conversations: String(memina: "Talks")
        case .people: String(memina: "People")
        case .more: String(memina: "Settings")
        }
    }
}
