import SwiftUI

struct MeminaHomeNotice: Identifiable, Equatable {
    enum ID: Hashable {
        case recording, bandSync, upload, processing, battery, settings, sampleSync
        case summary(Date)

        var resetsWhenResolved: Bool {
            switch self {
            case .recording, .bandSync, .upload, .processing, .battery: true
            default: false
            }
        }
    }

    enum Action: Hashable {
        case resume, capture, band, mac, recordings, settings, summary
    }

    let id: ID
    let title: String
    let detail: String
    let icon: String
    let rim: MeminaHomeNoticeRim.Finish
    let action: Action
    let actionLabel: String
    init(_ id: ID, _ title: LocalizedStringResource, _ detail: String, icon: String,
         rim: MeminaHomeNoticeRim.Finish, action: Action, label: LocalizedStringResource) {
        self.id = id
        self.title = String(memina: title)
        self.detail = detail
        self.icon = icon
        self.rim = rim
        self.action = action
        self.actionLabel = String(memina: label)
    }
}

struct MeminaHomeNotices: View {
    var isVisible: Bool
    let open: (MeminaHomeNotice.Action, MeminaDayReview?) -> Void

    @Environment(AppSession.self) private var session
    @Environment(\.meminaLaunchOptions) private var options
    @AppStorage("memina.home.reviewedSettings") private var reviewedSettings = false
    @AppStorage("memina.home.reviewedSummaryDay") private var reviewedSummaryDay = 0.0
    @State private var digest: MeminaDayReview?
    @State private var loadedDigest: DigestKey?
    @State private var dismissed: Set<MeminaHomeNotice.ID> = []

    private struct LibraryKey: Equatable {
        let store: ObjectIdentifier
        let revision: Int
        let language: MeminaAppLanguage
    }

    private struct DigestKey: Equatable {
        let library: LibraryKey
        let day: Date
        let sections: MeminaReviewSections
        let pending: [ConversationCaptureModel.Pending]
    }

