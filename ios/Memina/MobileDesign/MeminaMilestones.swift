import Foundation

enum MeminaMilestoneFamily: String, CaseIterable, Identifiable, Codable {
    case talks, tasks, meetings
    var id: String { rawValue }
    var targets: [Int] {
        switch self {
        case .talks: [1, 10, 100, 1000]
        case .tasks: [1, 10, 100, 500]
        case .meetings: [1, 10, 50, 150]
        }
    }
    var milestones: [MeminaMilestone] { targets.map { .init(family: self, target: $0) } }
}

enum MeminaOneOff: String, CaseIterable {
    case treasure, polyglot
    case roundTable = "round-table"
    case deepDive = "deep-dive"
    case wordsToAction = "words-to-action"
    case doubleCatch = "double-catch"
    case nightOwl = "night-owl"

    var name: String {
        switch self {
        case .treasure: milestoneCopy("Treasure", "Сокровище", "Tesoro", "Schatz", "Trésor", "Tesouro")
        case .polyglot: milestoneCopy("Polyglot", "Полиглот", "Políglota", "Sprachtalent", "Polyglotte", "Poliglota")
        case .roundTable: milestoneCopy("Round Table", "Круглый стол", "Mesa redonda", "Runder Tisch", "Table ronde", "Mesa redonda")
        case .deepDive: milestoneCopy("Deep Dive", "Погружение", "Inmersión", "Tauchgang", "Plongée", "Mergulho")
        case .wordsToAction: milestoneCopy("From Words to Action", "От слов к делу", "Dicho y hecho", "Wort und Tat", "Des mots aux actes", "Dito e feito")
        case .doubleCatch: milestoneCopy("Double Catch", "Двойной улов", "Pesca doble", "Doppelfang", "Double prise", "Pesca dupla")
        case .nightOwl: milestoneCopy("Night Owl", "Полуночник", "Noctámbulo", "Nachteule", "Oiseau de nuit", "Coruja da noite")
        }
    }

    var condition: String {
        switch self {
        case .treasure: milestoneCopy("Bookmark a talk", "Добавить разговор в избранное", "Guardar una conversación en favoritos", "Ein Gespräch als Favorit markieren", "Ajouter une conversation aux favoris", "Adicionar uma conversa aos favoritos")
        case .polyglot: milestoneCopy("Record a talk in two languages", "Записать разговор на двух языках", "Grabar una conversación en dos idiomas", "Ein Gespräch in zwei Sprachen aufnehmen", "Enregistrer une conversation en deux langues", "Gravar uma conversa em dois idiomas")
        case .roundTable: milestoneCopy("Record a talk with at least 5 people", "Записать разговор с пятью или более участниками", "Grabar una conversación con al menos 5 personas", "Ein Gespräch mit mindestens 5 Personen aufnehmen", "Enregistrer une conversation à 5 personnes ou plus", "Gravar uma conversa com pelo menos 5 pessoas")
        case .deepDive: milestoneCopy("Record a talk lasting at least an hour", "Записать разговор длиной от часа", "Grabar una conversación de al menos una hora", "Ein Gespräch von mindestens einer Stunde aufnehmen", "Enregistrer une conversation d’au moins une heure", "Gravar uma conversa com pelo menos uma hora")
        case .wordsToAction: milestoneCopy("Complete all tasks from one talk, at least 3 in total", "Выполнить все задачи из одного разговора, минимум три", "Completar todas las tareas de una conversación, al menos 3", "Alle Aufgaben aus einem Gespräch erledigen, mindestens 3", "Terminer toutes les tâches d’une conversation, au moins 3", "Concluir todas as tarefas de uma conversa, pelo menos 3")
        case .doubleCatch: milestoneCopy("Save a task and a meeting from the same talk", "Сохранить задачу и встречу из одного разговора", "Guardar una tarea y una reunión de la misma conversación", "Eine Aufgabe und einen Termin aus demselben Gespräch speichern", "Enregistrer une tâche et une réunion issues de la même conversation", "Guardar uma tarefa e uma reunião da mesma conversa")
        case .nightOwl: milestoneCopy("Start a talk between midnight and 5 AM", "Начать разговор с полуночи до пяти утра", "Iniciar una conversación entre medianoche y las 5", "Zwischen Mitternacht und 5 Uhr ein Gespräch beginnen", "Commencer une conversation entre minuit et 5 h", "Iniciar uma conversa entre a meia-noite e as 5h")
        }
    }
}

private func milestoneCopy(_ en: String, _ ru: String, _ es: String, _ de: String, _ fr: String, _ pt: String) -> String {
    switch MeminaLanguage.shared.current {
    case .english: en
    case .russian: ru
    case .spanish: es
    case .german: de
    case .french: fr
    case .portuguese: pt
    }
}

