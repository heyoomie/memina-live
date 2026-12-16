#if DEBUG
import SwiftUI

enum MotionGroup: String, CaseIterable, Identifiable {
    case deck = "Стопка планов", controls = "Нажатия и выбор", lists = "Карточки и списки"
    case navigation = "Навигация", panels = "Панели и уведомления", state = "Состояния"
    case details = "Текст и голос", mi = "Движения Mi"
    case flows = "Сценарии", buttons = "Кнопки", pieces = "Компоненты", selection = "Подборка движений"
    case archive = "Библиотека MDS"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .deck: "layers"
        case .controls: "pointer"
        case .lists: "list-checks"
        case .navigation: "layout-dashboard"
        case .panels: "bell"
        case .state: "activity"
        case .details: "audio-lines"
        case .mi: "sparkles"
        case .flows: "columns-2"
        case .buttons: "square-check-big"
        case .pieces: "layout-grid"
        case .selection: "star"
        case .archive: "archive"
        }
    }
}

enum MotionStudy: String, CaseIterable {
    case cycle, arrival, accept, right, left, snap, promote, accepted, undo, last
    case button, favorite, people, checkbox, toggle, segment, send, hold
    case rows, expand, append, reorder, swipe, complete, reschedule, delete, crumble
    case dock, push, back, paging, day, keyboard
    case sheet, menu, calendar, alert, reminder, toast
    case launch, refresh, loading, progress, skeleton, recovery, badge, chart
    case decoding, reply, recording, listening, attachment

    /// Studio suggestions only. A fixed animation keeps its own timing.
    var recommendation: MotionVariant? {
        switch self {
        case .cycle, .accept, .complete, .badge, .dock:
            .accent
        case .right, .left, .snap, .promote, .undo, .checkbox, .toggle, .segment,
             .rows, .expand, .reorder, .swipe, .reschedule, .push, .paging, .sheet, .menu,
             .calendar, .alert, .reminder, .refresh:
            .spring
        case .arrival, .accepted, .last, .button, .favorite, .people, .send, .hold,
             .append, .delete, .crumble, .back, .day, .keyboard,
             .toast, .launch, .loading, .skeleton, .recovery, .chart, .reply, .attachment:
            .quiet
        case .progress, .decoding, .recording, .listening:
            nil
        }
    }

    var group: MotionGroup {
        switch self {
        case .cycle, .arrival, .accept, .right, .left, .snap, .promote, .accepted, .undo, .last: .deck
        case .button, .favorite, .people, .checkbox, .toggle, .segment, .send, .hold: .controls
        case .rows, .expand, .append, .reorder, .swipe, .complete, .reschedule, .delete, .crumble: .lists
        case .dock, .push, .back, .paging, .day, .keyboard: .navigation
        case .sheet, .menu, .calendar, .alert, .reminder, .toast: .panels
        case .launch, .refresh, .loading, .progress, .skeleton, .recovery, .badge, .chart: .state
        case .decoding, .reply, .recording, .listening, .attachment: .details
        }
    }

    var title: String {
        switch self {
        case .cycle: "Принять и отменить"
        case .arrival: "Появление стопки"
        case .accept: "Нажатие Accept"
        case .right: "Свайп вправо"
        case .left: "Свайп влево"
        case .snap: "Неполный свайп"
        case .promote: "Подъём следующей карточки"
        case .accepted: "Подтверждение и Undo"
        case .undo: "Возврат плана"
        case .last: "Последняя карточка"
        case .button: "Основная кнопка"
        case .favorite: "Сохранение в закладки"
        case .people: "Нажатие на профиль"
        case .checkbox: "Выбор задачи"
        case .toggle: "Переключатель"
        case .segment: "Смена фильтра"
        case .send: "Отправка сообщения"
        case .hold: "Удержание для удаления"
        case .rows: "Появление карточек"
        case .expand: "Раскрытие встречи"
        case .append: "Ещё задачи"
        case .reorder: "Смена порядка"
        case .swipe: "Действия по свайпу"
        case .complete: "Завершение задачи"
        case .reschedule: "Перенос встречи"
        case .delete: "Удаление задачи"
        case .crumble: "Распад и возврат текста"
        case .dock: "Нижняя панель"
        case .push: "Открытие разговора"
        case .back: "Возврат жестом"
        case .paging: "Смена раздела"
        case .day: "Смена дня"
        case .keyboard: "Поле ввода и клавиатура"
        case .sheet: "Нижняя панель действий"
        case .menu: "Контекстное меню"
        case .calendar: "Открытие календаря"
        case .alert: "Подтверждение удаления"
        case .reminder: "Выбор напоминания"
        case .toast: "Уведомление с отменой"
        case .launch: "Запуск Memina"
        case .refresh: "Обновление жестом"
        case .loading: "Ожидание ответа"
        case .progress: "Ход обработки"
        case .skeleton: "Загрузка списка"
        case .recovery: "Ошибка и повтор"
        case .badge: "Новое достижение"
        case .chart: "Изменение графика"
        case .decoding: "Расшифровка текста"
        case .reply: "Появление ответа Mi"
        case .recording: "Запись голоса"
        case .listening: "Воспроизведение"
        case .attachment: "Добавление файла"
        }
    }
}

