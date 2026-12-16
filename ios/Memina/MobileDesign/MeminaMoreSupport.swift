import SwiftUI

enum MeminaSupportAction {
    case talks, people, connection, library, export, settings, helpGuide, privacyGuide
}

/// Reads stored, authorized connections and the same band state the device screen shows.
enum MeminaMoreStatus {
    static func device(_ status: MeminaBandStatus) -> String {
        guard status.connected else { return String(memina: "Not connected") }
        guard let percent = status.batteryPercent, (0...100).contains(percent) else { return String(memina: "Connected") }
        return String(memina: "Connected, \(percent)% battery")
    }

    static func connections(_ connection: MeminaCalendarConnection) -> String {
        let names = MeminaCalendarProvider.allCases.filter { connection.isConnected($0) }.map(\.title)
        return names.isEmpty ? String(memina: "No apps connected") : names.joined(separator: ", ")
    }
}

private enum MeminaHelpTopic: String, CaseIterable, Identifiable {
    case processing, voice, connection, recording
    var id: String { rawValue }
    var title: String {
        switch self {
        case .processing: String(memina: "Conversation not processed")
        case .voice: String(memina: "A voice wasn't recognized")
        case .connection: String(memina: "Can’t connect to the server")
        case .recording: String(memina: "How to record a conversation")
        }
    }
    var detail: String {
        switch self {
        case .processing: String(memina: "Upload, transcript or summary")
        case .voice: String(memina: "Unknown speakers and possible matches")
        case .connection: String(memina: "Network and saved connection")
        case .recording: String(memina: "Start, pause and save a talk")
        }
    }
    var paragraphs: [String] {
        switch self {
        case .processing: [
            String(memina: "Open the conversation in Talks and check which stage is unfinished\nA saved transcript can still be available while a summary is processing"),
            String(memina: "If processing failed, check the server connection and use Retry when available\nYou can reuse the original recording")
        ]
        case .voice: [
            String(memina: "Listen to the original audio before relying on a speaker label\nAn unknown speaker or a possible match is not a confirmed identity"),
            String(memina: "Check their saved profile in People and connect to the server that enrolled their voice\nFor a new sample, record in a quiet room with only that person speaking")
        ]
        case .connection: [
            String(memina: "Open Server connection to check the saved address and token\nFor an address on your local network, check Memina’s Local Network permission in iPhone Settings")
        ]
        case .recording: [
            String(memina: "Choose Your recordings in the Library section of App settings\nThen open Talks and tap Record talk"),
            String(memina: "With Record with Memina band on, a talk uses the band microphone over Bluetooth, so keep the band close and switched on\nWithout a band, turn this setting off in App settings under Voice and the iPhone microphone records instead\nAllow microphone access when asked"),
            String(memina: "Use Pause to take a break and Finish to save\nYou can record offline and process when the server is reachable")
        ]
        }
    }
    var action: MeminaSupportAction {
        switch self {
        case .processing, .recording: .talks
        case .voice: .people
        case .connection: .connection
        }
    }
    var actionTitle: LocalizedStringResource {
        switch self {
        case .processing, .recording: "Open Talks"
        case .voice: "Open People"
        case .connection: "Server connection"
        }
    }
}

struct MeminaHelpView: View {
    let open: (MeminaSupportAction) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @State private var expanded: MeminaHelpTopic?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Find an answer and get back to your conversation")
                    .meminaText(.secondary).foregroundStyle(MeminaPieceTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 14) {
                    ForEach(MeminaHelpTopic.allCases) { topic in
                        topicView(topic)
                    }
                }
                MeminaSupportLink("Read the full guide", id: "help-full-guide") { open(.helpGuide) }
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("help-overview-scroll")
    }

    private func topicView(_ topic: MeminaHelpTopic) -> some View {
        let isExpanded = expanded == topic
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    expanded = isExpanded ? nil : topic
                }
            } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(topic.title).meminaText(.item)
                            .foregroundStyle(MeminaPieceTheme.text)
                        Text(topic.detail).meminaText(.caption)
                            .foregroundStyle(MeminaPieceTheme.muted)
                    }.fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    MeminaPieceIcon("chevron-down", size: 16, scales: false)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .foregroundStyle(MeminaPieceTheme.muted).accessibilityHidden(true)
                }.padding(.vertical, 14).frame(minHeight: 64).contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle.disclosure)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("help-\(topic.id)")
            if isExpanded {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(topic.paragraphs, id: \.self) { paragraph in
                        Text(paragraph).meminaText(.secondary)
                            .foregroundStyle(MeminaPieceTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    MeminaSupportLink(topic.actionTitle, id: "help-\(topic.id)-action", filled: true) {
                        open(topic.action)
                    }
                    if topic == .recording {
                        MeminaSupportLink("Library settings", id: "help-library") { open(.library) }
                        MeminaSupportLink("Microphone settings", id: "help-recording-settings") { open(.settings) }
                    } else if topic == .connection {
                        MeminaSupportLink("iPhone Settings", id: "help-iphone-settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    } else if topic == .processing {
                        MeminaSupportLink("Check server connection", id: "help-check-connection") { open(.connection) }
                    }
                }.padding(.top, 2).padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .meminaPanel(radius: MeminaMobileCorners.largeContainer)
    }
}

struct MeminaPrivacyOverviewView: View {
    let open: (MeminaSupportAction) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                section("On your iPhone", id: "privacy-local",
                        text: "Your recordings, saved conversations, name and photo are kept in the app's local storage")
                section("On your server", id: "privacy-server",
                        text: "Audio is sent to the connected server for transcription, speaker matching and summaries\nThe server stores results and enrolled voice profiles")
                VStack(alignment: .leading, spacing: 12) {
                    section("Deleting your data", id: "privacy-removal",
                            text: "Deleting a talk removes its copy from your iPhone\nThe server keeps any copy it already received")
                    MeminaSupportLink("Manage conversations in Talks", id: "privacy-open-talks") { open(.talks) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    section("Keep a copy", id: "privacy-copy",
                            text: "Export transcripts and summaries as txt from App settings\nAudio and voice profiles are not included")
                    MeminaSupportLink("Export conversations", id: "privacy-export", filled: true) { open(.export) }
                }
                MeminaSupportLink("Read the full privacy guide", id: "privacy-full-guide") { open(.privacyGuide) }
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("privacy-overview-scroll")
    }

    private func section(_ title: LocalizedStringResource, id: String, text: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MeminaSettingsHeading(title)
            Text(text).meminaText(.secondary)
                .foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(id)
        }
    }
}

private struct MeminaSupportLink: View {
    let title: LocalizedStringResource
    let id: String
    var filled = false
    let action: () -> Void

    init(_ title: LocalizedStringResource, id: String, filled: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.id = id; self.filled = filled; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(memina: title)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MeminaPieceIcon("arrow-right", size: 18, scales: false).accessibilityHidden(true)
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(MDSActionStyle(role: filled ? .secondary : .text, expands: true))
        .accessibilityIdentifier(id)
    }
}
