#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Observation

@Observable @MainActor final class MeminaLibraryScroll {
    var topRequest = 0
    func showTop() { topRequest += 1 }
}

nonisolated struct MeminaLibraryEntry: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case piece, study, button, reference }
    enum Group: String, CaseIterable, Identifiable, Sendable {
        case all, input, buttons, content, feedback, navigation, assistant, flows, motion
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .input: "Input"
            case .buttons: "Buttons"
            case .content: "Content"
            case .feedback: "Feedback"
            case .navigation: "Navigation"
            case .assistant: "Assistant"
            case .flows: "Flows"
            case .motion: "Motion"
            }
        }
    }
    let kind: Kind
    let key: String
    let title: String
    let detail: String
    let group: Group
    let icon: String
    var keywords = ""
    var id: String { "\(kind.rawValue)-\(key)" }
    func matches(_ query: String) -> Bool {
        let text = "\(title) \(detail) \(group.title) \(keywords)"
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

@MainActor enum MeminaLibraryCatalog {
    static var entries: [MeminaLibraryEntry] {
        let studies = MeminaComponentStudio.Study.allCases.map { study in
            MeminaLibraryEntry(kind: .study, key: study.rawValue, title: study.title,
                detail: study.detail, group: group(study), icon: study.icon, keywords: aliases(study))
        }
        let buttons = MeminaButtonGallery.Family.allCases.map { family in
            MeminaLibraryEntry(kind: .button, key: family.rawValue, title: "\(family.title) buttons",
                detail: family.detail, group: .buttons, icon: "checkmark", keywords: "кнопки нажатие удержание")
        }
        let primitives = MeminaPiecesLibrary.Piece.allCases.filter { $0 != .studio && $0 != .buttons }.compactMap { piece -> MeminaLibraryEntry? in
            #if DEBUG
            if piece == .selectedMotion { return nil }
            #endif
            let group: MeminaLibraryEntry.Group = switch piece {
            case .field, .dates, .segments: .input
            case .thought, .reply: .assistant
            case .reaction, .outcome, .status, .toast: .feedback
            case .swipe, .dock: .navigation
            default: .buttons
            }
            return .init(kind: .piece, key: piece.rawValue, title: piece.title, detail: piece.detail, group: group, icon: "chevron-right")
        }
        #if DEBUG
        let references = MeminaSelectedComponentLibrary.entries.map {
            MeminaLibraryEntry(kind: .reference, key: String($0.id), title: $0.title,
                detail: "Selected motion study \($0.id)", group: .motion, icon: "wave-sine")
        }
        return studies + buttons + primitives + references
        #else
        return studies + buttons + primitives
        #endif
    }
    static func group(_ study: MeminaComponentStudio.Study) -> MeminaLibraryEntry.Group {
        switch study {
        case .fields, .switches, .calendar, .selects: .input
        case .cards, .actionCards, .timeline: .content
        case .dialogs, .toasts, .loading, .processing: .feedback
        case .rows, .search, .navigation, .sheets: .navigation
        case .composer: .assistant
        case .journey: .flows
        }
    }
    static func aliases(_ study: MeminaComponentStudio.Study) -> String {
        switch study {
        case .fields: "поля ввод форма"
        case .switches: "переключатели чекбоксы"
        case .sheets: "панели шторки"
        case .dialogs: "подтверждения удаление"
        case .cards: "карточки разговор"
        case .rows: "списки свайп"
        case .search: "поиск фильтры"
        case .calendar: "дата время календарь"
        case .toasts: "уведомления отмена"
        case .loading: "загрузка ошибка"
        case .composer: "микрофон голос ввод сообщение"
        case .navigation: "навигация вкладки"
        case .selects: "селект выбор участники категории"
        case .actionCards: "задачи встречи решения карточки"
        case .timeline: "таймлайн текст расшифровка аудио"
        case .processing: "обработка соединение статусы"
        case .journey: "сценарий разговор подтверждение итог дня"
        }
    }
    static func filtered(query: String, group: MeminaLibraryEntry.Group, favorites: Set<String>, favoritesOnly: Bool) -> [MeminaLibraryEntry] {
        entries.filter { $0.matches(query) && (group == .all || $0.group == group) && (!favoritesOnly || favorites.contains($0.id)) }
    }
    static func decode(_ raw: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(raw.utf8))) ?? []
    }
    static func encode(_ items: [String]) -> String {
        (try? String(decoding: JSONEncoder().encode(items), as: UTF8.self)) ?? "[]"
    }
}