enum MotionVariant: String, CaseIterable, Codable {
    case base, quiet, spring, accent
    var title: String {
        switch self {
        case .base: "База"
        case .quiet: "Мягко"
        case .spring: "Пружина"
        case .accent: "Акцент"
        }
    }
}

/// The two lists share example identities and decisions. Their numbering is local.
enum MotionCollection {
    case essentials, full

    private static let essentialsList: [MotionExample] = [
        .study(.cycle), .study(.button), .study(.rows), .study(.swipe),
        .study(.expand), .study(.dock), .study(.push), .study(.sheet),
        .study(.toast), .study(.refresh)
    ]

    @MainActor var items: [MotionExample] {
        switch self {
        case .essentials: Self.essentialsList
        case .full: MotionExample.all
        }
    }

    func title(for item: MotionExample) -> String {
        guard self == .essentials else { return item.title }
        switch item {
        case .study(.button): return "Нажатие кнопки"
        case .study(.dock): return "Смена вкладки"
        case .study(.sheet): return "Панель действий"
        default: return item.title
        }
    }
}

enum MotionExample: Identifiable {
    case study(MotionStudy)
    case clip(MeminaMiClip)
    case component(MeminaLibraryEntry)
    case reference(MDSCatalogue.Entry)

    @MainActor static let all: [MotionExample] = MotionStudy.allCases.map(Self.study)
        + MeminaMiClip.allCases.map(Self.clip)
        + MeminaLibraryCatalog.entries.map(Self.component)
        + MDSCatalogue.motion.map(Self.reference)

    var id: String {
        switch self {
        case .study(let item): "study-" + item.rawValue
        case .clip(let clip): "mi-" + clip.rawValue
        case .component(let entry): "library-" + entry.id
        case .reference(let entry): "mds-" + entry.id
        }
    }
    var group: MotionGroup {
        switch self {
        case .study(let item): item.group
        case .clip: .mi
        case .component(let entry):
            switch entry.kind {
            case .button: .buttons
            case .study: .flows
            case .piece: .pieces
            case .reference: .selection
            }
        case .reference: .archive
        }
    }
    var title: String {
        switch self {
        case .study(let item): item.title
        case .clip(let clip): clip.title
        case .component(let entry): entry.title
        case .reference(let entry): entry.title
        }
    }
    var duration: TimeInterval {
        switch self {
        case .clip(let clip): clip.duration
        case .study(.cycle), .study(.refresh), .study(.recovery): 3.2
        case .study(.button), .study(.people), .study(.favorite): 1.2
        default: 2.4
        }
    }
    var recommendation: MotionVariant? {
        guard case .study(let study) = self else { return nil }
        return study.recommendation
    }
    var hasVariants: Bool { recommendation != nil }
    var contextTab: AppTab {
        switch self {
        case .study(.people): .people
        case .study(.push), .study(.back), .study(.crumble), .study(.favorite), .study(.listening): .conversations
        case .study(.toggle), .study(.badge): .more
        default: .home
        }
    }
}

struct MotionDecision: Codable, Equatable {
    enum Status: String, Codable { case accepted, revise }
    var status: Status
    var variant: MotionVariant
    var note: String
}

/// This store belongs solely to the debug gallery. No decision mutates app preferences.
@Observable final class MotionReviews {
    private let defaults: UserDefaults
    private let key = "studio.reviews.v1"
    private(set) var marks: [String: MotionDecision]
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        marks = defaults.data(forKey: key).flatMap {
            try? JSONDecoder().decode([String: MotionDecision].self, from: $0)
        } ?? [:]
    }
    func initialVariant(for example: MotionExample) -> MotionVariant {
        marks[example.id]?.variant ?? example.recommendation ?? .base
    }
    func save(_ mark: MotionDecision?, for id: String) {
        marks[id] = mark
        defaults.set(try? JSONEncoder().encode(marks), forKey: key)
    }
}
#endif
