import SwiftUI

/// The interface language: English, Russian, Spanish, German, French, Portuguese,
/// each listed by its English name. Onboarding starts on English, never on the iPhone language.
nonisolated enum MeminaAppLanguage: String, CaseIterable, Codable, Sendable {
    case english, russian, spanish, german, french, portuguese

    /// Always the English name, whatever the interface language.
    var title: String {
        switch self {
        case .english: "English"
        case .russian: "Russian"
        case .spanish: "Spanish"
        case .german: "German"
        case .french: "French"
        case .portuguese: "Portuguese"
        }
    }
    var flag: ConversationLanguage {
        switch self {
        case .english: .english
        case .russian: .russian
        case .spanish: .spanish
        case .german: .german
        case .french: .french
        case .portuguese: .portuguese
        }
    }
    /// ISO 639-1 code, as in the app's localizations.
    var code: String {
        switch self {
        case .english: "en"
        case .russian: "ru"
        case .spanish: "es"
        case .german: "de"
        case .french: "fr"
        case .portuguese: "pt"
        }
    }
}

/// A time of day in minutes after midnight, written on a 24-hour clock.
nonisolated enum MeminaClock {
    static let summary = 21 * 60
    /// A usual night, offered at once as the quiet hours.
    static let bedtime = 23 * 60
    static let wake = 7 * 60

    static func text(_ minutes: Int) -> String {
        let value = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    static func range(_ start: Int, _ end: Int) -> String { String(memina: "\(text(start)) to \(text(end))") }

    /// The city part of a zone identifier, as in Moscow for Europe/Moscow.
    static func city(_ identifier: String) -> String {
        (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    /// GMT+3, GMT+5:30, GMT for a zone at this moment.
    static func offset(_ identifier: String, at date: Date = .now) -> String {
        let seconds = TimeZone(identifier: identifier)?.secondsFromGMT(for: date) ?? 0
        guard seconds != 0 else { return "GMT" }
        let hours = abs(seconds) / 3600, minutes = abs(seconds) % 3600 / 60
        return "GMT" + (seconds < 0 ? "-" : "+") + (minutes == 0 ? "\(hours)" : "\(hours):" + String(format: "%02d", minutes))
    }
}

/// A city in the time zone search: every zone's own city, and well-known cities that share a zone
///, so Saint Petersburg or Barcelona can be found by name.
nonisolated struct MeminaCity: Hashable, Sendable {
    let name: String
    let zone: String

    /// The iPhone's zone, shown for confirmation.
    static var current: Self { zone(TimeZone.current.identifier) }
    static func zone(_ identifier: String) -> Self { Self(name: MeminaClock.city(identifier), zone: identifier) }

    static let all: [Self] = {
        let own = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }.map(zone)
        let names = Set(own.map(\.name))
        let more = shared.flatMap { zone, cities in cities.map { Self(name: $0, zone: zone) } }
        return own + more.filter { !names.contains($0.name) && TimeZone(identifier: $0.zone) != nil }
    }()

    private static let shared: [(String, [String])] = [
        ("Europe/Moscow", ["Saint Petersburg", "Kazan", "Nizhny Novgorod", "Sochi", "Krasnodar", "Rostov-on-Don", "Voronezh"]),
        ("Asia/Yekaterinburg", ["Chelyabinsk", "Perm", "Ufa", "Tyumen"]),
        ("Asia/Vladivostok", ["Khabarovsk"]),
        ("Asia/Almaty", ["Astana"]),
        ("Europe/London", ["Manchester", "Birmingham", "Edinburgh"]),
        ("Europe/Paris", ["Lyon", "Marseille", "Nice"]),
        ("Europe/Berlin", ["Munich", "Hamburg", "Frankfurt", "Cologne"]),
        ("Europe/Madrid", ["Barcelona", "Valencia", "Seville", "Malaga"]),
        ("Europe/Rome", ["Milan", "Florence", "Naples", "Venice"]),
        ("Europe/Amsterdam", ["Rotterdam"]),
        ("Europe/Zurich", ["Geneva"]),
        ("Europe/Lisbon", ["Porto"]),
        ("Europe/Istanbul", ["Ankara", "Antalya", "Izmir"]),
        ("America/New_York", ["Boston", "Miami", "Washington", "Philadelphia", "Atlanta"]),
        ("America/Chicago", ["Houston", "Dallas", "Austin"]),
        ("America/Los_Angeles", ["San Francisco", "San Diego", "Seattle", "Las Vegas"]),
        ("America/Denver", ["Salt Lake City"]),
        ("America/Toronto", ["Montreal", "Ottawa"]),
        ("America/Sao_Paulo", ["Rio de Janeiro"]),
        ("Asia/Shanghai", ["Beijing", "Shenzhen", "Guangzhou"]),
        ("Asia/Kolkata", ["Mumbai", "New Delhi", "Bangalore"]),
        ("Asia/Dubai", ["Abu Dhabi"]),
        ("Asia/Tokyo", ["Osaka", "Kyoto"]),
        ("Asia/Seoul", ["Busan"]),
        ("Asia/Jerusalem", ["Tel Aviv"]),
        ("Asia/Bangkok", ["Phuket", "Hanoi"]),
        ("Asia/Makassar", ["Bali"]),
        ("Australia/Sydney", ["Canberra"]),
    ]

    /// Cities most people look for, offered before small zones with a similar name.
    private static let major: Set<String> = Set(shared.flatMap(\.1)).union([
        "London", "Paris", "Berlin", "Madrid", "Rome", "Moscow", "Kyiv", "Minsk", "Warsaw", "Prague", "Vienna",
        "Amsterdam", "Brussels", "Stockholm", "Oslo", "Helsinki", "Athens", "Lisbon", "Dublin", "Istanbul",
        "Tbilisi", "Yerevan", "Baku", "Almaty", "Tashkent", "Bishkek", "Samara", "Yekaterinburg", "Novosibirsk",
        "Krasnoyarsk", "Irkutsk", "Vladivostok", "New York", "Los Angeles", "Chicago", "Denver", "Phoenix",
        "Toronto", "Vancouver", "Mexico City", "Sao Paulo", "Buenos Aires", "Santiago", "Bogota", "Lima",
        "Dubai", "Tokyo", "Seoul", "Shanghai", "Hong Kong", "Singapore", "Bangkok", "Jakarta", "Kolkata",
        "Karachi", "Tehran", "Cairo", "Johannesburg", "Lagos", "Nairobi", "Sydney", "Melbourne", "Auckland",
    ])

    func displayName(in language: MeminaAppLanguage) -> String {
        language == .russian ? Self.russianNames[self] ?? name : name
    }

    // Foundation supplies local names for cities that identify a zone. Cities that share a
    // zone need their own name, since using its identifier would label them as the zone's city.
    private static let russianNames: [Self: String] = {
        let knownNames = [
            "Saint Petersburg": "Санкт-Петербург", "Kazan": "Казань",
            "Nizhny Novgorod": "Нижний Новгород", "Sochi": "Сочи", "Krasnodar": "Краснодар",
            "Rostov-on-Don": "Ростов-на-Дону", "Voronezh": "Воронеж", "Chelyabinsk": "Челябинск",
            "Perm": "Пермь", "Ufa": "Уфа", "Tyumen": "Тюмень", "Khabarovsk": "Хабаровск",
            "Astana": "Астана", "Barcelona": "Барселона", "Geneva": "Женева", "Munich": "Мюнхен",
            "Milan": "Милан", "Bali": "Бали", "San Francisco": "Сан-Франциско",
            "Dubai": "Дубай", "Kolkata": "Колката", "Montreal": "Монреаль",
            "Nipigon": "Нипигон", "Thunder Bay": "Тандер-Бей", "Kyiv": "Киев",
            "Uzhgorod": "Ужгород", "Zaporozhye": "Запорожье",
        ]
        func cityFormatter(locale: String) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: locale)
            formatter.dateFormat = "VVV"
            return formatter
        }
        let english = cityFormatter(locale: "en_US_POSIX")
        let russian = cityFormatter(locale: "ru_RU")
        let date = Date(timeIntervalSince1970: 0)
        var names: [Self: String] = [:]
        for city in all {
            if let translated = knownNames[city.name] {
                names[city] = translated
            } else if city.name == MeminaClock.city(city.zone), let zone = TimeZone(identifier: city.zone) {
                // Aliases such as America/Montreal can format as another city in the same zone.
                english.timeZone = zone
                guard searchKey(english.string(from: date)) == searchKey(city.name) else { continue }
                russian.timeZone = zone
                names[city] = russian.string(from: date)
            }
        }
        return names
    }()

    private static let searchNames: [Self: [String]] = {
        let aliases: [String: [String]] = [
            "Saint Petersburg": ["Петербург", "Питер", "СПб", "St Petersburg", "Sankt Peterburg", "SPb"],
            "Moscow": ["Moskva"],
            "Kolkata": ["Calcutta", "Калькутта"],
        ]
        return Dictionary(uniqueKeysWithValues: all.map { city in
            let names = [city.name, city.displayName(in: .russian)] + (aliases[city.name] ?? [])
            return (city, names.map(searchKey))
        })
    }()

    private static func searchKey(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
        return folded.filter { $0.isLetter || $0.isNumber }
    }

    /// Exact matches come first, then prefixes, then other matches. Prefer well-known cities within each group.
    static func search(_ query: String, excluding current: Self? = nil, limit: Int = 6) -> [Self] {
        let query = searchKey(query)
        guard !query.isEmpty, limit > 0 else { return [] }
        let matches = all.compactMap { city -> (city: Self, match: Int, prominence: Int)? in
            guard city != current, let names = searchNames[city] else { return nil }
            let match: Int
            if names.contains(query) {
                match = 0
            } else if names.contains(where: { $0.hasPrefix(query) }) {
                match = 1
            } else if names.contains(where: { $0.contains(query) }) {
                match = 2
            } else {
                return nil
            }
            return (city, match, major.contains(city.name) ? 0 : 1)
        }
        return matches
            .sorted { ($0.match, $0.prominence, $0.city.name) < ($1.match, $1.prominence, $1.city.name) }
            .prefix(limit)
            .map(\.city)
    }
}

