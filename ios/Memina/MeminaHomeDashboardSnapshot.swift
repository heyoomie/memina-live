import Foundation

/// Read-only day projection. Counts and drilldowns use the same records and validated results.
/// Records and people are computed once. Analysis states, findings and timeline marks are
/// computed only when a screen asks for them, so Home never pays for results it does not show.
struct MeminaHomeDashboardSnapshot {
    enum AnalysisState: Equatable {
        case ready, notRequested, pending, failed, unavailable
        var rowLabel: String? {
            switch self {
            case .ready: nil
            case .notRequested: String(memina: "Analysis has not started")
            case .pending: String(memina: "Awaiting analysis")
            case .failed: String(memina: "Analysis failed")
            case .unavailable: String(memina: "Current results unavailable")
            }
        }
    }
    nonisolated struct Participant: Identifiable, Sendable {
        let person: PersonProfile
        let talkIDs: Set<UUID>
        var id: UUID { person.id }
    }
    struct Finding: Identifiable {
        let id: String
        let talkID: UUID
        let kind: MeminaSymbolKind
        let title: String
        let status: String
        let sourceLineID: UUID?
    }
    struct Mark: Identifiable {
        let id: Int
        let start: Double
        let end: Double
        let lane: Int
        let recordID: UUID?
    }
    /// Analysis of every record in the period, validated once per request.
    struct Analysis {
        let states: [UUID: AnalysisState]
        let findings: [Finding]
        func count(_ state: AnalysisState) -> Int { states.values.filter { $0 == state }.count }
    }
    static let kinds: [MeminaSymbolKind] = [.task, .meeting, .decision]
    private let recording: Recording
    private let plans: [ProfilePlan]
    var interval: DateInterval { recording.interval }
    var now: Date { recording.now }
    var singleDay: Bool { recording.singleDay }
    var records: [HomeOverview.Record] { recording.records }
    var latestRecord: HomeOverview.Record? { recording.latestRecord }
    var participants: [Participant] { recording.participants }
    var peopleByTalk: [UUID: [PersonProfile]] { recording.peopleByTalk }
    var seconds: TimeInterval { recording.seconds }

