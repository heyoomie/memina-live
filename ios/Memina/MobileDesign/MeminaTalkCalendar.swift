import SwiftUI

struct MeminaTalkDateFilter: Equatable {
    var range: ClosedRange<Date>?
    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        range.map { $0.contains(calendar.startOfDay(for: date)) } ?? true
    }
    /// Converts the selected day starts into a single window, including short and long days.
    func instantRange(calendar: Calendar) -> Range<Date>? {
        guard let range,
              let first = calendar.dateInterval(of: .day, for: range.lowerBound),
              let last = calendar.dateInterval(of: .day, for: range.upperBound) else { return nil }
        // A lower bound after its day start excludes that day in contains(_:calendar:).
        let start = range.lowerBound == first.start ? first.start : first.end
        guard start <= last.end else { return nil }
        return start..<last.end
    }

    /// Match Home's counter when a conversation spans midnight. Compute the window once per list.
    func includes(_ talk: ProfileTalk, window: Range<Date>?, calendar: Calendar = .current) -> Bool {
        guard let window else { return contains(talk.startedAt, calendar: calendar) }
        guard !window.isEmpty, talk.startedAt < window.upperBound else { return false }
        return talk.startedAt >= window.lowerBound
            || talk.startedAt.addingTimeInterval(TalksOverview.validDuration(talk.duration)) > window.lowerBound
    }

    /// Steps by the width of the current window. From All dates there is no window to step,
    /// so "previous" lands on Today, the newest single day, and "next" does nothing.
    mutating func move(_ direction: Int, calendar: Calendar = .current, now: Date = .now) {
        guard let current = range else {
            guard direction < 0 else { return }
            let today = calendar.startOfDay(for: now)
            range = today...today
            return
        }
        let start = current.lowerBound
        let end = current.upperBound
        let width = (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
        guard let a = calendar.date(byAdding: .day, value: direction * width, to: start),
              let b = calendar.date(byAdding: .day, value: direction * width, to: end) else { return }
        range = a...b
    }
    mutating func followToday(from previous: Date, to current: Date, calendar: Calendar = .current) {
        guard let range, range.lowerBound == range.upperBound,
              calendar.isDate(range.lowerBound, inSameDayAs: previous),
              !calendar.isDate(previous, inSameDayAs: current) else { return }
        let day = calendar.startOfDay(for: current)
        self.range = day...day
    }
    var title: String {
        guard let range else { return String(memina: "All dates") }
        if range.lowerBound == range.upperBound, Calendar.current.isDateInToday(range.lowerBound) { return String(memina: "Today") }
        let a = ProfileCopy.date(range.lowerBound, format: "MMM d")
        return range.lowerBound == range.upperBound ? a : String(memina: "\(a) to \(ProfileCopy.date(range.upperBound, format: "MMM d"))")
    }
}