/// One line of a settings card: icon, title and the value on the right. The value keeps the text color even while its control is open.
struct MeminaSettingLine<Value: View>: View {
    let icon: String
    let title: LocalizedStringResource
    @ViewBuilder var value: Value

    // The value is never wrapped (23:00 to 07:00 stays one line): when the line
    // cannot hold title and value side by side, the value moves under the title.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                symbol
                label.lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                pill
            }
            HStack(alignment: .top, spacing: 12) {
                symbol.frame(minHeight: 24)
                VStack(alignment: .leading, spacing: 8) {
                    label.fixedSize(horizontal: false, vertical: true)
                    pill
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
        }
        .padding(.leading, 14).padding(.trailing, 10).frame(minHeight: 52).contentShape(.rect)
    }

    private var symbol: some View {
        MDSIcon(icon, size: 20).foregroundStyle(MeminaPieceTheme.muted).frame(width: 24)
    }

    private var label: some View {
        Text(memina: title).meminaText(.navigation)
    }

    private var pill: some View {
        value
            .meminaText(.item).monospacedDigit()
            .lineLimit(1).fixedSize()
            .foregroundStyle(MeminaPieceTheme.text)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(MeminaPieceTheme.control, in: RoundedRectangle(cornerRadius: MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: 10), style: .continuous))
    }
}

