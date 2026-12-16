import SwiftUI
import UniformTypeIdentifiers

/// Product preferences. Test controls have their own destination.
struct MeminaAppSettingsView: View {
    var focusExport = false
    #if DEBUG
    var openTest: (() -> Void)?
    #endif

    @Environment(AppSession.self) private var session
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.meminaLaunchOptions) private var launchOptions
    @State private var preferences = MeminaAppPreferences.shared
    @State private var editor: Editor?
    @State private var language = MeminaLanguage.shared
    @State private var export: MeminaLibraryTextDocument?
    @State private var showsExport = false
    @State private var exportProgress: MeminaExportProgress?
    @State private var noticeShown = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var notice: String?
    @State private var proposedRetention: MeminaAudioRetention?
    private enum Editor { case time, language, retention }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    daySummary
                    app
                    data
                    #if DEBUG
                    if let openTest {
                        VStack(spacing: 0) {
                            MeminaSettingsDivider()
                            Button(action: openTest) {
                                MeminaSettingsRow("Test")
                                    .foregroundStyle(MeminaT3.muted)
                            }
                            .buttonStyle(MeminaSoftPressStyle())
                            .accessibilityIdentifier("settings-test")
                        }
                    }
                    #endif
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .foregroundStyle(MeminaT3.text)
            .accessibilityIdentifier("more-preferences-page")
            .onAppear {
                if focusExport { proxy.scrollTo("settings-data-section", anchor: .top) }
            }
        }
        .accessibilityHidden(proposedRetention != nil)
        .overlay {
            if let proposedRetention {
                BandConfirmationOverlay(title: String(memina: "Delete older audio automatically?"),
                    message: String(memina: "This includes existing recordings on this iPhone. Deleted audio cannot be restored. Transcripts and results stay."),
                    subject: String(memina: proposedRetention.title), confirmTitle: String(memina: "Apply"),
                    cancelTitle: String(memina: "Cancel"), identifier: "settings-audio-expiry",
                    cancel: { self.proposedRetention = nil }) {
                        preferences.audioRetention = proposedRetention
                        self.proposedRetention = nil
                    }
            }
        }
        .onDisappear { exportTask?.cancel(); exportTask = nil; exportProgress = nil }
        .fileExporter(isPresented: $showsExport, document: export, contentType: .plainText,
                      defaultFilename: "memina-conversations") { result in
            switch result {
            case .success: notice = String(memina: "Export saved")
            case .failure: notice = String(memina: "Could not save the export\nTry again")
            }
            export = nil
        }
    }

    private var daySummary: some View {
        MeminaDaySummaryBuilder(preferences: preferences, timeExpanded: editor == .time,
                                toggleTime: { toggle(.time) })
            .padding(.horizontal, 4)
    }

    private var app: some View {
        VStack(alignment: .leading, spacing: 0) {
            MeminaSettingsHeading("App").padding(.bottom, 4)
            MeminaDropdownField(title: "App language", options: MeminaAppLanguage.allCases.map {
                                    .init(title: .verbatim($0.title), flag: $0.flag)
                                },
                                selection: Binding(get: { MeminaAppLanguage.allCases.firstIndex(of: language.current) },
                                                   set: { if let index = $0 { language.current = MeminaAppLanguage.allCases[index] } }),
                                expanded: editor == .language, toggle: { toggle(.language) },
                                identifier: "settings-language")
            MeminaSettingsDivider()
            MDSSwitch(title: "Keep the screen on", detail: "While a talk is playing", isOn: $preferences.keepScreenAwake)
                .padding(.vertical, 6)
                .accessibilityHint("While a talk is playing")
                .accessibilityIdentifier("settings-keep-awake")
                .sensoryFeedback(.selection, trigger: preferences.keepScreenAwake)
            MeminaSettingsDivider()
            MDSSwitch(title: "Reduce animations", detail: systemReduceMotion
                      ? "Also enabled in iPhone accessibility settings" : nil, isOn: $preferences.reduceAnimations)
                .padding(.vertical, 6)
                .accessibilityHint("Simpler transitions and less movement")
                .accessibilityIdentifier("settings-reduce-motion")
                .sensoryFeedback(.selection, trigger: preferences.reduceAnimations)
        }
        .meminaText(.navigation)
        .padding(.horizontal, 4)
    }

    private var data: some View {
        VStack(alignment: .leading, spacing: 8) {
            MeminaSettingsHeading("Your data").padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                MeminaDropdownField(title: "Keep audio", options: MeminaAudioRetention.allCases.map { .init(title: $0.title) },
                    selection: retentionSelection, expanded: editor == .retention, toggle: { toggle(.retention) },
                    identifier: "settings-audio-retention")
                Text(memina: preferences.audioRetention == .forever
                     ? "Audio stays on this iPhone until you delete it."
                     : "Only processed audio on this iPhone expires. Transcripts and results stay.")
                    .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }.padding(.horizontal, 4)
            Button(action: startExport) {
                exportLabel
                    .padding(.horizontal, 12)
                    .meminaPanel()
            }
            .buttonStyle(MeminaSoftPressStyle())
            .disabled(session.people.profileTalks.isEmpty || exportProgress != nil)
            .accessibilityLabel("Export conversations")
            .accessibilityValue(exportProgress.map { String(memina: "Preparing \($0.done) of \($0.total)") } ?? String(memina: "txt file"))
            .accessibilityHint("Saves a text file\nAudio and voice profiles are not included")
            .accessibilityIdentifier("settings-export")
            if let notice {
                Text(notice).meminaText(.caption).foregroundStyle(MeminaT3.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .meminaGlyphDecode(trigger: "\(noticeShown) \(notice)", duration: 0.45)
                    .task(id: notice) { noticeShown += 1 }
                    .accessibilityIdentifier("settings-notice")
            }
        }
        .id("settings-data-section")
    }

    private var retentionSelection: Binding<Int?> {
        Binding(get: { MeminaAudioRetention.allCases.firstIndex(of: preferences.audioRetention) }, set: { index in
            guard let index else { return }
            let next = MeminaAudioRetention.allCases[index]
            let previous = preferences.audioRetention
            guard next != previous else { return }
            if next != .forever && (previous == .forever || next.rawValue < previous.rawValue) {
                proposedRetention = next
            } else {
                preferences.audioRetention = next
            }
        })
    }

    private func toggle(_ value: Editor) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
            editor = editor == value ? nil : value
        }
    }

    private var exportLabel: some View {
        HStack(spacing: 12) {
            let empty = session.people.profileTalks.isEmpty
            if exportProgress == nil {
                T3LoginIcon(name: "file-text", size: 18)
                    .foregroundStyle(MeminaT3.muted)
                    .frame(width: 32, height: 32)
            } else {
                MDSLoader(size: 18).frame(width: 32).accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                if let exportProgress {
                    MeminaGlyphProgressLabel(title: String(memina: "Preparing export"),
                                             share: Double(exportProgress.done) / Double(max(1, exportProgress.total)))
                } else {
                    Text("Export conversations")
                    Text(memina: empty ? "No talks yet" : "Transcripts and summaries")
                        .meminaText(.caption).foregroundStyle(MeminaT3.muted)
                }
            }
            .meminaText(.navigation)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(exportProgress.map { String(memina: "\($0.done) of \($0.total)") } ?? ".txt")
                .meminaText(.caption).monospacedDigit()
                .foregroundStyle(MeminaT3.muted).fixedSize()
                .contentTransition(.numericText())
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .opacity(session.people.profileTalks.isEmpty ? 0.6 : 1)
        .overlay { MeminaGlyphTrickle(active: exportProgress != nil).allowsHitTesting(false) }
    }

    /// Text is assembled off the main thread; the screen stays responsive for a large library.
    private func startExport() {
        guard exportProgress == nil else { return }
        let snapshot = session.people.profileTalks.map { MeminaExportTalk($0) }
        guard !snapshot.isEmpty else { return }
        notice = nil
        exportProgress = MeminaExportProgress(done: 0, total: snapshot.count)
        exportTask = Task {
            #if DEBUG
            // A small sample library finishes at once; the paced check shows each step of the progress.
            if launchOptions.contains(.exportPaced) {
                for done in 1...snapshot.count {
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled else { return }
                    exportProgress = MeminaExportProgress(done: done, total: snapshot.count)
                }
            }
            #endif
            let text = await MeminaLibraryTextDocument.text(for: snapshot) { done in
                Task { @MainActor in
                    if exportProgress != nil { exportProgress = MeminaExportProgress(done: done, total: snapshot.count) }
                }
            }
            guard !Task.isCancelled else { return }
            exportProgress = nil; exportTask = nil
            export = MeminaLibraryTextDocument(text: text)
            showsExport = true
        }
    }

}

