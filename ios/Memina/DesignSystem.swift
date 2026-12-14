import SwiftUI

/// Compatibility palette. Interface surfaces share the MDS source of truth.
enum Palette {
    static var background: Color { MeminaDesignAppearance.color(\.page) }
    static var surface: Color { MeminaDesignAppearance.color(\.surface) }
    static var secondarySurface: Color { MeminaDesignAppearance.color(\.raised) }
    static var inset: Color { MeminaDesignAppearance.color(\.page) }
    static var control: Color { MeminaDesignAppearance.color(\.surface2) }
    static var ink: Color { MeminaDesignAppearance.color(\.text) }
    static var muted: Color { MeminaDesignAppearance.color(\.secondary) }
    static var line: Color { MeminaDesignAppearance.color(\.line) }
    static var accent: Color { ink }
    static var primary: Color { MeminaDesignAppearance.color(\.accent) }
    static var primaryInk: Color { MeminaDesignAppearance.color(\.onAccent) }
    static var brand: Color { MeminaAppearance.brand }
    static var ice: Color { MeminaAppearance.accent }
    static let violet = Color(hex: 0xA895FF)
    static let rose = Color(hex: 0xEC82C7)
    static let mint = Color(hex: 0x66DAB5)
    static let favorite = Color(hex: 0xF1C75B)
    static let dataBlue = Color(hex: 0x348DC4)
    static var destructive: Color { MeminaDesignAppearance.color(\.danger) }
}

enum Copy {
    /// Approved punctuation for app-written copy and messages: sentence periods become line breaks,
    /// dashes and separator dots become commas, ellipses go. Dots inside addresses, versions,
    /// initials and numbers stay. User and server content (titles, summaries, quotes, names)
    /// is shown verbatim and never goes through this.
    nonisolated static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "[ \\t]*[—–·][ \\t]*", with: ", ", options: .regularExpression)
            .replacingOccurrences(of: "[ \\t]*(…|\\.\\.\\.)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?<=[^\\s.])\\.[ \\t]+(?=\\p{Lu}|\\d)", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\.(?=[ \\t]*(\\n|$))", with: "", options: .regularExpression)
    }
}

enum SurfaceMetrics {
    static let cardRadius = MeminaMobileCorners.container
}
