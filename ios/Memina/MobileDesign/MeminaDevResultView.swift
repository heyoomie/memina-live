import SwiftUI

/// Real recordings use the same detail, participants and summary as every Talk. The
/// workspace adds result recovery (check or retry summary and analysis) inside Overview.
struct MeminaDevResultView: View {
    let talkID: UUID
    @Bindable var workspace: MeminaLibraryWorkspace

    var body: some View {
        MeminaTalkDetailView(talkID: talkID, store: workspace.store, workspace: workspace)
    }
}