#if DEBUG
struct MeminaTestSettingsView: View {
    var openVoice: () -> Void

    @Environment(\.startMeminaOnboardingPreview) private var startOnboarding
    @State private var preferences = MeminaAppPreferences.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    MeminaSettingsHeading("Library")
                    MeminaLibrarySwitch()
                }
                VStack(alignment: .leading, spacing: 8) {
                    MeminaSettingsHeading("Recording")
                    VStack(spacing: 0) {
                        MDSSwitch(title: "Record with Memina band", detail: preferences.recordsWithBand
                                  ? "Talks use the band microphone over Bluetooth" : "Talks use the iPhone microphone",
                                  isOn: $preferences.recordsWithBand)
                            .meminaText(.navigation)
                            .padding(.vertical, 6)
                            .accessibilityIdentifier("settings-record-band")
                        MeminaSettingsDivider()
                        Button(action: openVoice) {
                            MeminaSettingsRow("Update voice profile")
                        }
                        .buttonStyle(MeminaSoftPressStyle())
                        .accessibilityHint("Opens your voice profile")
                        .accessibilityIdentifier("settings-voice-profile")
                    }
                    .padding(.horizontal, 12)
                    .meminaPanel()
                }
                if let startOnboarding {
                    Button(action: startOnboarding) {
                        MeminaSettingsRow("Start onboarding")
                            .padding(.horizontal, 12)
                            .meminaPanel()
                    }
                    .buttonStyle(MeminaSoftPressStyle())
                    .accessibilityIdentifier("dev-start-onboarding")
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("settings-test-scroll")
    }
}
#endif