enum MeminaMilestone: Identifiable, Hashable {
    case cumulative(MeminaMilestoneFamily, Int)
    case single(MeminaOneOff)

    init(family: MeminaMilestoneFamily, target: Int) { self = .cumulative(family, target) }

    var id: String {
        switch self {
        case let .cumulative(family, target): "\(family.rawValue)-\(target)"
        case .single(let event): event.rawValue
        }
    }
    var isSingle: Bool { if case .single = self { true } else { false } }
    var target: Int {
        switch self {
        case .cumulative(_, let value): value
        case .single: 1
        }
    }
    var artwork: String { "Milestone-Mi-\(id)" }
    var thumbnailArtwork: String { artwork + "-thumb" }
    static let cumulativeAwards = MeminaMilestoneFamily.allCases.flatMap(\.milestones)
    static let singles = MeminaOneOff.allCases.map { MeminaMilestone.single($0) }
    static let all = cumulativeAwards + singles

    var name: String {
        switch self {
        case .cumulative(.talks, 1): milestoneCopy("First Echo", "Первое эхо", "Primer eco", "Erstes Echo", "Premier écho", "Primeiro eco")
        case .cumulative(.talks, 10): milestoneCopy("Resonance", "Резонанс", "Resonancia", "Resonanz", "Résonance", "Ressonância")
        case .cumulative(.talks, 100): milestoneCopy("Deep Signal", "Сигнал из глубины", "Señal de las profundidades", "Signal aus der Tiefe", "Signal des profondeurs", "Sinal das profundezas")
        case .cumulative(.talks, 1000): milestoneCopy("Ocean of Voices", "Океан голосов", "Océano de voces", "Meer der Stimmen", "Océan de voix", "Oceano de vozes")
        case .cumulative(.tasks, 1): milestoneCopy("Done", "Готово", "Hecho", "Erledigt", "C’est fait", "Feito")
        case .cumulative(.tasks, 10): milestoneCopy("Momentum", "На ходу", "Impulso", "In Fahrt", "En route", "Em movimento")
        case .cumulative(.tasks, 100): milestoneCopy("Full Speed", "Полный ход", "A toda máquina", "Volle Fahrt", "À toute vitesse", "A todo vapor")
        case .cumulative(.tasks, 500): milestoneCopy("Unstoppable", "Ледокол", "Rompehielos", "Eisbrecher", "Brise-glace", "Quebra-gelo")
        case .cumulative(.meetings, 1): milestoneCopy("First Contact", "Первый контакт", "Primer contacto", "Erster Kontakt", "Premier contact", "Primeiro contato")
        case .cumulative(.meetings, 10): milestoneCopy("Rendezvous", "Рандеву", "Encuentro", "Rendezvous", "Rendez-vous", "Encontro")
        case .cumulative(.meetings, 50): milestoneCopy("Navigator", "Штурман", "Navegante", "Navigator", "Navigateur", "Navegador")
        case .cumulative(.meetings, 150): milestoneCopy("Captain", "Капитан", "Capitán", "Kapitän", "Capitaine", "Capitão")
        case .single(let event): event.name
        default: title
        }
    }

    var title: String {
        switch self {
        case .cumulative(.talks, let target): String(memina: "\(target) talks")
        case .cumulative(.tasks, let target): String(memina: "\(target) tasks")
        case .cumulative(.meetings, let target): String(memina: "\(target) meetings")
        case .single(let event): event.name
        }
    }
    var requirement: String {
        guard case .cumulative(let family, let target) = self else { return headline }
        let goal = title
        switch family {
        case .talks:
            return milestoneCopy("Save \(goal)", target == 1 ? "Сохранить первый разговор" : "Сохранить \(goal)",
                                 "Guardar \(goal)", "\(goal) speichern", "Enregistrer \(goal)", "Salvar \(goal)")
        case .tasks:
            return milestoneCopy("Complete \(goal)", target == 1 ? "Выполнить первую задачу" : "Выполнить \(goal)",
                                 "Completar \(goal)", "\(goal) erledigen", "Terminer \(goal)", "Concluir \(goal)")
        case .meetings:
            return milestoneCopy("Confirm \(goal)", target == 1 ? "Подтвердить первую встречу" : "Подтвердить \(goal)",
                                 "Confirmar \(goal)", "\(goal) bestätigen", "Confirmer \(goal)", "Confirmar \(goal)")
        }
    }

    var headline: String {
        switch self {
        case .cumulative(.talks, let target): target == 1 ? String(memina: "First talk saved") : String(memina: "\(target) talks saved")
        case .cumulative(.tasks, let target): target == 1 ? String(memina: "First task completed") : String(memina: "\(target) tasks completed")
        case .cumulative(.meetings, let target): target == 1 ? String(memina: "First meeting confirmed") : String(memina: "\(target) meetings confirmed")
        case .single(let event): event.condition
        }
    }
}

