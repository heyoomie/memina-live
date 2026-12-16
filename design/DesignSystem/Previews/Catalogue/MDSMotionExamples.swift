#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Charts

struct MDSMotionExamples: View {
    var id: String
    @State private var text = ""
    @State private var expanded = false
    @State private var completed = false
    @State private var detail = false
    @State private var order = ["Research questions", "Release notes", "A walk after work"]
    @State private var chartUpdated = false
    @State private var archived = false
    @State private var toast = MDSToastStore()
    @Environment(\.mdsTheme) private var theme
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let component = componentForMotion[id] { MDSGalleryExamples(slug: component) }
            else {
                switch id {
                case "busy-action", "recovery": MDSAsyncExamples(kind: id)
                case "composer":
                    MDSComposer(text: $text) {
                        VStack(alignment: .leading, spacing: 16) { Text("Thursday").font(MDSFont.title); Text("Review the release notes with Maya."); Text("Reading stays in place.").foregroundStyle(theme.secondary) }
                    } send: { if !text.isEmpty { toast.show("Note saved"); text = "" } }.frame(height: 350)
                    MDSToast(store: toast)
                case "detail":
                    MDSExample(title: "Open a conversation") {
                        MDSDetailTransition(showing: $detail) {
                            MDSButton(title: "Planning the next release", role: .secondary) { detail = true }
                        } detail: {
                            VStack(alignment: .leading, spacing: 16) {
                                BandBackButton { detail = false }
                                Text("Planning the next release").font(MDSFont.title)
                                Text("Maya and you agreed to review the notes on Thursday.")
                            }
                        }.frame(minHeight: 200, alignment: .topLeading)
                    }
                case "list": MDSListMotionExample()
                case "disclosure":
                    MDSExample(title: "Reveal a detail") {
                        VStack(alignment: .leading, spacing: 12) {
                            MDSDisclosure(title: "Decisions", expanded: $expanded) { VStack(alignment: .leading, spacing: 12) { Text("Review the release notes on Thursday."); Text("Maya will bring the research questions.") } }
                            Text("Next: plan the review").foregroundStyle(theme.secondary)
                        }
                    }
                case "reorder":
                    MDSExample(title: "Reorder without a restart") {
                        VStack(alignment: .leading, spacing: 20) {
                            ForEach(order, id: \.self) { item in Text(item).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) } }
                            MDSButton(title: "Rotate order", role: .secondary) { withAnimation(motion.settle) { order.append(order.removeFirst()) } }
                        }
                    }
                case "milestone":
                    MDSExample(title: "A quiet milestone") {
                        VStack(spacing: 16) {
                            MDSIcon(completed ? "star-filled" : "star", size: 40).foregroundStyle(completed ? theme.accentText : theme.secondary)
                                .opacity(completed || motion.reduced ? 1 : 0.25)
                                .scaleEffect(completed || motion.reduced ? 1 : 0.94).animation(motion.settle, value: completed)
                            Text("One week connected").font(MDSFont.body(weight: .medium))
                            MDSButton(title: completed ? "Reset" : "Complete milestone") { completed.toggle() }
                        }.frame(maxWidth: .infinity)
                    }
                case "chart": chart
                case "reading":
                    MDSExample(title: "Reading stays still") {
                        VStack(alignment: .leading, spacing: 20) {
                            MDSRichText(markdown: "**Thursday review**\n\nYou agreed to review the release notes with Maya. Keep the context close to the next step.\n\nYour text and its reading position stay still while the surrounding state changes.")
                            MDSButton(title: completed ? "Saved" : "Save note", role: .secondary) { completed.toggle() }
                        }
                    }
                case "swipe":
                    MDSExample(title: "Reveal before acting") {
                        VStack(spacing: 16) {
                            if !archived {
                                MDSSwipeAction(title: "Archive", action: { archived = true; toast.show("Conversation archived", actionTitle: "Undo") { archived = false } }) {
                                    VStack(alignment: .leading, spacing: 4) { Text("Planning the next release"); Text("Maya Chen").font(MDSFont.caption()).foregroundStyle(theme.secondary) }
                                }
                            }
                            MDSToast(store: toast)
                        }
                    }
                case "mi":
                    MDSExample(title: "Mi stays alive, quietly") {
                        VStack(spacing: 20) { MDSMi(); Text("A familiar presence, without taking your attention.").foregroundStyle(theme.secondary).multilineTextAlignment(.center) }.frame(maxWidth: .infinity)
                    }
                default: EmptyView()
                }
            }
        }
    }
    private var chart: some View {
        MDSExample(title: "A chart keeps its identity") {
            VStack(alignment: .leading, spacing: 20) {
                Chart {
                    ForEach(0..<6, id: \.self) { i in
                        BarMark(x: .value("Day", String(i + 1)), y: .value("Value", (chartUpdated ? [3, 7, 5, 10, 9, 12] : [2, 4, 6, 5, 8, 9])[i]), stacking: .unstacked).foregroundStyle(by: .value("Series", "Blue"))
                            .position(by: .value("Series", "Blue")).cornerRadius(3)
                        BarMark(x: .value("Day", String(i + 1)), y: .value("Value", (chartUpdated ? [2, 4, 4, 6, 7, 8] : [1, 3, 2, 5, 4, 6])[i]), stacking: .unstacked).foregroundStyle(by: .value("Series", "Orange"))
                            .position(by: .value("Series", "Orange")).cornerRadius(3)
                    }
                }.chartForegroundStyleScale(["Blue": MDSTheme.chartBlue, "Orange": MDSTheme.chartOrange])
                    .chartYScale(domain: 0...12).chartXScale(domain: (1...6).map(String.init)).frame(height: 200)
                    .animation(motion.settle, value: chartUpdated)
                MDSButton(title: "Update values", role: .secondary) { chartUpdated.toggle() }
            }
        }
    }
    private var componentForMotion: [String: String] {
        ["press": "button", "icon-fill": "icon-button", "checkbox": "checkbox", "radio": "radio", "switch": "switch", "segmented": "segmented", "tabs": "tabs", "validation": "field", "typing": "textarea", "search": "search", "inline-edit": "inline-edit", "dock": "tab-bar", "calendar": "date-picker", "time": "time-picker", "date": "date-navigation", "steps": "step-indicator", "select": "select", "menu": "menu", "popover": "popover", "sheet": "sheet", "toast": "toast", "loader": "loader", "progress": "progress", "skeleton": "skeleton", "attachment": "attachment", "slider": "slider", "sheet-drag": "sheet"]
    }
}

private struct MDSListMotionExample: View {
    struct Row: Identifiable { var id: String; var time: String }
    var body: some View {
        MDSExample(title: "Append without losing your place") {
            MDSPagedContent(initial: [Row(id: "Planning the next release", time: "10:24"), Row(id: "A walk after work", time: "Yesterday")]) { current in
                try await Task.sleep(for: .milliseconds(400))
                guard current.count == 2 else { return [] }
                return [Row(id: "Research questions", time: "Earlier this week"), Row(id: "Dinner plans", time: "Earlier this week"), Row(id: "Thursday catch-up", time: "Earlier this week")]
            } row: { item in
                VStack(alignment: .leading, spacing: 8) { Text(item.id); Text(item.time).font(MDSFont.caption()) }
            }
        }
    }
}
#endif