/// The card around one or more lines; an open line draws its edge in the accent.
private struct MeminaSettingCard: ViewModifier {
    var open: Bool
    func body(content: Content) -> some View {
        content
            .meminaPanel()
            .overlay {
                if open {
                    MeminaSquircle(cornerRadius: MeminaMobileCorners.container)
                        .strokeBorder(MeminaT3.primary)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func meminaSettingCard(open: Bool = false) -> some View { modifier(MeminaSettingCard(open: open)) }
}

/// A time setting that opens its 24-hour picker in place. One row is edited at a time; the owner keeps which.
struct MeminaTimeRow: View {
    let title: LocalizedStringResource
    @Binding var minutes: Int
    let expanded: Bool
    let toggle: () -> Void
    var identifier: String
    @Environment(\.meminaPieceReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                MeminaPreferenceLabel(title: title, expanded: expanded) {
                    Text(MeminaClock.text(minutes))
                        .meminaText(.navigation)
                        .foregroundStyle(MeminaT3.muted)
                        .monospacedDigit()
                        .fixedSize()
                        .contentTransition(.numericText(value: Double(minutes)))
                }
            }
            .buttonStyle(MeminaStillButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(memina: title))
            .accessibilityValue(MeminaClock.text(minutes))
            .accessibilityHint(expanded ? "Closes the time picker" : "Opens the time picker")
            .accessibilityIdentifier(identifier)
            if expanded {
                MDSTimePicker(hour: Binding(get: { minutes / 60 }, set: { minutes = $0 * 60 + minutes % 60 }),
                              minute: Binding(get: { minutes % 60 }, set: { minutes = minutes / 60 * 60 + $0 }))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .meminaPanel(radius: MeminaMobileCorners.control)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                    .accessibilityIdentifier("\(identifier)-picker")
            }
        }
        .animation(reduced ? nil : .snappy(duration: 0.24), value: expanded)
    }
}

/// Quiet hours as one range: a line with the night, and a track from noon to noon
/// where both ends are dragged, so the night is never split across midnight.
struct MeminaTimeRangeRow: View {
    let icon: String
    let title: LocalizedStringResource
    @Binding var start: Int
    @Binding var end: Int
    let expanded: Bool
    let toggle: () -> Void
    var identifier: String
    @Environment(\.meminaPieceReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                MeminaSettingLine(icon: icon, title: title) {
                    Text(MeminaClock.range(start, end)).contentTransition(.numericText())
                }
            }
            .buttonStyle(MeminaSoftPressStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(memina: title))
            .accessibilityValue(MeminaClock.range(start, end))
            .accessibilityHint(expanded ? "Closes the range" : "Opens the range")
            .accessibilityIdentifier(identifier)
            if expanded {
                MeminaNightRange(start: $start, end: $end)
                    .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 14)
                    .transition(.opacity)
                    .accessibilityIdentifier("\(identifier)-range")
            }
        }
        .meminaSettingCard(open: expanded)
        .animation(reduced ? nil : .snappy(duration: 0.24), value: expanded)
    }
}