    init(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending] = [], people: [PersonProfile],
         plans: [ProfilePlan] = [], filter: MeminaTalkDateFilter, now: Date = .now, calendar: Calendar = .current) {
        recording = Recording(talks: talks, pending: pending, people: people, range: filter.range, now: now, calendar: calendar)
        self.plans = plans
    }

    /// Reuses records already sorted by a shared overview, so several projections of one library cost one pass.
    init(overview: HomeOverview, people: [PersonProfile], plans: [ProfilePlan] = [], filter: MeminaTalkDateFilter) {
        recording = Recording(overview: overview, people: people, range: filter.range)
        self.plans = plans
    }

    /// Validates each talk's analysis once for this request. Callers keep the result instead of asking again.
    var analysis: Analysis {
        var findings: [Finding] = []
        var states: [UUID: AnalysisState] = [:]
        for record in records {
            guard let talk = record.talk else {
                states[record.id] = record.pending?.failedOnServer == true ? .failed : record.pending?.jobID == nil ? .notRequested : .pending
                continue
            }
            let content = MeminaTalkContent(talk: talk)
            guard let analysis = content.analysis else {
                switch talk.analysisStatus {
                case "failed": states[record.id] = .failed
                case "pending", "processing", "queued": states[record.id] = .pending
                case nil, "not_requested": states[record.id] = .notRequested
                default: states[record.id] = .unavailable
                }
                continue
            }
            states[record.id] = .ready
            let eventIDs = Set(analysis.events.filter { ["meeting", "decision"].contains($0.kind) }.map(\.id))
            for result in content.results where result.kind == .task || eventIDs.contains(result.id) {
                let saved = plans.contains { $0.id == result.id && $0.sourceTalkID == talk.id && $0.isConfirmed && $0.dismissedAt == nil }
                findings.append(Finding(id: "\(talk.id)-\(result.id)", talkID: talk.id, kind: result.kind,
                    title: result.title, status: saved ? String(memina: "Saved to your plans") : result.status,
                    sourceLineID: result.evidence.first?.segmentID))
            }
        }
        return Analysis(states: states, findings: findings)
    }
    var analysisStates: [UUID: AnalysisState] { analysis.states }
    var findings: [Finding] { analysis.findings }
    var pendingCount: Int { analysis.count(.pending) }
    var failedCount: Int { analysis.count(.failed) }
    var notRequestedCount: Int { analysis.count(.notRequested) }
    var unavailableCount: Int { analysis.count(.unavailable) }
    var analysisStatus: String? { Self.status(analysis) }
    var marks: [Mark] { Self.makeMarks(records: records, interval: interval, now: now) }

    static func status(_ analysis: Analysis) -> String? {
        let review = analysis.count(.failed) + analysis.count(.unavailable)
        let notAnalysed = analysis.count(.notRequested), awaiting = analysis.count(.pending)
        let labels = [review > 0 ? String(memina: "\(review) need review") : nil,
                      notAnalysed > 0 ? String(memina: "\(notAnalysed) not analysed") : nil,
                      awaiting > 0 ? String(memina: "\(awaiting) awaiting analysis") : nil].compactMap { $0 }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }
    func emptyFindingsMessage(_ kind: MeminaSymbolKind) -> String {
        let analysis = analysis
        if analysis.count(.failed) + analysis.count(.unavailable) > 0 { return String(memina: "Some results are unavailable\nOpen conversations to check analysis") }
        let notRequested = analysis.count(.notRequested)
        if notRequested > 0 {
            return notRequested == 1 ? String(memina: "Analysis has not started for one conversation")
                : String(memina: "Analysis has not started for these conversations")
        }
        if analysis.count(.pending) > 0 { return String(memina: "Results will appear after analysis") }
        switch kind {
        case .task: return String(memina: "No tasks found in these conversations")
        case .meeting: return String(memina: "No meetings found in these conversations")
        case .decision: return String(memina: "No decisions found in these conversations")
        default: return String(memina: "No \(kind.title.lowercased()) found in these conversations")
        }
    }

    func count(_ kind: MeminaSymbolKind) -> Int { findings.filter { $0.kind == kind }.count }
    func fraction(_ date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(interval.start) / max(1, interval.duration)))
    }
    func record(at fraction: Double) -> HomeOverview.Record? {
        let date = interval.start.addingTimeInterval(min(1, max(0, fraction)) * interval.duration)
        return records.min {
            @MainActor func distance(_ value: HomeOverview.Record) -> Double {
                if date >= value.start && date <= min(value.end, now) { return 0 }
                return min(abs(date.timeIntervalSince(value.start)), abs(date.timeIntervalSince(min(value.end, now))))
            }
            let a = distance($0), b = distance($1)
            return a == b ? $0.start > $1.start : a < b
        }
    }
    func recordedLabel(calendar: Calendar = .current) -> String {
        Self.recordedLabel(start: interval.start, singleDay: singleDay, calendar: calendar)
    }

    static func recordedLabel(start: Date, singleDay: Bool, calendar: Calendar = .current) -> String {
        singleDay && calendar.isDateInToday(start) ? String(memina: "Recorded today")
            : singleDay ? String(memina: "Recorded this day") : String(memina: "Recorded in this period")
    }
    func intervalLabel(_ record: HomeOverview.Record, calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let end = min(record.end, now)
        let crossesDay = !calendar.isDate(record.start, inSameDayAs: end)
        let outsideDay = singleDay && (!calendar.isDate(record.start, inSameDayAs: interval.start) || !calendar.isDate(end, inSameDayAs: interval.start))
        let dated = crossesDay || outsideDay || !singleDay
        let formatter = DateFormatter()
        formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.locale = locale
        let crossesYear = calendar.component(.year, from: record.start) != calendar.component(.year, from: end)
        formatter.dateFormat = dated ? (crossesYear ? "MMM d, yyyy, HH:mm" : "MMM d, HH:mm") : "HH:mm"
        let startText = formatter.string(from: record.start)
        // Both endpoint dates remain explicit whenever a day boundary matters.
        return String(memina: "\(startText) to \(formatter.string(from: end))")
    }
    static func makeMarks(records: [HomeOverview.Record], interval: DateInterval, now: Date) -> [Mark] {
        let duration = max(1, interval.duration)
        func fraction(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(interval.start) / duration)) }
        if records.count <= 240 {
            var ends = Array(repeating: Date.distantPast, count: 3)
            return records.enumerated().map { index, record in
                let lane = ends.firstIndex(where: { $0 <= record.start }) ?? (ends.indices.min { ends[$0] < ends[$1] } ?? 0)
                ends[lane] = record.end
                return Mark(id: index, start: fraction(record.start), end: fraction(min(record.end, now)), lane: lane, recordID: record.id)
            }
        }
        // Dense date ranges stay bounded, but selection and drilldowns retain every actual record.
        var occupied = Set<Int>()
        for record in records {
            let a = min(239, Int(fraction(record.start) * 240))
            let b = min(239, Int(fraction(min(record.end, now)) * 240))
            occupied.formUnion(a...max(a, b))
        }
        return occupied.sorted().map { Mark(id: $0, start: Double($0) / 240, end: Double($0 + 1) / 240, lane: 0, recordID: nil) }
    }
}