/// Where one milestone stands: reached, the next one to reach in its family, or further off.
struct MeminaMilestoneStanding: Identifiable, Equatable {
    enum State: Equatable {
        /// `date` is nil for a milestone reached before dates were kept.
        case earned(date: Date?)
        case next
        case locked
    }
    let milestone: MeminaMilestone
    let count: Int
    let state: State
    var id: String { milestone.id }
    var isEarned: Bool { if case .earned = state { true } else { false } }
    var date: Date? { if case .earned(let date) = state { date } else { nil } }
    var fraction: Double { min(1, Double(count) / Double(milestone.target)) }
    /// Rounded down, so nearly there never reads as done.
    var percent: Int { min(count, milestone.target) * 100 / milestone.target }
}

/// Lifetime credit uses stable IDs, not a mutable tally or the current number of records.
/// The optional snapshot field keeps older libraries readable. No text, audio or names are copied.
struct MeminaMilestoneHistory: nonisolated Codable, Equatable {
    private(set) var talks: Set<UUID> = []
    private(set) var tasks: Set<UUID> = []
    private(set) var meetings: Set<UUID> = []
    /// Every day the band was connected, as a day number.
    private(set) var bandDays: Set<Int> = []
    /// When each milestone was reached, set once. Older ones hold `.distantPast`: reached, date unknown.
    private(set) var earned: [String: Date] = [:]
    /// Milestones the person has already watched light up.
    private(set) var seen: Set<String> = []

    nonisolated init() {}