/// Noon to noon, in 15 minute steps. The end stays at least an hour after the start.
/// While dragged, a knob follows the finger exactly and the times change in steps; on release it
/// settles onto its step with a spring.
struct MeminaNightRange: View {
    @Binding var start: Int
    @Binding var end: Int
    private static let step = 15
    private static let shortest = 60
    /// The last step before the track's closing noon, which would wrap round to its start.
    private static let last = 1440 - step
    @State private var dragging: Handle?
    /// Where the dragged knob is, in minutes along the track, between steps.
    @State private var live: CGFloat?
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private enum Handle { case start, end }

    /// Minutes along the track, which begins at 12:00.
    private static func track(_ minutes: Int) -> Int { ((minutes - 720) % 1440 + 1440) % 1440 }
    private static func clock(_ track: Int) -> Int { (track + 720) % 1440 }

    private func position(_ handle: Handle) -> CGFloat {
        if dragging == handle, let live { return live }
        return CGFloat(Self.track(handle == .start ? start : end))
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let x = { (handle: Handle) in position(handle) / 1440 * width }
                ZStack(alignment: .leading) {
                    Capsule().fill(MeminaPieceTheme.control).frame(height: 6)
                    Capsule().fill(MeminaPieceTheme.ice.opacity(0.85))
                        .frame(width: max(6, x(.end) - x(.start)), height: 6)
                        .offset(x: x(.start))
                    knob(.start, icon: "moon").offset(x: x(.start) - 16)
                    knob(.end, icon: "sun").offset(x: x(.end) - 16)
                }
                .frame(height: 44)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                    let handle = dragging ?? (abs(gesture.startLocation.x - x(.start)) <= abs(gesture.startLocation.x - x(.end)) ? .start : .end)
                    let raw = gesture.location.x / max(1, width) * 1440
                    // The knob glides to a tapped point, then tracks the finger without lag.
                    withAnimation(reduced ? nil : dragging == nil ? .snappy(duration: 0.22) : .interactiveSpring(response: 0.12, dampingFraction: 0.9)) {
                        dragging = handle
                        live = clamp(handle, raw)
                        let snapped = Int((raw / CGFloat(Self.step)).rounded()) * Self.step
                        move(handle, toTrack: snapped)
                    }
                }.onEnded { _ in
                    withAnimation(reduced ? nil : .spring(duration: 0.35, bounce: 0.18)) {
                        dragging = nil
                        live = nil
                    }
                })
            }
            .frame(height: 44)
            // Each mark sits under its own point of the track: noon, 18:00, midnight, 06:00, noon.
            GeometryReader { geometry in
                ForEach(0..<5, id: \.self) { index in
                    Text(MeminaClock.text(720 + index * 360))
                        .fixedSize()
                        .position(x: min(max(geometry.size.width * CGFloat(index) / 4, 16), geometry.size.width - 16),
                                  y: geometry.size.height / 2)
                }
            }
            .frame(height: 16)
            .font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.quiet).monospacedDigit()
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: start)
        .sensoryFeedback(.selection, trigger: end)
    }

    private func knob(_ handle: Handle, icon: String) -> some View {
        ZStack {
            Circle().fill(MeminaPieceTheme.ice)
            MDSIcon(icon, size: 16).foregroundStyle(MeminaPieceTheme.ink)
        }
        .frame(width: 32, height: 32)
        .scaleEffect(dragging == handle ? 1.12 : 1)
        .accessibilityElement()
        .accessibilityLabel(handle == .start ? "Bedtime" : "Wake up")
        .accessibilityValue(MeminaClock.text(handle == .start ? start : end))
        .accessibilityAdjustableAction { direction in
            let current = Self.track(handle == .start ? start : end)
            move(handle, toTrack: current + (direction == .increment ? Self.step : -Self.step))
        }
    }

    /// The dragged knob stays on the track and an hour from the other end.
    private func clamp(_ handle: Handle, _ value: CGFloat) -> CGFloat {
        switch handle {
        case .start: min(max(0, value), CGFloat(Self.track(end) - Self.shortest))
        case .end: max(min(CGFloat(Self.last), value), CGFloat(Self.track(start) + Self.shortest))
        }
    }

    private func move(_ handle: Handle, toTrack value: Int) {
        switch handle {
        case .start:
            let limit = Self.track(end) - Self.shortest
            start = Self.clock(min(max(0, value), limit))
        case .end:
            let limit = Self.track(start) + Self.shortest
            end = Self.clock(max(min(Self.last, value), limit))
        }
    }
}