extension MeminaHomeDashboardSnapshot {
    /// Recording and speaker counts for Home. Reads only value snapshots.
    nonisolated struct Recording: Sendable {
        let interval: DateInterval
        let now: Date
        let singleDay: Bool
        let records: [HomeOverview.Record]
        let latestRecord: HomeOverview.Record?
        let participants: [Participant]
        let peopleByTalk: [UUID: [PersonProfile]]
        let seconds: TimeInterval

        init(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending] = [], people: [PersonProfile],
             range: ClosedRange<Date>?, now: Date = .now, calendar: Calendar = .current) {
            guard range != nil else {
                self.init(overview: HomeOverview(talks: talks, pending: pending, now: now, calendar: calendar),
                          people: people, range: range)
                return
            }
            let period = Period(range: range, firstRecord: nil, now: now, calendar: calendar)
            let projection = HomeOverview.project(talks: talks, pending: pending, now: now, intersecting: period.elapsed)
            self.init(records: projection.records, latest: projection.latest, people: people, period: period, now: now)
        }

        /// Reuses records already sorted by a shared overview, so several projections of one library cost one pass.
        init(overview: HomeOverview, people: [PersonProfile], range: ClosedRange<Date>?) {
            let all = overview.records
            let period = Period(range: range, firstRecord: all.first?.start, now: overview.now, calendar: overview.calendar)
            self.init(records: all.filter { $0.seconds(in: period.elapsed) > 0 }, latest: all.last, people: people,
                      period: period, now: overview.now)
        }

        private struct Period {
            let interval: DateInterval
            let elapsed: DateInterval
            let singleDay: Bool

            init(range: ClosedRange<Date>?, firstRecord: Date?, now: Date, calendar: Calendar) {
                let start = calendar.startOfDay(for: range?.lowerBound ?? firstRecord ?? now)
                let last = calendar.startOfDay(for: range?.upperBound ?? now)
                let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
                interval = DateInterval(start: start, end: max(start, end))
                elapsed = DateInterval(start: start, end: max(start, min(now, end)))
                singleDay = calendar.isDate(start, inSameDayAs: last)
            }
        }

        private init(records: [HomeOverview.Record], latest: HomeOverview.Record?, people: [PersonProfile],
                     period: Period, now: Date) {
            self.now = now
            self.records = records
            latestRecord = latest
            interval = period.interval
            singleDay = period.singleDay
            seconds = records.reduce(0) { $0 + $1.seconds(in: period.elapsed) }
            guard !records.isEmpty else {
                peopleByTalk = [:]
                participants = []
                return
            }
            var personPositions: [UUID: [Int]] = [:]
            var voiceOwners: [UUID: UUID] = [:]
            var ambiguousVoices: Set<UUID> = []
            for index in people.indices {
                let person = people[index]
                personPositions[person.id, default: []].append(index)
                for voice in Set(person.voiceProfileIDs) where !ambiguousVoices.contains(voice) {
                    if voiceOwners.updateValue(person.id, forKey: voice) != nil {
                        voiceOwners[voice] = nil
                        ambiguousVoices.insert(voice)
                    }
                }
            }
            let names = people.map(\.fullName)
            var links: [UUID: Set<UUID>] = [:]
            var peopleByTalk: [UUID: [PersonProfile]] = [:]
            for recordIndex in records.indices {
                guard let talk = records[recordIndex].talk else { continue }
                guard !people.isEmpty else {
                    peopleByTalk[talk.id] = []
                    continue
                }
                var ids: Set<UUID> = []
                let usesLocalVoiceNames = !talk.voicesNamedByServer
                let ownerVoice = talk.ownerVoiceProfileID
                let transcript = talk.transcript
                for line in transcript.indices {
                    guard !TalkVoicesContent.isUnresolvedOverlap(transcript[line]) else { continue }
                    if let personID = transcript[line].confirmedPersonID, !ids.contains(personID),
                       personPositions[personID] != nil, transcript[line].identityStatus == "confirmed" {
                        ids.insert(personID)
                    }
                    // Only unambiguous voices which can contribute another person need a text check.
                    guard let voice = transcript[line].voiceID, voice != ownerVoice,
                          let personID = voiceOwners[voice], !ids.contains(personID) else { continue }
                    let status = transcript[line].identityStatus
                    guard status == "confirmed" || (usesLocalVoiceNames && (status == nil || status == "matched")),
                          !transcript[line].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    ids.insert(personID)
                }
                if transcript.isEmpty && talk.serverJobID == nil {
                    for voice in talk.voiceIDs where voice != ownerVoice {
                        if let personID = voiceOwners[voice] { ids.insert(personID) }
                    }
                }
                var ordered: [Int] = []
                for id in ids {
                    ordered.append(contentsOf: personPositions[id] ?? [])
                    links[id, default: []].insert(talk.id)
                }
                ordered.sort { left, right in
                    names[left] == names[right] ? left < right : names[left] < names[right]
                }
                peopleByTalk[talk.id] = ordered.map { people[$0] }
            }
            self.peopleByTalk = peopleByTalk
            participants = people.compactMap { person in
                links[person.id].map { Participant(person: person, talkIDs: $0) }
            }.sorted {
                $0.talkIDs.count == $1.talkIDs.count ? $0.person.fullName < $1.person.fullName : $0.talkIDs.count > $1.talkIDs.count
            }
        }
    }
}
