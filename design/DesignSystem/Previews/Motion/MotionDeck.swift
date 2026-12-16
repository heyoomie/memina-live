#if DEBUG
import SwiftUI

struct MotionDeck: View {
    let frame: MotionFrame
    let transport: MotionTransport
    @State private var width: CGFloat = 340
    @State private var drag: CGFloat?
    private var result: MotionTransport.DeckAction? { transport.deckAction }
    private var study: MotionStudy { frame.study }
    private var isSwipe: Bool { [.right, .left, .snap].contains(study) }

    private var shift: CGFloat {
        if let drag { return drag }
        if result != nil || frame.reduced { return 0 }
        let pan = frame.step(0.18, 0.48)
        let release = frame.step(0.82, 0.32)
        switch study {
        case .right: return width * (0.46 * pan + 0.66 * release)
        case .left: return -width * 0.45 * (pan - release)
        case .snap: return width * 0.24 * (pan - release)
        default: return 0
        }
    }

    private var change: Double {
        if result == .accepted || result == .declined { return 1 }
        if drag != nil { return MeminaHomeDeckSwipe.lift(shift, width: width) }
        if result != nil { return 0 }
        switch study {
        case .cycle: return frame.pulse(0.47, 2.08, 0.33)
        case .undo: return 1 - frame.step(0.54, 0.32)
        case .accepted: return 1
        case .right where frame.reduced: return frame.step(0.82)
        case .right, .left, .snap: return MeminaHomeDeckSwipe.lift(shift, width: width)
        case .arrival: return 0
        default: return frame.step(0.44, study == .promote ? 0.5 : 0.32)
        }
    }

    private var receipt: Double {
        if let result { return result == .accepted ? 1 : 0 }
        switch study {
        case .cycle: return frame.pulse(0.62, 2.04)
        case .accepted: return frame.pulse(0.24, 1.85)
        case .undo: return 1 - frame.step(0.52)
        case .right, .accept: return frame.step(study == .right ? 1.1 : 0.7)
        default: return 0
        }
    }

