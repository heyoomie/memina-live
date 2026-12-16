#if DEBUG
import SwiftUI

extension MotionScenes {
    @ViewBuilder var state: some View {
        let t = frame.time
        switch study {
        case .launch:
            let p = frame.step(0.52, 0.28)
            ZStack {
                Text(verbatim: "Memina").font(.system(size: 40, weight: .semibold))
                    .scaleEffect(1 + 0.035 * p * distance).opacity(1 - p)
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: "1 h 22 min").meminaText(.metric)
                    row("5 talks", "audio-lines")
                    row("4 people", "users")
                }.opacity(p)
            }
        case .refresh:
            let pull = frame.step(0.12, 0.42)
            let done = t >= 2.2
            let hiding = frame.step(2.67)
            VStack(spacing: 12) {
                MeminaRefreshArtwork(phase: done ? .complete : t < 0.55 ? .pulling : .refreshing,
                                     progress: min(1, pull), elapsed: max(0, t - 0.55), reducedMotion: frame.reduced)
                    .frame(height: 40).opacity(pull - hiding)
                row("Planning the release", "audio-lines")
                row("Friday review", "audio-lines")
            }.offset(y: (pull - hiding) * 28 * distance)
        case .loading:
            HStack(spacing: 10) {
                T3LoginIcon(name: "loader-circle", size: 22).foregroundStyle(color)
                    .rotationEffect(.degrees(frame.reduced ? 0 : t * 360))
                Text(verbatim: "Обработка разговора")
            }.opacity(1 - 0.28 * amount)
        case .progress:
            let p = frame.linear(0.15, 1.8)
            VStack(spacing: 16) {
                HStack {
                    Text(verbatim: "Обработка записи")
                    Spacer()
                    Text(verbatim: "\(Int(p * 100))%").monospacedDigit().foregroundStyle(color)
                }
                GeometryReader { geo in
                    Capsule().fill(MeminaT3.raised)
                        .overlay(alignment: .leading) {
                            Capsule().fill(MeminaT3.primary).frame(width: geo.size.width * p)
                        }
                }.frame(height: 6)
            }.padding(18).meminaPanel()
        case .skeleton:
            VStack(spacing: 10) {
                ForEach(0..<3) { i in
                    let p = frame.step(0.68 + Double(i) * 0.08)
                    ZStack {
                        HStack(spacing: 12) {
                            Circle().fill(MeminaT3.raised).frame(width: 26, height: 26)
                            Capsule().fill(MeminaT3.raised).frame(width: i == 1 ? 120 : 165, height: 12)
                            Spacer()
                        }.padding(.horizontal, 16).frame(height: 58).meminaPanel().opacity(1 - p)
                        row(["Maya Chen", "Alex Morgan", "James Wilson"][i], "user-round")
                            .opacity(p).offset(y: (1 - p) * 6 * distance)
                    }
                }
            }
        case .recovery:
            let request = frame.step(0.72)
            let saved = frame.step(2.02)
            ZStack {
                row("Не удалось загрузить", "circle-alert", trailing: "Повторить").opacity(1 - request)
                row("Обновление", "loader-circle").opacity(request - saved)
                row("Готово", "check").opacity(saved).offset(y: (1 - saved) * 8 * distance)
            }
        case .badge:
            let p = frame.step(0.24, 0.52)
            VStack(spacing: 16) {
                MeminaMilestoneMedal(milestone: .init(family: .talks, target: 10), size: 154,
                    tilt: CGSize(width: sin(t * 3) * distance * 0.55, height: cos(t * 3) * distance * 0.3),
                    light: p)
                    .scaleEffect(1 - (1 - p) * 0.14 * distance)
                Text(verbatim: "10 разговоров").opacity(p)
            }
        case .chart:
            HStack(alignment: .bottom, spacing: 11) {
                ForEach(0..<7) { i in
                    let from = [42.0, 67, 55, 87, 118, 63, 34][i]
                    let to = [80.0, 42, 63, 126, 48, 96, 66][i]
                    let p = frame.reduced ? (fraction > 0.5 ? 1.0 : 0.0) : amount
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 6).fill(i == 3 ? color : MeminaT3.primary)
                            .frame(height: from + (to - from) * p)
                        Text(verbatim: ["Пн","Вт","Ср","Чт","Пт","Сб","Вс"][i]).motionCaption()
                    }
                }
            }.frame(height: 168, alignment: .bottom).padding(18).meminaPanel()
        default: EmptyView()
        }
    }

    @ViewBuilder var details: some View {
        let t = frame.time
        let p = frame.linear(0.18, 1.62)
        switch study {
        case .decoding, .reply:
            let reply = study == .reply
            let message = reply ? "Встреча в пятницу в 11:00. До неё нужно проверить список изменений и отправить заметки команде." : "Обсудили запуск. Майя покажет новую версию в пятницу."
            let steps = MeminaChatReveal.steps(for: message)
            let i = min(steps.count - 1, Int(p * Double(steps.count)))
            let count = reply && !frame.reduced ? steps[i] : message.count
            let arrival = reply && frame.variant != .base && !frame.reduced ? frame.step(0.1, 0.24) : 1
            let scrambled = reply && frame.variant != .quiet && !frame.reduced && p < 1
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if reply { Image(decorative: "MiDockFallback").resizable().scaledToFit().frame(width: 34) }
                    Text(verbatim: reply ? "Mi" : "Summary").foregroundStyle(color)
                }
                Text(verbatim: String(message.prefix(count)))
                    .textRenderer(MeminaGlyphDecodeRenderer(progress: frame.reduced || reply ? 1 : p,
                        tail: scrambled ? 4 : 0, tick: Int(t * 20)))
                    .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
                    .opacity(frame.reduced ? frame.step(0.18) : 1)
            }.padding(18).meminaPanel()
                .opacity(arrival)
                .offset(y: (1 - arrival) * 7 * distance)
        case .recording, .listening:
            let recording = study == .recording
            VStack(spacing: 18) {
                HStack(spacing: 3) {
                    ForEach(0..<35) { index in
                        let wave = sin(Double(index) * 2.2 + (recording && !frame.reduced ? t * 9 : 0))
                        let active = recording || p >= Double(index) / 35
                        Capsule().fill(active ? color : MeminaT3.raised)
                            .frame(width: 4, height: 10 + abs(wave) * Double(18 + (index * 7) % 42))
                    }
                }.frame(height: 76)
                HStack {
                    T3LoginIcon(name: recording ? "mic" : "play").foregroundStyle(recording ? MeminaT3.error : color)
                    Text(verbatim: recording ? "Запись" : "Воспроизведение")
                    Spacer()
                    MeminaMiVoiceMeter(level: frame.reduced ? 0.5 : 0.5 + 0.4 * sin(t * 8), active: true)
                }
            }.padding(18).meminaPanel()
        case .attachment:
            VStack(spacing: 12) {
                row("Release notes.pdf", "paperclip", trailing: "84 KB")
                    .offset(y: 12 * (1 - amount) * distance).opacity(fraction)
                row("Ask Mi", "arrow-up")
            }
        default: EmptyView()
        }
    }
}
#endif
