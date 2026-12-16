#if DEBUG
import SwiftUI

extension MotionScenes {
    @ViewBuilder var navigation: some View {
        switch study {
        case .dock:
            let selection = frame.time < 0.3 ? AppTab.home : frame.time < 1 ? .conversations : frame.time < 1.65 ? .people : .more
            VStack(spacing: 30) {
                Text(verbatim: selection.title).meminaText(.screenTitle)
                    .id(selection).transition(.opacity)
                MeminaBottomBar(selection: .constant(selection), openAssistant: {}, reduceMotionOverride: frame.reduced)
                    .frame(height: 74)
                    .transaction(value: selection) { transaction in
                        // Override the dock's implicit transition only in this preview.
                        transaction.disablesAnimations = true
                        transaction.animation = frame.playbackRate > 0
                            ? frame.animation(0.21, base: T3LoginTheme.transition)?.speed(frame.playbackRate)
                            : nil
                    }
            }
        case .day:
            HStack(spacing: 12) {
                T3LoginIcon(name: "chevron-left")
                ZStack {
                    Text(verbatim: "Today").offset(x: -16 * amount * distance).opacity(visible)
                    Text(verbatim: "Tomorrow").offset(x: 16 * (1 - amount) * distance).opacity(fraction)
                }.frame(width: 125, height: 40).background(MeminaT3.raised, in: .rect(cornerRadius: 12))
                T3LoginIcon(name: "chevron-right")
            }.padding(6).meminaPanel()
        case .keyboard:
            VStack(spacing: 6) {
                row("Ask Mi", "mic")
                VStack(spacing: 6) {
                    ForEach([10, 9, 7], id: \.self) { count in
                        HStack(spacing: 4) {
                            ForEach(0..<count, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 4).fill(MeminaT3.raised).frame(width: 23, height: 22)
                            }
                        }
                    }
                    Capsule().fill(MeminaT3.raised).frame(width: 120, height: 20)
                }.frame(maxWidth: .infinity).padding(.vertical, 10).meminaPanel()
                    .frame(height: frame.reduced ? (fraction > 0.5 ? 130 : 0) : max(0, 130 * amount), alignment: .top)
                    .clipped().opacity(fraction)
            }.frame(height: 246, alignment: .bottom)
        default:
            let current = study == .back ? 1 - amount : amount
            let slide = study == .paging ? 300.0 : 32.0
            let move = frame.reduced ? 0 : slide * (frame.variant == .quiet ? 0.5 : 1)
            ZStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: study == .paging ? "Tasks" : "Talks").meminaText(.title)
                    row("Planning the release", "audio-lines")
                    row("Friday review", "audio-lines")
                }.offset(x: -current * move).opacity(1 - current)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        T3LoginIcon(name: "chevron-left")
                        Text(verbatim: study == .paging ? "Meetings" : "Planning the release")
                        Spacer()
                    }
                    row("Maya Chen", "user-round")
                    row("Friday, 11:00", "calendar-days")
                }.frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(MeminaT3.background)
                    .scaleEffect(1 - (1 - current) * 0.06 * distance, anchor: .leading)
                    .offset(x: (1 - current) * move).opacity(current)
            }.clipped()
        }
    }

    @ViewBuilder var panel: some View {
        let bottom = study == .sheet || study == .toast
        let popup = study == .calendar || study == .menu || study == .reminder
        ZStack(alignment: bottom ? .bottom : .center) {
            VStack(spacing: 10) {
                row("Planning the release", study == .reminder ? "bell" : "calendar-days", trailing: "16:30")
                row("Review the checklist", "square-check-big")
                row("Notes from Maya", "file-text")
            }.opacity(1 - fraction * 0.65)
            panelContent
                .padding(14).meminaPanel(fill: MeminaT3.raised)
                .padding(.horizontal, bottom ? 0 : 20)
                .scaleEffect(bottom ? 1 : 1 - (1 - amount) * 0.12 * distance, anchor: popup ? .topLeading : .center)
                .offset(y: bottom ? (1 - amount) * (study == .toast ? 12 : 105) * distance : 0)
                .opacity(fraction)
        }.padding(.vertical, 8).clipped()
    }

    @ViewBuilder private var panelContent: some View {
        switch study {
        case .calendar:
            VStack(spacing: 14) {
                Text(verbatim: "Декабрь").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(0..<3) { week in
                    HStack(spacing: 0) {
                        ForEach(1...7, id: \.self) { d in
                            let day = week * 7 + d
                            Text(verbatim: "\(day)").meminaText(.secondary)
                                .frame(width: 28, height: 28).background(day == 12 ? MeminaT3.primary : .clear, in: .circle)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        case .toast:
            HStack {
                T3LoginIcon(name: "check").foregroundStyle(MeminaT3.success)
                Text(verbatim: "Задача выполнена")
                Spacer()
                Text(verbatim: "Undo").foregroundStyle(color)
            }
        case .alert:
            VStack(spacing: 16) {
                Text(verbatim: "Удалить задачу?")
                Text(verbatim: "Review the checklist").motionCaption()
                HStack {
                    Text(verbatim: "Отмена")
                    Spacer()
                    Text(verbatim: "Удалить").foregroundStyle(MeminaT3.error)
                }.padding(.horizontal, 12)
            }
        default:
            let reminder = study == .reminder
            VStack(spacing: 12) {
                if study == .sheet { Capsule().fill(MeminaT3.muted).frame(width: 36, height: 4) }
                HStack {
                    T3LoginIcon(name: reminder ? "bell" : "bookmark")
                    Text(verbatim: reminder ? "За 15 минут" : "Сохранить")
                    Spacer()
                }
                Divider()
                HStack {
                    T3LoginIcon(name: reminder ? "clock" : "share-2")
                    Text(verbatim: reminder ? "За час" : "Поделиться")
                    Spacer()
                }
                if study == .sheet {
                    Divider()
                    Text(verbatim: "Отмена").foregroundStyle(color)
                }
            }
        }
    }
}
#endif