struct MeminaSettingsDivider: View {
    var body: some View {
        Rectangle().fill(MeminaT3.border).frame(height: 1).accessibilityHidden(true)
    }
}

struct MeminaSettingsRow: View {
    let title: LocalizedStringResource

    init(_ title: LocalizedStringResource) {
        self.title = title
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(memina: title)
                .meminaText(.navigation)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            T3LoginIcon(name: "chevron-right", size: 16).foregroundStyle(MeminaT3.muted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(.rect)
    }
}

private struct MeminaExportProgress: Equatable {
    let done: Int
    let total: Int
}

/// Settings groups use type hierarchy and proximity instead of separator rules.
struct MeminaSettingsHeading: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    init(_ title: LocalizedStringResource, detail: LocalizedStringResource? = nil) {
        self.title = title; self.detail = detail
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(memina: title).meminaText(.section).foregroundStyle(MeminaPieceTheme.text)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(memina: detail).meminaText(.caption).foregroundStyle(MeminaPieceTheme.muted)
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

/// A sendable copy of the exported fields, taken on the main actor before formatting starts.
nonisolated struct MeminaExportTalk: Sendable {
    let title: String
    let startedAt: Date
    let summary: String
    let lines: [Line]
    nonisolated struct Line: Sendable {
        let offset: Double
        let text: String
    }

    @MainActor init(_ talk: ProfileTalk) {
        title = talk.title
        startedAt = talk.startedAt
        summary = talk.summary
        lines = talk.transcript.map { Line(offset: $0.offset, text: $0.text) }
    }
}

struct MeminaLibraryTextDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    var text: String

    init(text: String) { self.text = text }

    /// Synchronous form kept for small libraries and tests.
    @MainActor init(talks: [ProfileTalk]) {
        text = Self.format(talks.map { MeminaExportTalk($0) })
    }

    /// Formats off the calling actor and reports progress every few talks.
    @concurrent nonisolated static func text(for talks: [MeminaExportTalk],
                                 progress: @escaping @Sendable (Int) -> Void) async -> String {
        format(talks, progress: progress)
    }

    nonisolated static func format(_ talks: [MeminaExportTalk], progress: (@Sendable (Int) -> Void)? = nil) -> String {
        var parts: [String] = []
        parts.reserveCapacity(talks.count)
        for (index, talk) in talks.sorted(by: { $0.startedAt > $1.startedAt }).enumerated() {
            if Task.isCancelled { break }
            var lines = [talk.title, talk.startedAt.formatted(.iso8601), ""]
            if !talk.summary.isEmpty { lines += [String(memina: "Summary"), talk.summary, ""] }
            if !talk.lines.isEmpty {
                lines.append(String(memina: "Transcript"))
                lines += talk.lines.sorted { $0.offset < $1.offset }.map { line in
                    let seconds = Int(min(Double(Int.max / 2), max(0, line.offset.isFinite ? line.offset : 0)))
                    let stamp = String(format: "%02d:%02d", seconds / 60, seconds % 60)
                    return "[\(stamp)] \(line.text)"
                }
            }
            parts.append(lines.joined(separator: "\n"))
            if (index + 1) % 25 == 0 || index + 1 == talks.count { progress?(index + 1) }
        }
        return parts.joined(separator: "\n\n--------\n\n")
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        self.text = text
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