/// A row with its current value on the right and a list of choices revealed below.
struct MeminaDropdownField: View {
    struct Option {
        let title: LocalizedStringResource
        var flag: ConversationLanguage? = nil
    }

    let title: LocalizedStringResource
    let options: [Option]
    @Binding var selection: Int?
    let expanded: Bool
    let toggle: () -> Void
    var identifier: String
    @Environment(\.meminaPieceReduceMotion) private var reduced

    private var selectedOption: Option? {
        guard let selection, options.indices.contains(selection) else { return nil }
        return options[selection]
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                MeminaPreferenceLabel(title: title, expanded: expanded) {
                    if let selectedOption {
                        if let flag = selectedOption.flag {
                            HStack(spacing: 6) {
                                LanguageIcon(language: flag).accessibilityHidden(true)
                                Text(memina: selectedOption.title).meminaText(.navigation)
                            }
                            .foregroundStyle(MeminaT3.text)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(MeminaT3.raised, in: .rect(cornerRadius: MeminaT3.radius))
                        } else {
                            Text(memina: selectedOption.title)
                                .meminaText(.navigation)
                                .foregroundStyle(MeminaT3.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .buttonStyle(MeminaStillButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(memina: title))
            .accessibilityValue(selectedOption.map { String(memina: $0.title) } ?? String(memina: "Not chosen"))
            .accessibilityHint(expanded ? Text(memina: "Closes the choices") : Text(memina: "Opens the choices"))
            .accessibilityIdentifier(identifier)
            // Lay out the choices at full height so expansion and collapse can share a transition.
            VStack(spacing: 2) {
                ForEach(options.indices, id: \.self) { index in
                    let option = options[index]
                    let chosen = selection == index
                    Button {
                        selection = index
                        toggle()
                    } label: {
                        HStack(spacing: 8) {
                            if let flag = option.flag {
                                LanguageIcon(language: flag).accessibilityHidden(true)
                            }
                            Text(memina: option.title)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            MDSIcon("check", size: 16).foregroundStyle(MeminaPieceTheme.ice).opacity(chosen ? 1 : 0)
                        }
                        .meminaText(.button)
                        .padding(.horizontal, 8).frame(minHeight: 44)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: MeminaMobileCorners.control).fill(MeminaT3.input)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(MeminaStillButtonStyle())
                    .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier("\(identifier)-\(index)")
                }
            }
            .padding(.horizontal, 6).padding(.bottom, 6)
            .frame(height: expanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(expanded ? 1 : 0)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
        }
        .animation(reduced ? nil : .smooth(duration: 0.34), value: expanded)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct MeminaPreferenceLabel<Value: View>: View {
    let title: LocalizedStringResource
    let expanded: Bool
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: 8) {
            Text(memina: title).meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            value
            MDSIcon("chevron-down", size: 16).foregroundStyle(MeminaT3.muted)
                .rotationEffect(.degrees(expanded ? 180 : 0))
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .contentShape(.rect)
    }
}

/// A button with no press effect: the dropdown never sinks under the finger.
struct MeminaStillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
