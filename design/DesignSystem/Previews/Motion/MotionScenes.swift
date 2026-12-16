#if DEBUG
import SwiftUI

/// Small, reversible studies. Live product screens and the original MDS views are separate.
struct MotionScenes: View {
    let frame: MotionFrame
    var study: MotionStudy { frame.study }
    var amount: Double { frame.pulse(0.3, 1.65, 0.26) }
    var fraction: Double { min(1, max(0, amount)) }
    var distance: Double { frame.distance }
    var visible: Double { 1 - fraction }
    var color: Color { MeminaT3.link }

    var body: some View {
        Group {
            switch study.group {
            case .controls: controls
            case .lists: lists
            case .navigation: navigation
            case .panels: panel
            case .state: state
            case .details: details
            default: EmptyView()
            }
        }
        .environment(\.meminaPieceReduceMotion, frame.reduced)
        .frame(maxWidth: .infinity, minHeight: 264)
        .meminaText(.item)
        .allowsHitTesting(false)
    }

    func row(_ title: String, _ icon: String, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            T3LoginIcon(name: icon, size: 19).foregroundStyle(color)
            Text(verbatim: title)
            Spacer(minLength: 4)
            if let trailing { Text(verbatim: trailing).motionCaption() }
        }.padding(.horizontal, 16).frame(minHeight: 58).meminaPanel()
    }

    @ViewBuilder private var controls: some View {
        let press = frame.pulse(0.25, 0.47, 0.12)
        switch study {
        case .button:
            Text(verbatim: "Accept").foregroundStyle(Color.white)
                .padding(.horizontal, 30).frame(minHeight: 46)
                .background(MeminaT3.primary, in: .rect(cornerRadius: 12))
                .scaleEffect(1 - 0.03 * press * distance)
                .brightness(press * (frame.reduced || frame.variant == .quiet ? 0.1 : 0.03))
        case .people:
            HStack(spacing: 12) {
                Image(decorative: "AvatarRelief-15").resizable().frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Maya Chen")
                    Text(verbatim: "12 talks").motionCaption()
                }
                Spacer()
                T3LoginIcon(name: "chevron-right").foregroundStyle(MeminaT3.muted)
            }.padding(16).meminaPanel()
                .opacity(1 - (frame.variant == .quiet ? 0.18 : 0.35) * press)
                .scaleEffect(frame.variant == .base ? 1 : 1 - 0.018 * press * distance)
        case .favorite, .checkbox:
            let favorite = study == .favorite
            HStack {
                Text(verbatim: favorite ? "Planning the release" : "Review the checklist")
                Spacer()
                ZStack {
                    T3LoginIcon(name: favorite ? "bookmark" : "square", size: 23).opacity(visible)
                    T3LoginIcon(name: favorite ? "bookmark-filled" : "square-check-big", size: 23)
                        .foregroundStyle(color).opacity(fraction)
                        .scaleEffect(1 + 0.18 * frame.pulse(0.3, 0.54, 0.18) * distance)
                }
            }.padding(20).meminaPanel()
        case .toggle:
            HStack {
                Text(verbatim: "Напоминания")
                Spacer()
                Capsule().fill(MeminaT3.raised)
                    .overlay { Capsule().fill(MeminaT3.primary).opacity(fraction) }
                    .frame(width: 50, height: 30)
                    .overlay(alignment: .leading) {
                        Circle().fill(.white).frame(width: 24, height: 24)
                            .offset(x: 3 + 20 * (frame.reduced ? (fraction > 0.5 ? 1 : 0) : amount))
                    }
            }.padding(16).meminaPanel()
        case .segment:
            HStack(spacing: 0) {
                ForEach(["Все", "Задачи", "Встречи"], id: \.self) { name in
                    Text(verbatim: name).frame(maxWidth: .infinity, minHeight: 44)
                }
            }.background {
                GeometryReader { geo in
                    let width = geo.size.width / 3
                    RoundedRectangle(cornerRadius: 12).fill(MeminaT3.raised)
                        .frame(width: width).offset(x: width * (frame.reduced ? (fraction > 0.5 ? 1 : 0) : amount))
                }
            }.padding(6).meminaPanel()
        case .send:
            VStack(alignment: .trailing, spacing: 18) {
                let sent = frame.step(0.35, 0.3)
                Text(verbatim: "Какие планы на день?").padding(14).meminaPanel(fill: MeminaT3.raised)
                    .offset(y: (1 - sent) * 32 * distance).opacity(sent)
                HStack {
                    Text(verbatim: "Какие планы на день?").opacity(1 - min(1, sent))
                    Spacer(minLength: 4)
                    T3LoginIcon(name: "arrow-up").frame(width: 38, height: 38)
                        .background(MeminaT3.primary, in: .circle).scaleEffect(1 - press * 0.12 * distance)
                        .opacity(1 - min(1, sent) * 0.6)
                }.padding(10).meminaPanel()
            }
        case .hold:
            let held = min(1, max(0, frame.linear(0.22, 1.2) - frame.step(1.6, 0.44)))
            VStack(spacing: 20) {
                Text(verbatim: "Planning the release")
                    .textRenderer(MeminaGlyphDecodeRenderer(crumble: frame.reduced ? 0 : held))
                ZStack {
                    Circle().stroke(MeminaT3.raised, lineWidth: 3)
                    Circle().trim(from: 0, to: held).stroke(MeminaT3.error, style: .init(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    T3LoginIcon(name: "trash-2", size: 22).foregroundStyle(MeminaT3.error)
                }.frame(width: 56, height: 56)
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private var lists: some View {
        switch study {
        case .expand:
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(verbatim: "Обсуждение релиза")
                    Spacer()
                    T3LoginIcon(name: "chevron-down")
                        .rotationEffect(.degrees(frame.reduced ? (fraction > 0.5 ? 180 : 0) : amount * 180))
                }.frame(minHeight: 44)
                Text(verbatim: "В четверг в 11:00\nСверить список изменений с командой.")
                    .motionCaption().fixedSize(horizontal: false, vertical: true)
                    .frame(height: 62 * (frame.reduced ? (fraction > 0.5 ? 1 : 0) : max(0, amount)), alignment: .top)
                    .clipped().opacity(fraction)
                Divider()
                Text(verbatim: "Следующая встреча").motionCaption().frame(minHeight: 44)
            }.padding(14).meminaPanel()
        case .swipe, .complete, .reschedule, .delete:
            swipeRow
        case .crumble:
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "Planning the release")
                Text(verbatim: "Maya Chen, Alex Morgan").motionCaption()
            }.textRenderer(MeminaGlyphDecodeRenderer(crumble: frame.reduced ? 0 : fraction))
                .padding(18).frame(maxWidth: .infinity, alignment: .leading).meminaPanel()
                .opacity(frame.reduced ? visible : 1 - 0.7 * fraction)
        default:
            VStack(spacing: 9) {
                ForEach(0..<3) { i in
                    let append = study == .append
                    let arriving = study == .rows || (append && i > 0)
                    let delay = 0.18 + Double(i) * (append ? 0.09 : MeminaMotion.cardStagger)
                    let p = arriving ? frame.step(delay, 0.26) : 1
                    let order = frame.reduced ? (fraction > 0.5 ? 1.0 : 0.0) : amount
                    let y = study == .reorder ? order * (i == 0 ? 134 : -67) : 0
                    row(["Review the checklist", "Book a room", "Share the notes"][i],
                        ["square-check-big", "calendar-days", "file-text"][i])
                    .opacity(p).offset(y: (1 - p) * -10 * distance + y)
                    .zIndex(i == 0 ? 1 : 0)
                }
            }
        }
    }

    private var swipeRow: some View {
        let reveal = frame.pulse(0.18, 1.68, 0.32)
        let active = frame.time > 0.91 && frame.time < 1.3
        return ZStack(alignment: .trailing) {
            HStack(spacing: 0) {
                tile("Done", "check", MeminaT3.success, active && study == .complete, reveal)
                tile("Move", "calendar-days", MeminaT3.primary, active && study == .reschedule, reveal)
                tile("Delete", "trash-2", MeminaT3.destructiveFill, active && study == .delete, reveal)
            }.frame(width: 204, height: 82)
            HStack {
                Text(verbatim: "Review the checklist")
                Spacer()
            }.padding(16).frame(height: 82).background(MeminaT3.surface)
                .offset(x: -204 * (frame.reduced ? (reveal > 0.5 ? 1 : 0) : reveal))
        }.clipShape(.rect(cornerRadius: 18))
    }

    private func tile(_ title: String, _ icon: String, _ fill: Color, _ pressed: Bool, _ reveal: Double) -> some View {
        Button(action: {}) { Text(verbatim: title) }
            .buttonStyle(MeminaSwipeActionButtonStyle(icon: icon, fill: fill, ink: icon == "check" ? .black : .white,
                minimumHeight: 70, reveal: reveal, confirmsTap: pressed, reduceMotion: frame.reduced))
    }
}
#endif
