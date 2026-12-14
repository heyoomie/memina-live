import Foundation

/// Shared calendar-day projection for Home metrics, charts and chronology
nonisolated struct HomeOverview {
    struct Record: Identifiable, Sendable {
        let id: UUID
        let start: Date
        let duration: TimeInterval
        let talk: ProfileTalk?
        let pending: ConversationCaptureModel.Pending?
        var end: Date { start.addingTimeInterval(duration) }
        func seconds(in interval: DateInterval) -> TimeInterval {
            Self.seconds(start: start, end: end, in: interval)
        }
        fileprivate static func seconds(start: Date, end: Date, in interval: DateInterval) -> TimeInterval {
            max(0, min(end, interval.end).timeIntervalSince(max(start, interval.start)))
        }
        var title: String { talk.map { $0.title } ?? String(memina: "Conversation") }
        var status: String {
            if let talk {
                guard talk.transcript.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                    return String(memina: "Transcript unavailable")
                }
                return talk.isTranscriptExcerpt ? String(memina: "Transcript excerpt") : String(memina: "Transcript ready")
            }
            if pending?.failedOnServer == true { return String(memina: "Processing failed") }
            return pending?.jobID == nil ? String(memina: "Saved on iPhone") : String(memina: "Processing")
        }
    }
    struct Day: Identifiable {
        let date: Date
        let interval: DateInterval
        let records: [Record]
        var id: Date { date }
        var seconds: TimeInterval { records.reduce(0) { $0 + $1.seconds(in: interval) } }
    }
    let records: [Record]
    let now: Date
    let calendar: Calendar

    init(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending] = [], now: Date = .now, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        records = Self.project(talks: talks, pending: pending, now: now).records
    }

    struct Projection {
        let records: [Record]
        let latest: Record?
    }

    private enum Source {
        case talk(Int)
        case pending(Int)
    }

    /// A bounded projection still supplies the latest valid record across the entire library.
    static func project(talks: [ProfileTalk], pending: [ConversationCaptureModel.Pending], now: Date,
                        intersecting interval: DateInterval? = nil) -> Projection {
        var seen = Set<UUID>(minimumCapacity: talks.count + pending.count)
        var records: [Record] = []
        if interval == nil { records.reserveCapacity(talks.count + pending.count) }
        var latest: (id: UUID, start: Date, duration: TimeInterval, source: Source)?

        func makeRecord(id: UUID, start: Date, duration: TimeInterval, source: Source) -> Record {
            switch source {
            case .talk(let index):
                Record(id: id, start: start, duration: duration, talk: talks[index], pending: nil)
            case .pending(let index):
                Record(id: id, start: start, duration: duration, talk: nil, pending: pending[index])
            }
        }

        func append(id: UUID, start: Date, duration rawDuration: TimeInterval, source: Source) {
            // Record precedence is resolved before validating dates or durations.
            guard seen.insert(id).inserted, start <= now else { return }
            let duration = TalksOverview.validDuration(rawDuration)
            guard duration > 0 else { return }
            if let interval {
                if latest.map({ earlier($0.id, at: $0.start, than: id, at: start) }) ?? true {
                    latest = (id, start, duration, source)
                }
                guard Record.seconds(start: start, end: start.addingTimeInterval(duration), in: interval) > 0 else { return }
            }
            records.append(makeRecord(id: id, start: start, duration: duration, source: source))
        }

        for index in talks.indices {
            append(id: talks[index].id, start: talks[index].startedAt, duration: talks[index].duration, source: .talk(index))
        }
        for index in pending.indices where pending[index].imported != true {
            append(id: pending[index].id, start: pending[index].startedAt, duration: pending[index].duration, source: .pending(index))
        }
        records.sort { earlier($0.id, at: $0.start, than: $1.id, at: $1.start) }
        let last = latest.map { makeRecord(id: $0.id, start: $0.start, duration: $0.duration, source: $0.source) } ?? records.last
        return Projection(records: records, latest: last)
    }

    private static func earlier(_ first: UUID, at start: Date, than second: UUID, at otherStart: Date) -> Bool {
        start == otherStart ? first.uuidString < second.uuidString : start < otherStart
    }

    func day(_ date: Date) -> Day {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let interval = DateInterval(start: start, end: max(start, min(end, now)))
        return Day(date: start, interval: interval, records: records.filter { $0.seconds(in: interval) > 0 })
    }
}
