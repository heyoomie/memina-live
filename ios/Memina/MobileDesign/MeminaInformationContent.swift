import Foundation
import Synchronization

/// Current implementation facts and practical instructions, not invented legal promises.
/// The guides are bundled copy in Resources/Content/memina-information-*.json, so the text
/// can be edited without touching Swift. English is the plain file, each other language has
/// its own beside it, such as memina-information-help-ru.json.
nonisolated enum MeminaInformationContent {
    static var privacy: MeminaInformationDocument { document("privacy") }
    static var help: MeminaInformationDocument { document("help") }
    static var about: MeminaInformationDocument { document("about") }

    /// Each guide is read once per language.
    private static let loaded = Mutex<[String: MeminaInformationDocument]>([:])

    private static func document(_ name: String) -> MeminaInformationDocument {
        let language = MeminaLanguage.shared.current
        let key = "\(name)-\(language.code)"
        if let document = loaded.withLock({ $0[key] }) { return document }
        let document = load(name, language: language)
        loaded.withLock { $0[key] = document }
        return document
    }

    static func load(_ name: String, language: MeminaAppLanguage = .english, bundle: Bundle = .main) -> MeminaInformationDocument {
        let suffix = language == .english ? "" : "-\(language.code)"
        guard let url = bundle.url(forResource: "memina-information-\(name)\(suffix)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(MeminaInformationDocument.self, from: data),
              !document.topics.isEmpty else {
            assertionFailure("The bundled \(name) guide is missing or unreadable")
            return MeminaInformationDocument(introduction: "", topics: [])
        }
        return document
    }
}