    var body: some View {
        let entered = study == .arrival ? frame.step(0.14) : 1
        let progress = change
        let lift = min(1, max(0, progress))
        let sliding = drag != nil || (isSwipe && result == nil && !frame.reduced)
        let promoted = sliding
            ? MeminaHomeDeckSwipe.progress(abs(shift) / width, from: 0.38, to: 0.7)
            : MeminaHomeDeckSwipe.progress(lift, from: 0.48, to: 1)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: "Unconfirmed plans").meminaText(.rowTitle)
                Text(verbatim: String((study == .last ? 1 : 11) - (lift > 0.65 && drag == nil && shift >= 0 ? 1 : 0)))
                    .meminaText(.counter).monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 3).background(MeminaT3.raised, in: .capsule)
                Spacer()
            }.padding(.horizontal, 8).frame(minHeight: 40)
            ZStack {
                if study != .last {
                    ForEach([2, 1], id: \.self) { layer in
                        let depth = CGFloat(layer) - lift
                        Color.clear.meminaPanel(radius: 24).padding(.horizontal, 8 * depth)
                            .offset(y: 6 * depth)
                    }
                    card(next: true)
                        .opacity(promoted)
                        .scaleEffect(1 - (1 - progress) * 0.04 * frame.distance, anchor: .bottom)
                        .offset(y: (1 - progress) * 6 * frame.distance)
                } else {
                    Text(verbatim: "Today’s tasks").meminaText(.section)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
                        .offset(y: (1 - lift) * 70 * frame.distance).opacity(lift)
                }
                if shift != 0 {
                    MeminaHomeDeckSwipeAction(x: shift, width: width, reduced: frame.reduced,
                        isExiting: abs(shift) > width * 0.6, title: shift > 0 ? "Accept" : "Delete",
                        glyph: shift > 0 ? .accept : .delete, armedDirection: abs(shift) > width * 0.35 ? shift.sign == .minus ? -1 : 1 : 0,
                        tint: shift > 0 ? MeminaT3.success : MeminaT3.error)
                }
                let amount = sliding ? 0 : progress
                card(next: false)
                    .brightness(frame.reduced && study == .snap ? 0.06 * frame.pulse(0.18, 0.82) : 0)
                    .rotationEffect(MeminaHomeDeckSwipe.tilt(shift, width: width) * frame.distance)
                    .scaleEffect(1 - amount * 0.04 * frame.distance)
                    .offset(x: shift + amount * 32 * frame.distance, y: -amount * 12 * frame.distance)
                    .opacity(sliding ? 1 : 1 - MeminaHomeDeckSwipe.progress(lift, from: 0, to: 0.52))
                    .allowsHitTesting(sliding || lift < 0.5)
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
            .contentShape(.rect)
            .simultaneousGesture(pan)
            .overlay {
                if result == .confirm || (result == nil && study == .left && frame.time >= 0.92) {
                    let shown = result == .confirm ? 1 : frame.step(0.92)
                    confirmation.opacity(shown).scaleEffect(1 - 0.08 * (1 - shown) * frame.distance)
                }
            }
            .offset(y: (1 - entered) * 6 * frame.distance).opacity(entered)
            ZStack {
                Text(verbatim: "Смахни карточку или запусти повтор")
                    .motionCaption().opacity(1 - receipt)
                HStack {
                    T3LoginIcon(name: "check").foregroundStyle(MeminaT3.success)
                    Text(verbatim: "Added to Tasks").meminaText(.navigation)
                    Spacer()
                    Button { restore() } label: {
                        Text(verbatim: "Undo").foregroundStyle(MeminaT3.link).frame(minHeight: 44)
                    }
                }
                .padding(.horizontal, 14).meminaPanel(radius: 12)
                .offset(y: (1 - receipt) * 8 * frame.distance)
                .opacity(receipt).allowsHitTesting(receipt > 0.5)
            }.padding(.top, 21)
        }.padding(.vertical, 6)
    }

    private func card(next: Bool) -> some View {
        let press = !next && [.accept, .cycle, .last].contains(study) ? frame.pulse(0.23, 0.43, 0.1) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(verbatim: next ? "Book a room for Friday’s review" : "Prepare the release checklist")
                    .meminaText(.title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                T3LoginIcon(name: "chevron-right", size: 14).frame(height: 32).foregroundStyle(MeminaT3.muted)
                T3LoginIcon(name: "bell", size: 18).frame(width: 32, height: 32).foregroundStyle(MeminaT3.muted)
            }
            HStack(spacing: 5) {
                T3LoginIcon(name: "clock", size: 14)
                Text(verbatim: next ? "Friday, 11:00" : "Today, 16:30")
            }.motionCaption()
            Text(verbatim: next ? "Check the room before the review." : "Review the checklist with the team.")
                .motionCaption()
            HStack(spacing: 8) {
                T3LoginIcon(name: "audio-lines", size: 14)
                Text(verbatim: next ? "Friday review" : "Planning the release")
                    .meminaText(.counter)
                Spacer(minLength: 0)
                Button { manual(.confirm) } label: {
                    T3LoginIcon(name: "trash-2", size: 18).foregroundStyle(MeminaT3.error).frame(width: 44, height: 44)
                }.accessibilityLabel("Decline")
                Button { manual(.accepted) } label: {
                    Text(verbatim: "Accept").meminaText(.button)
                        .foregroundStyle(Color.white).padding(.horizontal, 16).frame(minHeight: 38)
                        .background(MeminaT3.primary, in: .rect(cornerRadius: 12))
                        .scaleEffect(1 - press * 0.03 * frame.distance)
                        .brightness(frame.reduced ? press * 0.06 : 0)
                        .frame(minHeight: 44)
                }
            }.foregroundStyle(MeminaT3.muted).padding(.top, 3)
        }.padding(14).meminaPanel(radius: 24)
    }

    private var confirmation: some View {
        VStack(spacing: 12) {
            Text(verbatim: "Decline this plan?").meminaText(.section)
            HStack(spacing: 22) {
                Button("Cancel") { restore() }
                Button("Decline") { manual(.declined) }.foregroundStyle(MeminaT3.error)
            }.frame(minHeight: 44)
        }.padding(18).meminaPanel(fill: MeminaT3.raised)
    }

    private var pan: some Gesture {
        DragGesture(minimumDistance: 12).onChanged { gesture in
            guard abs(gesture.translation.width) > abs(gesture.translation.height), result == nil else { return }
            if drag == nil { transport.reset() }
            drag = max(-width, min(width, gesture.translation.width))
        }.onEnded { _ in
            guard let drag else { return }
            withAnimation(frame.animation(0.23, base: .spring(duration: 0.32, bounce: 0))) {
                if abs(drag) >= width * 0.35 { transport.deckAction = drag > 0 ? .accepted : .confirm }
                self.drag = nil
            }
        }
    }
    private func manual(_ action: MotionTransport.DeckAction) {
        withAnimation(frame.animation(0.26, base: .spring(duration: 0.38, bounce: 0.12))) {
            transport.reset()
            transport.deckAction = action
        }
    }
    private func restore() {
        withAnimation(frame.animation(0.2, base: T3HomeMotion.transition)) { transport.reset() }
    }
}
#endif
