import SwiftUI
import EventKit

/// Refresh follows real changes, returning to the app, and local plan edits.
/// Automatic sync runs only while a calendar stays connected.
struct MeminaCalendarLifecycle: ViewModifier {
    let session: AppSession
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        content
            .task { refresh() }
            .onChange(of: phase) { _, value in if value == .active { refresh() } }
            .onChange(of: session.calendarPlans) { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
                guard session.calendars.settings.connected else { return }
                session.calendars.refresh()
            }
    }
    private func refresh() {
        // A disconnected calendar is never read or written in the background.
        guard session.calendars.settings.connected else { return }
        session.calendars.refresh()
        session.calendars.synchronize(plans: session.calendarPlans)
    }
}