    nonisolated init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        talks = try values.decodeIfPresent(Set<UUID>.self, forKey: .talks) ?? []
        tasks = try values.decodeIfPresent(Set<UUID>.self, forKey: .tasks) ?? []
        meetings = try values.decodeIfPresent(Set<UUID>.self, forKey: .meetings) ?? []
        bandDays = try values.decodeIfPresent(Set<Int>.self, forKey: .bandDays) ?? []
        earned = try values.decodeIfPresent([String: Date].self, forKey: .earned) ?? [:]
        seen = try values.decodeIfPresent(Set<String>.self, forKey: .seen) ?? []
    }

    mutating func include(talks records: [ProfileTalk], plans: [ProfilePlan], now: Date = .now) {
        let counted = records.filter {
            $0.startedAt < now && $0.startedAt.timeIntervalSince1970.isFinite
                && $0.duration.isFinite && $0.duration > 0
        }
        let before = Dictionary(uniqueKeysWithValues: MeminaMilestoneFamily.allCases.map { ($0, lifetime($0)) })
        talks.formUnion(counted.map(\.id))
        for plan in plans where plan.isConfirmed && plan.dismissedAt == nil {
            if plan.kind == .task && plan.isDone { tasks.insert(plan.id) }
            if plan.kind == .meeting { meetings.insert(plan.id) }
        }
        // The old 20-task and 15-meeting records stay in the archive. They also
        // establish the lower threshold without inventing a date or replaying it.
        for (old, new) in [("tasks-20", "tasks-10"), ("meetings-15", "meetings-10")]
        where earned[old] != nil && earned[new] == nil {
            earned[new] = .distantPast
            seen.insert(new)
        }
        for milestone in MeminaMilestone.cumulativeAwards where earned[milestone.id] == nil {
            guard case let .cumulative(family, target) = milestone, lifetime(family) >= target else { continue }
            let held = before[family] ?? 0
            earned[milestone.id] = reachedDate(family, target: target, before: held, talks: counted, plans: plans, now: now)
            // Credit from before this milestone existed is not news: nothing lights up for it.
            if held >= milestone.target { seen.insert(milestone.id) }
        }
        includeSingles(counted, plans: plans, now: now)
    }

    private mutating func includeSingles(_ records: [ProfileTalk], plans: [ProfilePlan], now: Date) {
        let missing = Set(MeminaOneOff.allCases.filter { earned[$0.rawValue] == nil })
        guard !missing.isEmpty else { return }
        // Keep only the award and its date. A later unbookmark or deletion cannot revoke it.
        var dates: [MeminaOneOff: Date] = [:]
        for talk in records {
            if missing.contains(.treasure), talk.isBookmarked == true { dates[.treasure] = now }
            if missing.contains(.polyglot), Set(talk.languages).count >= 2 {
                dates[.polyglot] = min(dates[.polyglot] ?? now, talk.startedAt)
            }
            if missing.contains(.roundTable), talk.participantCount >= 5 {
                dates[.roundTable] = min(dates[.roundTable] ?? now, talk.startedAt)
            }
            if missing.contains(.deepDive), talk.duration >= 3600 {
                dates[.deepDive] = min(dates[.deepDive] ?? now, talk.startedAt)
            }
            if missing.contains(.nightOwl), let zoneID = talk.recordingTimeZoneID ?? talk.analysis?.timeZone,
               let zone = TimeZone(identifier: zoneID) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = zone
                if calendar.component(.hour, from: talk.startedAt) < 5 {
                    dates[.nightOwl] = min(dates[.nightOwl] ?? now, talk.startedAt)
                }
            }
        }
        if missing.contains(.wordsToAction) || missing.contains(.doubleCatch) {
            var tasksByTalk: [UUID: Set<UUID>] = [:]
            var unfinished = Set<UUID>()
            var meetingsByTalk = Set<UUID>()
            for plan in plans where plan.isConfirmed && plan.dismissedAt == nil {
                let sources = Set((plan.evidence ?? []).map(\.talkID) + [plan.sourceTalkID].compactMap { $0 })
                for source in sources {
                    switch plan.kind {
                    case .task:
                        tasksByTalk[source, default: []].insert(plan.id)
                        if !plan.isDone { unfinished.insert(source) }
                    case .meeting: meetingsByTalk.insert(source)
                    case .legacyNote: break
                    }
                }
            }
            if tasksByTalk.contains(where: { $0.value.count >= 3 && !unfinished.contains($0.key) }) {
                dates[.wordsToAction] = now
            }
            if !meetingsByTalk.isDisjoint(with: tasksByTalk.keys) { dates[.doubleCatch] = now }
        }
        for (event, date) in dates where missing.contains(event) { earned[event.rawValue] = date }
    }

    /// Keeps one entry per day for the band streak.
    mutating func addBandDay(_ date: Date = .now) {
        bandDays.insert(Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0)
    }

    /// A series stays current through today until a full calendar day has been missed.
    func consecutiveBandDays(asOf date: Date) -> Int {
        guard let today = Calendar.current.ordinality(of: .day, in: .era, for: date) else { return 0 }
        var day = bandDays.contains(today) ? today : today - 1
        var count = 0
        while day > 0, bandDays.contains(day) {
            count += 1
            day -= 1
        }
        return count
    }

    mutating func markSeen(_ ids: some Sequence<String>) { seen.formUnion(ids) }

    /// The count a family's milestones are earned against.
    func lifetime(_ family: MeminaMilestoneFamily) -> Int {
        switch family {
        case .talks: talks.count
        case .tasks: tasks.count
        case .meetings: meetings.count
        }
    }

    var earnedCount: Int { MeminaMilestone.all.count { earned[$0.id] != nil } }
    /// Older libraries may still hold milestones that no longer exist.
    var unseen: Set<String> { Set(MeminaMilestone.all.map(\.id)).intersection(earned.keys).subtracting(seen) }

    /// One row per cumulative family. One-off achievements have no intermediate progress.
    func standings() -> [MeminaMilestoneStanding] {
        let tiers = MeminaMilestoneFamily.allCases.flatMap { family -> [MeminaMilestoneStanding] in
            let count = lifetime(family)
            var foundNext = false
            return family.milestones.map { milestone in
                if let date = earned[milestone.id] {
                    return .init(milestone: milestone, count: max(count, milestone.target),
                                 state: .earned(date: date == .distantPast ? nil : date))
                }
                guard !foundNext && count > 0 else { return .init(milestone: milestone, count: count, state: .locked) }
                foundNext = true
                return .init(milestone: milestone, count: count, state: .next)
            }
        }
        return tiers + MeminaMilestone.singles.map { milestone in
            let date = earned[milestone.id]
            return .init(milestone: milestone, count: date == nil ? 0 : 1,
                         state: date.map { .earned(date: $0 == .distantPast ? nil : $0) } ?? .locked)
        }
    }

    func standing(of milestone: MeminaMilestone) -> MeminaMilestoneStanding {
        standings().first { $0.milestone == milestone } ?? .init(milestone: milestone, count: 0, state: .locked)
    }

    private func reachedDate(_ family: MeminaMilestoneFamily, target: Int, before: Int, talks records: [ProfileTalk], plans: [ProfilePlan], now: Date) -> Date {
        let crossing = before < target
        let dates: [Date]
        if family == .talks {
            dates = records.map(\.startedAt).sorted()
        } else {
            // Reached just now in a library already under way, whatever date the plan itself carries.
            if crossing && before > 0 { return now }
            let kind: ProfilePlanKind = family == .tasks ? .task : .meeting
            dates = plans.filter { $0.kind == kind && $0.isConfirmed && $0.dismissedAt == nil && (kind != .task || $0.isDone) }
                .compactMap(\.date).map { min($0, now) }.sorted()
        }
        if dates.count >= target { return dates[target - 1] }
        return crossing ? now : .distantPast
    }
}