struct MeminaTalkDateHeader: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    /// Home's glyph field: voice waves start at the band icon.
    @Environment(MeminaGlyphRipples.self) private var ripples: MeminaGlyphRipples?
    @Binding var filter: MeminaTalkDateFilter
    let store: PeopleStore
    @Binding var calendarOpen: Bool
    let openDevice: () -> Void
    let openProfile: () -> Void
    var transparentBackground = false
    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    HStack { band; Spacer(minLength: 8); profile }
                    dateRail.frame(maxWidth: .infinity)
                }
            } else {
                HStack(spacing: 6) {
                    band
                    dateRail.frame(maxWidth: .infinity)
                    profile
                }
            }
        }.buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.text)
            .padding(.horizontal, 16).padding(.vertical, 2)
            .background {
                if transparentBackground {
                    GeometryReader { proxy in
                        LinearGradient(stops: [
                            .init(color: MeminaPieceTheme.background.opacity(0.90), location: 0),
                            .init(color: MeminaPieceTheme.background.opacity(0.80), location: 0.32),
                            .init(color: MeminaPieceTheme.background.opacity(0.46), location: 0.62),
                            .init(color: MeminaPieceTheme.background.opacity(0.12), location: 0.85),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                            // Covers the status area and fades out just below the header, so the first
                            // content row at rest stays undimmed; scrolled content still fades under it.
                            .frame(height: proxy.size.height + 52).offset(y: -44)
                    }.ignoresSafeArea(.container, edges: .top)
                        .allowsHitTesting(false).accessibilityHidden(true)
                } else {
                    // Lists that scroll under the header (Talks): cards and pinned day headers pass fully
                    // under the controls. The short fade starts below the controls and ends before the
                    // first row at rest, which stays undimmed.
                    GeometryReader { proxy in
                        let height = proxy.size.height + 44 + 12
                        LinearGradient(stops: [
                            .init(color: MeminaPieceTheme.background, location: 0),
                            .init(color: MeminaPieceTheme.background, location: max(0, (height - 12) / height)),
                            .init(color: MeminaPieceTheme.background.opacity(0), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                            .frame(height: height).offset(y: -44)
                    }.ignoresSafeArea(.container, edges: .top)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
    private var band: some View {
        TimelineView(.animation(minimumInterval: 1, paused: scenePhase != .active || !isVisible)) { tick in
            let telemetry = session.deviceTelemetry(at: tick.date)
            MeminaBandIcon(recording: telemetry.recording, status: telemetry.status,
                           recordingTitle: telemetry.recordingTitle) {
                calendarOpen = false
                openDevice()
            }
        }
        .onGeometryChange(for: CGPoint.self) { proxy in
            let frame = proxy.frame(in: .global)
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: { ripples?.voiceOrigin = $0 }
    }
    private var profile: some View {
        Button { calendarOpen = false; openProfile() } label: {
            PersonAvatar(recipe: session.account.profile.avatar, photoData: session.account.profile.photoData, size: 36)
                .frame(width: 44, height: 44)
        }.accessibilityLabel("Your profile").accessibilityIdentifier("memina-account")
    }
    @State private var dateDirection = 1
    private var dateMotion: Animation { reduceMotion ? .easeOut(duration: 0.16) : .easeInOut(duration: 0.22) }
    private func moveDate(_ direction: Int) {
        dateDirection = direction
        withAnimation(dateMotion) { calendarOpen = false; filter.move(direction) }
    }
    private var dateRail: some View {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Button { moveDate(-1) } label: {
                        MeminaPieceIcon("chevron.left", size: 17, scales: false).frame(width: 44, height: 44)
                    }.accessibilityLabel("Previous dates").accessibilityIdentifier("talk-date-previous")
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0)) { calendarOpen.toggle() }
                    } label: {
                        ZStack {
                            Text(filter.title).id(filter.title)
                                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: CGFloat(dateDirection) * 10)), removal: .opacity.combined(with: .offset(x: CGFloat(dateDirection) * -10))))
                        }.meminaText(.selectedSegment)
                            // Settles in with Home's text; Talks never sets the reveal, so it stays still there.
                            .meminaGlyphReveal(order: 0)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 30)
                            .background(MeminaPieceTheme.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                            .frame(minHeight: 44).contentShape(.rect)
                    }.zIndex(1).accessibilityLabel("Choose dates, \(filter.title)")
                        .accessibilityValue(calendarOpen ? "Expanded" : "Collapsed")
                        .accessibilityIdentifier("talk-date-picker")
                    Button { moveDate(1) } label: {
                        MeminaPieceIcon("chevron.right", size: 17, scales: false).frame(width: 44, height: 44)
                    }.disabled(!canGoForward).opacity(canGoForward ? 1 : 0.5)
                        .accessibilityLabel("Next dates").accessibilityIdentifier("talk-date-next")
                }.background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(MeminaPieceTheme.surface)
                        .padding(.vertical, 4)
                }.frame(maxWidth: typeSize.isAccessibilitySize ? 244 : 188)
                Spacer(minLength: 0)
            }
    }
    private var canGoForward: Bool { (filter.range?.upperBound ?? .now) < Calendar.current.startOfDay(for: .now) }
}

/// One day at a time: no Day and Range modes, no All dates and no apply
/// button. Tapping a day shows its talks and closes the calendar.
struct MeminaTalkCalendar: View {
    @Binding var filter: MeminaTalkDateFilter
    let firstDate: Date?
    /// Days with at least one talk, marked under their numbers.
    var talkDays: Set<Date> = []
    let close: () -> Void
    @State private var draft: ClosedRange<Date>?
    @Environment(\.calendar) private var calendar
    init(filter: Binding<MeminaTalkDateFilter>, firstDate: Date?, talkDays: Set<Date> = [], close: @escaping () -> Void) {
        self.close = close
        self.talkDays = talkDays
        _filter = filter; self.firstDate = firstDate
        _draft = State(initialValue: filter.wrappedValue.range.map { $0.lowerBound...$0.lowerBound })
    }
    var body: some View {
        MeminaDateRangePicker(selection: $draft, in: bounds, singleDay: true, showsSummary: false, compact: true,
                              markedDays: talkDays, onDayTap: { day in
            filter.range = day...day
            close()
        })
            .accessibilityIdentifier("talk-calendar-grid")
            .padding(8).meminaRim()
            .foregroundStyle(MeminaPieceTheme.text)
    }
    private var bounds: ClosedRange<Date> {
        let today = calendar.startOfDay(for: .now)
        let start = calendar.startOfDay(for: firstDate ?? today)
        return min(start, calendar.date(byAdding: .year, value: -1, to: today) ?? start)...today
    }
}