    private var fixture: Bool { options.contains(.homeNoticeCards) }
    private var showsRealLibrary: Bool { !session.demoEnabled || session.usesOwnLibrary }
    private var updatesQueue: Bool { isVisible && (showsRealLibrary || fixture) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let store = session.people
            let library = LibraryKey(store: ObjectIdentifier(store), revision: store.revision, language: MeminaLanguage.shared.current)
            let day = summaryDay(at: tick.date)
            let pending = showsRealLibrary && !fixture ? session.pendingRecordings : []
            let digestKey = DigestKey(library: library, day: day, sections: MeminaAppPreferences.shared.reviewSections, pending: pending)
            let currentlyReady = loadedDigest == digestKey ? digest : nil
            let items = cards(pending: pending, review: currentlyReady)
            let visibleItems = items.filter { !dismissed.contains($0.id) }
            let activeAlerts = Set(items.lazy.map(\.id).filter(\.resetsWhenResolved))

            MeminaHomeNoticeDeck(cards: visibleItems, isVisible: isVisible, open: { item in
                activate(item, review: currentlyReady)
            }, dismiss: { dismissed.insert($0.id) })
            .onChange(of: activeAlerts) { previous, current in
                // A resolved device issue can surface again if it recurs.
                dismissed.subtract(previous.subtracting(current))
            }
            .task(id: updatesQueue ? digestKey : nil) {
                guard updatesQueue, loadedDigest != digestKey else { return }
                let snapshot = MeminaHomeDashboardSnapshot(talks: store.profileTalks, pending: pending,
                    people: store.visiblePeople, plans: store.profilePlans,
                    filter: .init(range: day...day), now: tick.date)
                let prepared = fixture ? MeminaDayReview.demoReading(snapshot, plans: store.profilePlans)
                    : MeminaDayReview.prepare(snapshot, plans: store.profilePlans)
                digest = prepared?.including(digestKey.sections)
                loadedDigest = digestKey
            }
        }
    }

    private func activate(_ item: MeminaHomeNotice, review: MeminaDayReview?) {
        if !fixture && !options.isIsolated {
            if item.action == .settings { reviewedSettings = true }
            if item.action == .summary, let review { reviewedSummaryDay = review.date.timeIntervalSince1970 }
        }
        open(item.action, review)
    }

    private func summaryDay(at now: Date) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let minutes = min(1_439, max(0, MeminaAppPreferences.shared.summaryMinutes))
        let scheduled = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: today) ?? today
        return fixture || now >= scheduled ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    private func cards(pending: [ConversationCaptureModel.Pending], review: MeminaDayReview?) -> [MeminaHomeNotice] {
        if fixture {
            var examples: [MeminaHomeNotice] = [
                .init(.recording, "Recording paused", Self.bandDisconnectedDetail,
                      icon: "mic-off", rim: .coral, action: .capture, label: "Open talk"),
                .init(.sampleSync, "2 recordings waiting to sync", String(memina: "Audio is saved on this iPhone"),
                      icon: "rotate-cw", rim: .blue, action: .mac, label: "Check server"),
                Self.battery(12), Self.settings
            ]
            if let review { examples.append(Self.summary(for: review.date)) }
            return Array(examples.prefix(max(0, options.integer(after: .homeNoticeCards) ?? examples.count)))
        }

        var items: [MeminaHomeNotice] = []
        let audio = session.activeCapture.audio
        if audio.state == .paused, let reason = audio.errorMessage, !reason.isEmpty {
            let reconnects = audio.recordingSource == .band && audio.bandFailure != nil
            let detail = audio.recordingSource == .band && audio.bandFailure == .disconnected
                ? Self.bandDisconnectedDetail : reason.replacingOccurrences(of: "\n", with: " ")
            items.append(.init(.recording, "Recording paused", detail,
                               icon: "mic-off", rim: .coral, action: audio.isResuming ? .capture : .resume,
                               label: audio.isResuming ? "Open talk" : reconnects ? "Reconnect" : "Resume"))
        }
        if let syncIssue = session.bandArchive?.errorMessage, !syncIssue.isEmpty {
            items.append(.init(.bandSync, "Band sync needs attention", syncIssue,
                               icon: "rotate-cw", rim: .amber, action: .band, label: "Check band"))
        }
        let waiting = pending.filter { $0.imported != true && $0.rejected != true && $0.jobID == nil &&
            ($0.failedOnServer || $0.bandArchiveID != nil) }
        if !waiting.isEmpty, !session.activeCapture.isBusy {
            let title: LocalizedStringResource = waiting.count == 1 ? "1 recording waiting to sync" : "\(waiting.count) recordings waiting to sync"
            let paired = session.serverPairing.client != nil
            items.append(.init(.upload, title, String(memina: "Audio is saved on this iPhone"), icon: "rotate-cw",
                               rim: .blue, action: paired ? .recordings : .mac,
                               label: paired ? "Open Talks" : "Check server"))
        }
        let failed = pending.filter { $0.failedOnServer && $0.jobID != nil && $0.rejected != true }.count
        if failed > 0, !session.activeCapture.isBusy {
            let title: LocalizedStringResource = failed == 1 ? "Couldn’t process recording" : "\(failed) recordings need review"
            items.append(.init(.processing, title, String(memina: "Audio is saved on this iPhone"),
                               icon: "triangle-alert", rim: .amber, action: .recordings, label: "Open Talks"))
        }
        let band = session.bandStatus
        if band.connected, let percent = band.batteryPercent, (0...20).contains(percent) { items.append(Self.battery(percent)) }
        if !options.isIsolated && !reviewedSettings { items.append(Self.settings) }
        if showsRealLibrary, let review, review.date.timeIntervalSince1970 != reviewedSummaryDay {
            items.append(Self.summary(for: review.date))
        }
        return items
    }

    private static var settings: MeminaHomeNotice {
        .init(.settings, "Review your settings", String(memina: "Set your Daily Summary time"),
              icon: "settings", rim: .green, action: .settings, label: "Open settings")
    }

    private static var bandDisconnectedDetail: String { String(memina: "Band disconnected. Audio kept.") }

    private static func summary(for day: Date) -> MeminaHomeNotice {
        .init(.summary(day), "Daily Summary", String(memina: "Your day in one place"),
              icon: "file-text", rim: .blue, action: .summary, label: "Read")
    }

    private static func battery(_ percent: Int) -> MeminaHomeNotice {
        .init(.battery, "Charge your band", String(memina: "\(percent)% battery remaining"),
              icon: "battery", rim: .amber, action: .band, label: "Open band")
    }

}
