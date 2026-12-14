import SwiftUI
import UIKit

struct MeminaMeetingReminderHost: ViewModifier {
    let reminders: MeminaMeetingReminders
    let topInset: CGFloat
    let bottomInset: CGFloat
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(reminders.presentation != nil)
            .overlay {
                MeminaAnchoredPanel(source: reminders.presentation?.frame, topInset: topInset,
                                    bottomInset: bottomInset, placement: .over,
                                    maxWidth: typeSize.isAccessibilitySize ? nil : 224, close: close) {
                    if let presentation = reminders.presentation {
                        MeminaMeetingReminderPanel(presentation: presentation, reminders: reminders, close: close)
                            .id(presentation.target.id)
                    }
                }
            }
            .onChange(of: scenePhase) {
                if scenePhase == .background { reminders.presentation = nil }
            }
            .onDisappear { reminders.presentation = nil }
    }

    private func close() {
        if !reminders.isUpdating { reminders.presentation = nil }
    }
}

private struct MeminaMeetingReminderPanel: View {
    let presentation: MeminaMeetingReminders.Presentation
    let reminders: MeminaMeetingReminders
    let close: () -> Void
    @State private var error: LocalizedStringResource?
    @State private var needsSettings = false
    @AccessibilityFocusState private var panelFocused: Bool
    @Environment(\.calendar) private var calendar
    @Environment(\.openURL) private var openURL
    private let inset: CGFloat = 8
    private var radius: CGFloat {
        MeminaMobileCorners.innerRadius(outerRadius: MeminaMobileCorners.container, inset: inset)
    }
    private var target: MeminaMeetingReminderTarget { presentation.target }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = presentation.currentTime
            ViewThatFits(in: .vertical) {
                contents(now: now).fixedSize(horizontal: false, vertical: true)
                ScrollView { contents(now: now) }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .meminaPanel()
        .clipShape(MeminaSquircle(cornerRadius: MeminaMobileCorners.container))
        .shadow(color: .black.opacity(0.56), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(memina: LocalizedStringResource("Remind me", table: "HomePlaceholders")))
        .accessibilityIdentifier("home-meeting-reminder-panel")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .accessibilityFocused($panelFocused)
        .onAppear { panelFocused = true }
    }

    private func contents(now: Date) -> some View {
        let selection = reminders.selection(for: target, now: now, scope: presentation.scope)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                dateHeading
                ForEach(MeminaMeetingReminderTime.available(for: target, now: now)) { timing in
                    let choice = MeminaMeetingReminderChoice.preset(timing)
                    let title = timing == .start && target.kind == .task
                        ? String(memina: LocalizedStringResource("At due time", table: "HomeDrafts")) : timing.label
                    let date = choice.date(for: target)
                    let format = calendar.isDate(date, inSameDayAs: target.start) ? "HH:mm" : "MMM d, HH:mm"
                    option(title, detail: ProfileCopy.date(date, format: format),
                           selected: selection == choice, id: "home-meeting-reminder-\(timing.rawValue)") { save(choice) }
                        .meminaHomeArrival(.label, order: timing == .start ? 0 : 1, on: .mount)
                }
                if selection != nil {
                    option(String(memina: LocalizedStringResource("Remove reminder", table: "HomePlaceholders")),
                           color: T3LoginTheme.error, id: "home-meeting-reminder-remove") {
                        reminders.remove(target, scope: presentation.scope)
                        close()
                    }
                }
            }
            if reminders.isUpdating {
                ProgressView()
                    .tint(T3LoginTheme.muted)
                    .frame(maxWidth: .infinity)
            }
            if let error {
                Text(memina: error)
                    .meminaText(.caption)
                    .foregroundStyle(T3LoginTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home-meeting-reminder-error")
            }
            if needsSettings {
                option(String(memina: "Open Settings"), icon: "arrow-up-right", id: "home-meeting-reminder-settings") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                }
            }
        }
        .padding(inset)
        .disabled(reminders.isUpdating)
    }

    private var dateHeading: some View {
        HStack(spacing: 6) {
            T3LoginIcon(name: "clock", size: 14)
                .accessibilityHidden(true)
            Text(target.start, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                .meminaText(.counter)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home-meeting-reminder-date")
        }
        .foregroundStyle(T3LoginTheme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(T3LoginTheme.border).frame(height: 1)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
    }

    private func option(_ text: String, detail: String? = nil, icon: String? = nil, selected: Bool = false,
                        color: Color = T3LoginTheme.text, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: text).meminaText(.segment(selected: selected))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let detail {
                    Text(verbatim: detail).meminaText(.counter)
                        .monospacedDigit().foregroundStyle(T3LoginTheme.muted)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
                if let mark = selected ? "check" : icon {
                    T3LoginIcon(name: mark, size: 16)
                        .foregroundStyle(selected ? T3LoginTheme.link : T3LoginTheme.muted)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(color)
            .padding(.horizontal, 8).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle(selected: selected, radius: radius))
        .accessibilityLabel(text)
        .accessibilityValue(detail ?? "")
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save(_ choice: MeminaMeetingReminderChoice) {
        error = nil
        needsSettings = false
        Task {
            do {
                try await reminders.set(choice, target: target, now: presentation.currentTime, scope: presentation.scope)
                close()
            } catch MeminaMeetingReminders.Failure.notificationsOff {
                error = LocalizedStringResource("Turn on notifications in Settings to set a reminder", table: "HomePlaceholders")
                needsSettings = true
            } catch {
                self.error = LocalizedStringResource("Could not set the reminder", table: "HomePlaceholders")
            }
        }
    }
}
