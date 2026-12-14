import SwiftUI

struct TalkRoute: Identifiable, Hashable {
    let id: UUID
    var lineID: UUID? = nil
    var opensTranscript = false
    /// "Read transcript" opens the whole text, not Live at the start of the recording.
    var fullText = false
}

/// Shared destination from Talks, People and Search
struct TalkDetailView: View {
    let talkID: UUID
    @Bindable var store: PeopleStore
    var opensTranscript = false
    var fullText = false
    /// Opens Full text at this passage, as a search match does.
    var lineID: UUID? = nil
    var workspace: MeminaLibraryWorkspace? = nil
    var body: some View {
        MeminaTalkDetailView(talkID: talkID, store: store, opensTranscript: opensTranscript,
                             fullText: fullText, initialSourceLine: lineID, workspace: workspace)
    }
}

struct TalkPageHeader: View {
    let title: String
    let identifier: String
    let back: () -> Void
    var body: some View {
        BandPageHeader(title: title, back: back, backIdentifier: identifier) { EmptyView() }
    }
}
