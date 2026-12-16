import Foundation
import Observation
import SwiftUI
import Synchronization

/// The interface language, chosen in onboarding or App settings. A change applies at once.
/// It is also written to the iOS per-app language, so Settings > memina > Language shows the same choice
/// and system prompts follow it after a relaunch; a choice made there is read back at launch.
/// Readable from any thread; a view that reads it is redrawn when it changes.
nonisolated final class MeminaLanguage: Observable, Sendable {
    static let shared: MeminaLanguage = {
        // Canvases, previews and tests switch the language for this launch only.
        MeminaLanguage(defaults: MeminaLaunchOptions.current.isIsolated ? nil : .standard)
    }()

    private let registrar = ObservationRegistrar()
    private let state: Mutex<MeminaAppLanguage>
    private nonisolated(unsafe) let defaults: UserDefaults?

    /// English to start with, whatever the iPhone language; a language chosen in memina
    /// or in Settings > memina > Language is read back at launch.
    init(defaults: UserDefaults?, launch: MeminaAppLanguage? = nil) {
        self.defaults = defaults
        state = Mutex(launch ?? Self.chosen() ?? .english)
    }

    /// The per-app choice only: a launch argument or the app's own defaults, never the iPhone's language list.
    private static func chosen() -> MeminaAppLanguage? {
        let standard = UserDefaults.standard
        let argument = standard.volatileDomain(forName: UserDefaults.argumentDomain)["AppleLanguages"]
        let stored = Bundle.main.bundleIdentifier.flatMap { standard.persistentDomain(forName: $0)?["AppleLanguages"] }
        guard let code = ((argument ?? stored) as? [String])?.first else { return nil }
        return MeminaAppLanguage.allCases.first { code == $0.code || code.hasPrefix($0.code + "-") }
    }

    var current: MeminaAppLanguage {
        get {
            registrar.access(self, keyPath: \.current)
            return state.withLock { $0 }
        }
        set {
            guard newValue != state.withLock({ $0 }) else { return }
            registrar.withMutation(of: self, keyPath: \.current) { state.withLock { $0 = newValue } }
            defaults?.set([newValue.code], forKey: "AppleLanguages")
        }
    }

    var locale: Locale { current.locale }
}

extension MeminaAppLanguage {
    /// Formatting follows the language; English keeps the US locale the app always used.
    nonisolated var locale: Locale {
        switch self {
        case .english: Locale(identifier: "en_US")
        case .russian: Locale(identifier: "ru_RU")
        case .spanish: Locale(identifier: "es_ES")
        case .german: Locale(identifier: "de_DE")
        case .french: Locale(identifier: "fr_FR")
        case .portuguese: Locale(identifier: "pt_PT")
        }
    }
}

extension String {
    /// A String Catalog entry in the app language, for text that leaves SwiftUI as a plain string.
    nonisolated init(memina resource: LocalizedStringResource) {
        self.init(memina: resource, in: MeminaLanguage.shared.current)
    }

    nonisolated init(memina resource: LocalizedStringResource, in language: MeminaAppLanguage) {
        var resource = resource
        resource.locale = language.locale
        self.init(localized: resource)
    }
}

extension LocalizedStringResource {
    /// Text that is already final, such as a name, a talk topic or a string resolved earlier.
    nonisolated static func verbatim(_ text: String) -> LocalizedStringResource {
        LocalizedStringResource("\(text)", comment: "Not translated: a name, topic or text resolved elsewhere.")
    }
}

extension Text {
    /// A String Catalog entry in the app language.
    init(memina resource: LocalizedStringResource) {
        self.init(verbatim: String(memina: resource))
    }
}

/// Formatting and SwiftUI's own catalog lookups follow the app language at once.
struct MeminaLanguageEnvironment: ViewModifier {
    @State private var language = MeminaLanguage.shared
    func body(content: Content) -> some View {
        content.environment(\.locale, language.locale)
    }
}
