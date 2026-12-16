import Foundation

/// The days a question asks about.
nonisolated struct PersonalAgentPeriod: Equatable, Sendable {
    let intervals: [DateInterval]

    func contains(_ date: Date) -> Bool {
        intervals.contains { $0.start <= date && date < $0.end }
    }
}

/// Reads dates from a question in the six app languages. Whole words only: "позавчера" holds
/// "вчера", "esta mañana" is this morning and "Марта" can be a person, not March.
nonisolated enum PersonalAgentDates {
    private enum Direction { case either, past, next }
    private enum Hit {
        case day(Int), week(Int), month(Int)
        case weekday(Int, Direction)
        case namedMonth(Int)
        case lastDays(Int)
    }
    private struct Phrase {
        let words: [String]
        let hit: Hit
    }
    /// A date in the question and the tokens it took.
    private struct Found {
        let first: Int
        let after: Int
        let intervals: [DateInterval]
    }

    /// nil when the question names no date. A bare weekday or month gives both the last and the
    /// next one: a talk can only be the first, a plan can be either, and the reply tells them apart.
    static func period(in question: String, now: Date, calendar base: Calendar,
                       language: String) -> PersonalAgentPeriod? {
        var calendar = base
        calendar.firstWeekday = 2
        let tokens = words(question)
        var found: [Found] = []
        var index = 0
        scan: while index < tokens.count {
            if let days = lastPeriod(at: index, in: tokens, now: now, calendar: calendar) {
                found.append(days)
                index = days.after
                continue
            }
            for phrase in phrases where matches(phrase, at: index, in: tokens, language: language) {
                let intervals = intervalsFor(phrase, at: index, in: tokens, now: now, calendar: calendar)
                if !intervals.isEmpty {
                    found.append(Found(first: index, after: index + phrase.words.count, intervals: intervals))
                    index += phrase.words.count
                    continue scan
                }
            }
            index += 1
        }
        var numeric = numericDates(in: question, now: now, calendar: calendar)
        if numeric.count == 2, numeric[0].start < numeric[1].start, tokens.contains(where: rangeWords.contains) {
            numeric = [DateInterval(start: numeric[0].start, end: numeric[1].end)]
        }
        let intervals = stretches(found, in: tokens).flatMap(\.intervals) + numeric
        return intervals.isEmpty ? nil : PersonalAgentPeriod(intervals: intervals)
    }

    /// "с понедельника по среду": two dates joined by a range word are one stretch of days.
    private static func stretches(_ found: [Found], in tokens: [String]) -> [Found] {
        var result: [Found] = []
        for next in found {
            guard let last = result.last, next.first == last.after ||
                    next.first == last.after + 1 && rangeWords.contains(tokens[last.after]) else {
                result.append(next)
                continue
            }
            let joined = last.intervals.compactMap { start in
                next.intervals.first { $0.start >= start.start }.map { DateInterval(start: start.start, end: $0.end) }
            }
            if joined.isEmpty {
                result.append(next)
            } else {
                result[result.count - 1] = Found(first: last.first, after: next.after, intervals: joined)
            }
        }
        return result
    }

    /// "за последние 3 дня", "last 2 weeks", "les 3 derniers jours". Today counts.
    private static func lastPeriod(at index: Int, in tokens: [String], now: Date, calendar: Calendar) -> Found? {
        guard index + 2 < tokens.count else { return nil }
        let count = lastWords.contains(tokens[index]) ? number(tokens[index + 1])
            : lastWords.contains(tokens[index + 1]) ? number(tokens[index]) : nil
        guard let count, (1...366).contains(count), let unit = lastUnits[tokens[index + 2]] else { return nil }
        let today = calendar.startOfDay(for: now)
        let start = unit == .month ? calendar.date(byAdding: .month, value: -count, to: today)
            : calendar.date(byAdding: .day, value: 1 - count * (unit == .day ? 1 : 7), to: today)
        guard let start, let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        return Found(first: index, after: index + 3, intervals: [DateInterval(start: start, end: end)])
    }

    private static func number(_ token: String) -> Int? {
        Int(token) ?? numberWords[token]
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
    }

    private static func words(_ text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func matches(_ phrase: Phrase, at index: Int, in tokens: [String], language: String) -> Bool {
        guard index + phrase.words.count <= tokens.count,
              Array(tokens[index..<(index + phrase.words.count)]) == phrase.words else { return false }
        let word = phrase.words[0]
        if let only = soleLanguage[word], only != language { return false }
        if index > 0, notTomorrowAfter[word]?.contains(tokens[index - 1]) == true { return false }
        return true
    }

    private static func intervalsFor(_ phrase: Phrase, at index: Int, in tokens: [String],
                                     now: Date, calendar: Calendar) -> [DateInterval] {
        let after = index + phrase.words.count
        switch phrase.hit {
        case .day(let offset):
            return dayInterval(offset, now: now, calendar: calendar).map { [$0] } ?? []
        case .lastDays(let count):
            guard let first = dayInterval(1 - count, now: now, calendar: calendar),
                  let last = dayInterval(0, now: now, calendar: calendar) else { return [] }
            return [DateInterval(start: first.start, end: last.end)]
        case .week(let offset):
            guard let week = calendar.dateInterval(of: .weekOfYear, for: now),
                  let start = calendar.date(byAdding: .day, value: 7 * offset, to: week.start),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
            return [DateInterval(start: start, end: end)]
        case .month(let offset):
            guard let month = calendar.dateInterval(of: .month, for: now),
                  let start = calendar.date(byAdding: .month, value: offset, to: month.start),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { return [] }
            return [DateInterval(start: start, end: end)]
        case .weekday(let number, let fixed):
            var direction = fixed
            let before = index > 0 ? tokens[index - 1] : ""
            let next = after < tokens.count ? tokens[after] : ""
            let then = after + 1 < tokens.count ? tokens[after + 1] : ""
            if direction == .either {
                if pastWords.contains(before) || pastWords.contains(next) { direction = .past }
                if nextWords.contains(before) || nextWords.contains(next) ||
                    next == "que" && ["viene", "vem"].contains(then) { direction = .next }
            }
            return weekday(number, direction, now: now, calendar: calendar)
        case .namedMonth(let month):
            // After a preposition a number counts something else: "в октябре 3 встречи".
            let preposition = index > 0 && monthPrepositions.contains(tokens[index - 1])
            let range = dayRange(before: index, after: preposition ? tokens.count : after, in: tokens)
            let day = range?.first ?? dayNumber(before: index, after: preposition ? tokens.count : after, in: tokens)
            guard day != nil || preposition else { return [] }
            let days = named(month: month, day: day, year: year(after: after, in: tokens), now: now, calendar: calendar)
            guard let range else { return days }
            return days.compactMap { first in
                calendar.date(byAdding: .day, value: range.last - range.first, to: first.end)
                    .map { DateInterval(start: first.start, end: $0) }
            }
        }
    }

    /// "с 5 по 10 октября", "5-10 октября", "del 5 al 10 de octubre" or "October 5 to 10".
    private static func dayRange(before index: Int, after: Int, in tokens: [String]) -> (first: Int, last: Int)? {
        func token(_ position: Int) -> String { tokens.indices.contains(position) ? tokens[position] : "" }
        var last = index - 1
        if ["de", "го"].contains(token(last)) { last -= 1 }
        if let end = day(token(last)) {
            let joined = rangeWords.contains(token(last - 1)) ? last - 2 : last - 1
            if let start = day(token(joined)), start < end { return (start, end) }
        }
        if let start = day(token(after)), rangeWords.contains(token(after + 1)),
           let end = day(token(after + 2)), start < end { return (start, end) }
        return nil
    }

    private static func day(_ token: String) -> Int? {
        let digits = token.prefix(while: \.isNumber)
        guard !digits.isEmpty, token.count - digits.count <= 2, let day = Int(digits), (1...31).contains(day) else { return nil }
        return day
    }

    private static func dayInterval(_ offset: Int, now: Date, calendar: Calendar) -> DateInterval? {
        guard let start = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
              let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    private static func weekday(_ number: Int, _ direction: Direction, now: Date, calendar: Calendar) -> [DateInterval] {
        let today = calendar.component(.weekday, from: now)
        let back = (today - number + 7) % 7
        let ahead = (number - today + 7) % 7
        let last = back == 0 ? -7 : -back
        let offsets: [Int] = switch direction {
        case .past: [last]
        case .next: [ahead == 0 ? 7 : ahead]
        case .either: [last, ahead]
        }
        return offsets.compactMap { dayInterval($0, now: now, calendar: calendar) }
    }

    private static func named(month: Int, day: Int?, year: Int?, now: Date, calendar: Calendar) -> [DateInterval] {
        let thisYear = calendar.component(.year, from: now)
        let all = (year.map { [$0] } ?? [thisYear - 1, thisYear, thisYear + 1]).compactMap {
            interval(year: $0, month: month, day: day, calendar: calendar)
        }
        guard year == nil else { return all }
        return [all.last { $0.start <= now }, all.first { $0.start > now }].compactMap { $0 }
    }

    private static func interval(year: Int, month: Int, day: Int?, calendar: Calendar) -> DateInterval? {
        var parts = DateComponents(year: year, month: month, day: day ?? 1)
        parts.calendar = calendar
        // February 31 would otherwise roll over to March.
        guard parts.isValidDate(in: calendar), let start = calendar.date(from: parts),
              let end = calendar.date(byAdding: day == nil ? .month : .day, value: 1, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// The day of a month name, on either side of it: "5 октября", "5 de octubre", "October 5th".
    private static func dayNumber(before index: Int, after: Int, in tokens: [String]) -> Int? {
        var candidates: [String] = []
        if index > 0 { candidates.append(tokens[index - 1]) }
        if index > 1, ["de", "го"].contains(tokens[index - 1]) { candidates.append(tokens[index - 2]) }
        if after < tokens.count { candidates.append(tokens[after]) }
        return candidates.lazy.compactMap(day).first
    }

    private static func year(after: Int, in tokens: [String]) -> Int? {
        tokens.dropFirst(after).prefix(3).lazy.compactMap { Int($0) }.first { (2000...2100).contains($0) }
    }

    /// 05.10, 5.10.2026 and 2026-10-05. The month has two digits so that 3.5 stays a number.
    private static func numericDates(in question: String, now: Date, calendar: Calendar) -> [DateInterval] {
        let thisYear = calendar.component(.year, from: now)
        return question.split(whereSeparator: \.isWhitespace).compactMap { chunk -> DateInterval? in
            let text = chunk.trimmingCharacters(in: .punctuationCharacters)
            let dotted = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            let dashed = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            if dashed.count == 3, dashed[0].count == 4, let year = Int(dashed[0]), let month = Int(dashed[1]),
               let day = Int(dashed[2]) {
                return interval(year: year, month: month, day: day, calendar: calendar)
            }
            guard (2...3).contains(dotted.count), dotted[0].count <= 2, dotted[1].count == 2,
                  let day = Int(dotted[0]), let month = Int(dotted[1]) else { return nil }
            guard dotted.count == 3 else { return interval(year: thisYear, month: month, day: day, calendar: calendar) }
            guard [2, 4].contains(dotted[2].count), let year = Int(dotted[2]) else { return nil }
            return interval(year: dotted[2].count == 2 ? 2000 + year : year, month: month, day: day, calendar: calendar)
        }
    }

    /// "hier" is yesterday only in French; in German it is "here".
    private static let soleLanguage = ["hier": "fr"]
    /// "heute morgen" is this morning, "por la mañana" is in the morning.
    private static let notTomorrowAfter: [String: Set<String>] = [
        "morgen": ["heute", "gestern", "vorgestern", "am", "guten", "jeden"],
        "manana": ["la", "esta"],
    ]
    private static let pastWords = Set(["прошлый", "прошлую", "прошлой", "прошлом", "прошлая", "last", "past", "pasado",
        "pasada", "letzten", "letzter", "letztem", "vergangenen", "vergangener", "dernier", "derniere", "passe", "passee",
        "passado", "passada"].map(fold))
    private static let nextWords = Set(["следующий", "следующую", "следующей", "следующем", "следующая", "ближайший",
        "ближайшую", "ближайшей", "ближайшем", "next", "próximo", "próxima", "nächsten", "nächster", "nächstem", "kommenden",
        "kommender", "prochain", "prochaine"].map(fold))
    private static let monthPrepositions = Set(["в", "во", "за", "с", "со", "по", "до", "in", "during", "en", "durante",
        "im", "seit", "au", "em"].map(fold))

    private static let rangeWords = Set(["по", "до", "to", "until", "till", "through", "a", "al", "hasta", "bis", "au",
        "à", "até"].map(fold))
    private static let lastWords = Set(["последние", "последних", "last", "past", "últimos", "últimas", "letzten",
        "vergangenen", "derniers", "dernières"].map(fold))
    private static let lastUnits: [String: Calendar.Component] = {
        var units: [String: Calendar.Component] = [:]
        for word in ["день", "дня", "дней", "day", "days", "día", "días", "dia", "dias", "tag", "tage", "tagen", "jour", "jours"] {
            units[fold(word)] = .day
        }
        for word in ["неделя", "недели", "недель", "неделю", "week", "weeks", "semana", "semanas", "woche", "wochen", "semaine",
                     "semaines"] {
            units[fold(word)] = .weekOfYear
        }
        for word in ["месяц", "месяца", "месяцев", "month", "months", "mes", "meses", "mês", "monat", "monate", "monaten", "mois"] {
            units[fold(word)] = .month
        }
        return units
    }()
    private static let numberWords: [String: Int] = {
        var numbers: [String: Int] = [:]
        let words: [(Int, [String])] = [
            (2, ["два", "две", "двух", "two", "dos", "zwei", "deux", "dois", "duas"]),
            (3, ["три", "трёх", "three", "tres", "drei", "trois", "três"]),
            (4, ["четыре", "четырёх", "four", "cuatro", "vier", "quatre", "quatro"]),
            (5, ["пять", "five", "cinco", "fünf", "cinq"]),
            (6, ["шесть", "six", "seis", "sechs"]),
            (7, ["семь", "seven", "siete", "sieben", "sept", "sete"]),
            (10, ["десять", "ten", "diez", "zehn", "dix", "dez"]),
        ]
        for (number, texts) in words {
            for text in texts { numbers[fold(text)] = number }
        }
        return numbers
    }()

    /// Longest first, so that "pasado mañana" is taken before "mañana".
    private static let phrases: [Phrase] = {
        var all: [Phrase] = []
        func add(_ hit: Hit, _ texts: [String]) {
            all += texts.map { Phrase(words: words($0), hit: hit) }
        }
        add(.day(-2), ["позавчера", "day before yesterday", "anteayer", "antes de ayer", "antier", "vorgestern",
                       "avant-hier", "anteontem", "antes de ontem"])
        add(.day(2), ["послезавтра", "day after tomorrow", "pasado mañana", "übermorgen", "après-demain", "depois de amanhã"])
        add(.day(-1), ["вчера", "yesterday", "ayer", "gestern", "hier", "ontem"])
        add(.day(1), ["завтра", "tomorrow", "mañana", "morgen", "demain", "amanhã"])
        add(.day(0), ["сегодня", "today", "hoy", "heute", "aujourd'hui", "hoje", "this morning", "esta mañana", "ce matin",
                      "esta manhã"])
        add(.week(0), ["этой неделе", "эта неделя", "эту неделю", "на неделе", "this week", "esta semana", "nesta semana",
                       "diese woche", "dieser woche", "cette semaine"])
        add(.week(-1), ["прошлой неделе", "прошлая неделя", "прошлую неделю", "last week", "semana pasada", "letzte woche",
                        "letzter woche", "vergangene woche", "vergangener woche", "semaine dernière", "semaine passée",
                        "semana passada"])
        add(.week(1), ["следующей неделе", "следующая неделя", "следующую неделю", "next week", "próxima semana",
                       "semana que viene", "semana próxima", "nächste woche", "nächster woche", "kommende woche",
                       "kommender woche", "semaine prochaine", "prochaine semaine", "semana que vem"])
        add(.lastDays(7), ["последнюю неделю", "past week", "última semana", "dernière semaine"])
        add(.month(0), ["этом месяце", "этот месяц", "this month", "este mes", "neste mês", "diesen monat", "diesem monat",
                        "ce mois"])
        add(.month(-1), ["прошлом месяце", "прошлый месяц", "last month", "mes pasado", "letzten monat", "letztem monat",
                         "vergangenen monat", "mois dernier", "mês passado"])
        add(.month(1), ["следующем месяце", "следующий месяц", "next month", "próximo mes", "mes que viene", "nächsten monat",
                        "nächstem monat", "kommenden monat", "mois prochain", "mês que vem"])
        let days: [(Int, [String])] = [
            (2, ["понедельник", "понедельника", "monday", "lunes", "montag", "lundi"]),
            (3, ["вторник", "вторника", "tuesday", "martes", "dienstag", "mardi"]),
            (4, ["среда", "среду", "среды", "wednesday", "miércoles", "mittwoch", "mercredi"]),
            (5, ["четверг", "четверга", "thursday", "jueves", "donnerstag", "jeudi"]),
            (6, ["пятница", "пятницу", "пятницы", "friday", "viernes", "freitag", "vendredi"]),
            (7, ["суббота", "субботу", "субботы", "saturday", "sábado", "samstag", "sonnabend", "samedi"]),
            (1, ["воскресенье", "воскресенья", "sunday", "domingo", "sonntag", "dimanche"]),
        ]
        for (number, texts) in days { add(.weekday(number, .either), texts) }
        // Portuguese weekdays are also ordinals, so "segunda" alone stays "second".
        for (number, word) in [(2, "segunda"), (3, "terça"), (4, "quarta"), (5, "quinta"), (6, "sexta")] {
            add(.weekday(number, .either), ["\(word)-feira", "na \(word)"])
            add(.weekday(number, .next), ["próxima \(word)"])
            add(.weekday(number, .past), ["\(word) passada"])
        }
        let months: [[String]] = [
            ["январь", "января", "январе", "january", "enero", "januar", "janvier", "janeiro"],
            ["февраль", "февраля", "феврале", "february", "febrero", "februar", "février", "fevereiro"],
            ["март", "марта", "марте", "march", "marzo", "märz", "mars", "março"],
            ["апрель", "апреля", "апреле", "april", "abril", "avril"],
            ["май", "мая", "мае", "may", "mayo", "mai", "maio"],
            ["июнь", "июня", "июне", "june", "junio", "juni", "juin", "junho"],
            ["июль", "июля", "июле", "july", "julio", "juli", "juillet", "julho"],
            ["август", "августа", "августе", "august", "agosto", "août"],
            ["сентябрь", "сентября", "сентябре", "september", "septiembre", "setiembre", "septembre", "setembro"],
            ["октябрь", "октября", "октябре", "october", "octubre", "oktober", "octobre", "outubro"],
            ["ноябрь", "ноября", "ноябре", "november", "noviembre", "novembre", "novembro"],
            ["декабрь", "декабря", "декабре", "december", "diciembre", "dezember", "décembre", "dezembro"],
        ]
        for (index, texts) in months.enumerated() { add(.namedMonth(index + 1), texts) }
        return all.sorted { $0.words.count > $1.words.count }
    }()
}