struct MeminaLibraryBrowser: View {
    @Binding var query: String
    @Binding var group: MeminaLibraryEntry.Group
    @Binding var favoritesOnly: Bool
    @Binding var limit: Int
    let favorites: Set<String>
    let recent: [String]
    let open: (MeminaLibraryEntry) -> Void
    let toggleFavorite: (String) -> Void
    @FocusState private var focused: Bool
    private var matches: [MeminaLibraryEntry] { MeminaLibraryCatalog.filtered(query: query, group: group, favorites: favorites, favoritesOnly: favoritesOnly) }
    private var recentEntries: [MeminaLibraryEntry] { recent.prefix(3).compactMap { id in MeminaLibraryCatalog.entries.first { $0.id == id } } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                MeminaPieceIcon("search", size: 18).foregroundStyle(MeminaPieceTheme.muted)
                TextField("Find a component", text: $query, prompt: Text("Find a component").foregroundStyle(MeminaPieceTheme.muted)).font(MeminaPieceFont.body)
                    .focused($focused).submitLabel(.search).onSubmit { focused = false }
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .accessibilityIdentifier("library-search")
                if !query.isEmpty {
                    MeminaStudioIconButton("Clear search", icon: "xmark", id: "library-search-clear") { query = "" }
                }
            }.padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 4)
                .frame(minHeight: 48).background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 14))
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(MeminaLibraryEntry.Group.allCases) { value in
                        Button { group = value; focused = false } label: {
                            Text(value.title).font(MeminaPieceFont.subheadline).padding(.horizontal, 14).frame(minHeight: 44)
                                .foregroundStyle(group == value ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
                                .background(group == value ? MeminaPieceTheme.raised : .clear, in: .rect(cornerRadius: 12))
                        }.buttonStyle(MeminaButtonFeedbackStyle())
                            .accessibilityIdentifier("library-group-\(value.id)").accessibilityAddTraits(group == value ? .isSelected : [])
                    }
                }
            }.scrollIndicators(.hidden).accessibilityIdentifier("library-groups")
            if query.isEmpty && group == .all && !favoritesOnly && !recentEntries.isEmpty {
                Text("Recently opened").font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(recentEntries) { item in
                            Button { focused = false; open(item) } label: {
                                Text(item.title).font(MeminaPieceFont.subheadline).fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(MeminaPieceTheme.surface, in: .rect(cornerRadius: 12))
                            }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("library-recent-\(item.id)")
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            HStack {
                Text("\(matches.count) \(matches.count == 1 ? "component" : "components")\(favoritesOnly ? " saved" : "")")
                    .font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted).accessibilityIdentifier("library-result-count").accessibilityValue("\(min(limit, matches.count)) loaded")
                Spacer(minLength: 0)
                if !query.isEmpty || group != .all || favoritesOnly {
                    MeminaStudioAction(title: "Reset", id: "library-reset", role: .secondary, compact: true, inline: true) {
                        query = ""; group = .all; favoritesOnly = false; focused = false
                    }.fixedSize(horizontal: true, vertical: false)
                }
            }
            if matches.isEmpty {
                MeminaStudioResult(title: favoritesOnly ? "Save a component to find it here" : "No matching components",
                    detail: "Try a different name or choose another category", icon: "search", color: MeminaPieceTheme.muted, id: "library-empty")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(matches.prefix(limit))) { item in
                        HStack(spacing: 4) {
                            Button { focused = false; open(item) } label: {
                                HStack(spacing: 12) {
                                    MeminaPieceIcon(item.icon, size: 18).foregroundStyle(MeminaPieceTheme.muted)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title).font(MeminaPieceFont.headline)
                                        Text(item.detail).font(MeminaPieceFont.footnote).foregroundStyle(MeminaPieceTheme.muted)
                                    }.fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    MeminaPieceIcon("chevron-right", size: 16).foregroundStyle(MeminaPieceTheme.muted)
                                }.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).padding(.vertical, 10)
                            }.buttonStyle(MeminaButtonFeedbackStyle()).accessibilityIdentifier("library-entry-\(item.id)")
                            MeminaStudioIconButton(favorites.contains(item.id) ? "Remove from favorites" : "Save component",
                                icon: favorites.contains(item.id) ? "bookmark.fill" : "bookmark", id: "library-save-\(item.id)", selected: favorites.contains(item.id)) { toggleFavorite(item.id) }
                        }.id(item.id).overlay(alignment: .bottom) { Divider().overlay(Color(hex: 0x303030)) }
                    }
                }.scrollTargetLayout()
                if matches.count > limit {
                    MeminaStudioAction(title: "Load more components", icon: "plus", id: "library-more", role: .secondary) { limit += 12 }
                }
            }
        }.onChange(of: query) { _, _ in limit = 12 }.onChange(of: group) { _, _ in limit = 12 }
            .onChange(of: favoritesOnly) { _, _ in limit = 12 }
    }
}
#endif
