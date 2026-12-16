import SwiftUI

// Old raw values remain readable for storage compatibility; the app is dark only.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var colorScheme: ColorScheme? { .dark }
    var title: String { String(memina: "Dark") }
}

