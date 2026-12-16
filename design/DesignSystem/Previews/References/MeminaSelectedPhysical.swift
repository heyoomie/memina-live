#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import SwiftUI
import Observation

// Selected interaction studies from the Memina component lab.
// These studies have no production placement, server operation or fabricated recording state.

nonisolated struct MeminaPhysicalSpringSample: Equatable, Sendable {
    let value: Double
    let velocity: Double
}

/// Closed-form damped spring. Sampling before retarget preserves both pose and velocity.
nonisolated struct MeminaPhysicalSpringTrajectory: Sendable {
    let start: Double
    let velocity: Double
    let target: Double
    let duration: Double
    let bounce: Double

    func sample(elapsed: Double) -> MeminaPhysicalSpringSample {
        let t = elapsed.isFinite ? max(0, elapsed) : 0
        let duration = max(0.05, duration)
        let damping = max(0.55, min(0.99, 1 - bounce * 1.6))
        let omega = 8 / (duration * damping)
        let frequency = omega * sqrt(1 - damping * damping)
        let a = start - target
        let b = (velocity + damping * omega * a) / frequency
        let cosine = cos(frequency * t)
        let sine = sin(frequency * t)
        let decay = exp(-damping * omega * t)
        let envelope = a * cosine + b * sine
        return .init(
            value: target + decay * envelope,
            velocity: decay * (-damping * omega * envelope - a * frequency * sine + b * frequency * cosine)
        )
    }
}

@MainActor @Observable
private final class MeminaPhysicalScalar {
    private(set) var anchor: Double
    private(set) var velocity = 0.0
    private(set) var target: Double
    private(set) var running = false
    private var origin = Date.now
    let duration: Double
    let bounce: Double

    init(_ value: Double, duration: Double = 0.55, bounce: Double = 0.2) {
        anchor = value; target = value; self.duration = duration; self.bounce = bounce
    }

    func sample(at date: Date = .now) -> MeminaPhysicalSpringSample {
        guard running else { return .init(value: anchor, velocity: velocity) }
        return MeminaPhysicalSpringTrajectory(
            start: anchor, velocity: velocity, target: target, duration: duration, bounce: bounce
        ).sample(elapsed: date.timeIntervalSince(origin))
    }

    func to(_ value: Double, animated: Bool = true, initialVelocity: Double? = nil) {
        let current = sample()
        anchor = current.value; velocity = initialVelocity ?? current.velocity
        target = value; origin = .now; running = animated
        if !animated { settle() }
    }

    func grab() -> Double {
        let current = sample()
        anchor = current.value; velocity = current.velocity; origin = .now; running = false
        return anchor
    }

    func track(_ value: Double) {
        let now = Date.now
        let dt = max(1.0 / 240, now.timeIntervalSince(origin))
        velocity = max(-100, min(100, (value - anchor) / dt))
        anchor = value; target = value; origin = now; running = false
    }

    func settle() { anchor = target; velocity = 0; running = false }

    func finishIfSettled(at date: Date) {
        guard running else { return }
        let current = sample(at: date)
        if (abs(current.value - target) < 0.0004 && abs(current.velocity) < 0.0004)
            || date.timeIntervalSince(origin) > duration * 3 {
            settle()
        }
    }
}

private struct MeminaPhysicalActiveKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var meminaPhysicalActive: Bool {
        get { self[MeminaPhysicalActiveKey.self] }
        set { self[MeminaPhysicalActiveKey.self] = newValue }
    }
}

private struct MeminaPhysicalLifecycle: ViewModifier {
    let motions: [MeminaPhysicalScalar]
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .environment(\.meminaPhysicalActive, visible && scene == .active && !reduced)
            .onAppear { visible = true }
            .onDisappear { visible = false; motions.forEach { $0.settle() } }
            .onScrollVisibilityChange(threshold: 0.05) { value in
                visible = value
                if !value { motions.forEach { $0.settle() } }
            }
            .onChange(of: reduced) { _, value in if value { motions.forEach { $0.settle() } } }
            .onChange(of: scene) { _, value in if value != .active { motions.forEach { $0.settle() } } }
    }
}

private struct MeminaPhysicalClock<Content: View>: View {
    let motions: [MeminaPhysicalScalar]
    @ViewBuilder var content: (Date) -> Content
    @Environment(\.meminaPhysicalActive) private var active

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !active || !motions.contains { $0.running })) { tick in
            content(tick.date)
                .onChange(of: tick.date) { _, date in motions.forEach { $0.finishIfSettled(at: date) } }
        }
    }
}

private struct MeminaPhysicalSwapText: View {
    let first: String
    let second: String
    let progress: Double
    let font: Font
    let color: Color
    var alignment: TextAlignment = .center
    @State private var firstHeight: CGFloat = 0
    @State private var secondHeight: CGFloat = 0

    var body: some View {
        let q = min(1, max(0, progress))
        let height = firstHeight + (secondHeight - firstHeight) * q
        ZStack(alignment: .top) {
            Text(first).opacity(1 - q).offset(y: -12 * q).blur(radius: 3 * q)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { firstHeight = $0 }
            Text(second).opacity(q).offset(y: 12 * (1 - q)).blur(radius: 3 * (1 - q))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { secondHeight = $0 }
        }
        .font(font).foregroundStyle(color).multilineTextAlignment(alignment)
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: height > 0 ? height : nil, alignment: .top).clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(q > 0.5 ? second : first)
    }
}

private struct MeminaPhysicalAction: View {
    let title: String
    var icon = "arrow.right"
    var primary = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MeminaPieceIcon(icon, size: 18)
                Text(title).font(MeminaPieceFont.subheadline).multilineTextAlignment(.center)
            }
            .foregroundStyle(primary ? MeminaPieceTheme.ink : MeminaPieceTheme.text)
            .padding(.horizontal, 18).padding(.vertical, 13).frame(minHeight: 44)
            .background(primary ? Color(hex: 0x759EF2) : MeminaPieceTheme.control,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(MeminaSoftPressStyle())
    }
}

struct MeminaMeaningfulSuccess: View {
    nonisolated struct Milestone: Equatable, Sendable {
        let id: String
        let title: String
        let detail: String
        let completedTitle: String
        let completedDetail: String
        let continueTitle: String
        let completedContinueTitle: String
    }
    let milestone: Milestone
    let completed: Bool
    let onContinue: () -> Void
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var shape = MeminaPhysicalScalar(0, duration: 1.15, bounce: 0.13)

    var body: some View {
        MeminaPhysicalClock(motions: [shape]) { date in
            let p = shape.sample(at: date).value
            ZStack {
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let height = geometry.size.height
                    Circle().stroke(Color(hex: 0xECA587).opacity(0.86), lineWidth: 67)
                        .frame(width: 470, height: 470)
                        .scaleEffect(1 + 0.10 * p)
                        .position(x: width + 15 - 120 * p, y: -125 + 67 * p)
                    Circle().stroke(Color(hex: 0x759EF2).opacity(0.86), lineWidth: 58)
                        .frame(width: 410, height: 410).scaleEffect(1 + 0.16 * p)
                        .position(x: -45 + 105 * p, y: height + 75 - 74 * p)
                    Circle().stroke(Color(hex: 0xB6B7C0).opacity(0.86), lineWidth: 48)
                        .frame(width: 340, height: 340).scaleEffect(1 + 0.04 * p)
                        .position(x: width + 80 - 70 * p, y: height + 45 - 46 * p)
                }.accessibilityHidden(true)
                VStack(spacing: 24) {
                    badge(p)
                    MeminaPhysicalSwapText(first: milestone.title, second: milestone.completedTitle,
                        progress: p, font: MeminaPieceFont.largeTitle, color: MeminaPieceTheme.text)
                    MeminaPhysicalSwapText(first: milestone.detail, second: milestone.completedDetail,
                        progress: p, font: MeminaPieceFont.footnote, color: MeminaPieceTheme.muted)
                    Button(action: onContinue) {
                        HStack(spacing: 10) {
                            MeminaPieceIcon("arrow.right", size: 18)
                            MeminaPhysicalSwapText(first: milestone.continueTitle, second: milestone.completedContinueTitle,
                                progress: p, font: MeminaPieceFont.subheadline, color: MeminaPieceTheme.ink)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 14).frame(minHeight: 44)
                        .background(MeminaPieceTheme.text, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(MeminaSoftPressStyle()).padding(.top, 6)
                    .accessibilityIdentifier("component-2-continue")
                }.padding(.horizontal, 24).padding(.vertical, 64)
            }
            .frame(maxWidth: .infinity, minHeight: 440)
            .background(MeminaPieceTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .onAppear { shape.to(completed ? 1 : 0, animated: !reduced) }
        .onChange(of: completed) { _, value in shape.to(value ? 1 : 0, animated: !reduced) }
        .onChange(of: milestone.id) { _, _ in shape.to(completed ? 1 : 0, animated: false) }
        .modifier(MeminaPhysicalLifecycle(motions: [shape]))
    }

    private func badge(_ progress: Double) -> some View {
        let q = max(0, min(1, progress))
        return ZStack {
            MeminaPieceIcon("file-text", size: 30)
                .opacity(max(0, 1 - q * 1.7)).scaleEffect(1 - q * 0.3).rotationEffect(.degrees(-q * 40))
            MeminaPhysicalCheck().trim(from: 0, to: max(0, min(1, (q - 0.2) / 0.8)))
                .stroke(MeminaPieceTheme.text, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 28, height: 28).opacity(q).scaleEffect(0.6 + q * 0.4)
        }
        .foregroundStyle(MeminaPieceTheme.text).frame(width: 66, height: 66)
        .overlay(RoundedRectangle(cornerRadius: 20 + q * 13).stroke(MeminaPieceTheme.text.opacity(0.85), lineWidth: 1))
        .offset(y: -progress * 5).rotationEffect(.degrees(-progress * 6))
        .scaleEffect(1 + sin(q * .pi) * 0.08).accessibilityHidden(true)
    }
}

private struct MeminaPhysicalCheck: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: .init(x: rect.width * 0.20, y: rect.height * 0.52))
        path.addLine(to: .init(x: rect.width * 0.40, y: rect.height * 0.72))
        path.addLine(to: .init(x: rect.width * 0.82, y: rect.height * 0.28))
        return path
    }
}

struct MeminaTimeWheels: View {
    nonisolated struct Time: Equatable, Sendable {
        let hour: Int
        let minute: Int
        init(hour: Int, minute: Int) {
            self.hour = max(0, min(23, hour)); self.minute = max(0, min(59, minute))
        }
        var digits: [Int] { [hour / 10, hour % 10, minute / 10, minute % 10] }
        var display: String { String(format: "%02d:%02d", hour, minute) }
    }
    @Binding var selection: Time
    let onSelect: (Time) -> Void
    var title = "When should we meet"
    var detail = "Choose a time"
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var rolls: [MeminaPhysicalScalar]
    @State private var origins: [Int: Double] = [:]
    @State private var confirmed: Time?
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 43

    init(selection: Binding<Time>, onSelect: @escaping (Time) -> Void, title: String = "When should we meet", detail: String = "Choose a time") {
        _selection = selection; self.onSelect = onSelect; self.title = title; self.detail = detail
        _rolls = State(initialValue: selection.wrappedValue.digits.map { MeminaPhysicalScalar(Double($0)) })
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(title).font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text).multilineTextAlignment(.center)
            Text(detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted).multilineTextAlignment(.center)
            MeminaPhysicalClock(motions: rolls) { date in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { index in
                        wheel(index, at: date)
                        if index == 1 {
                            Text(":").font(MeminaPieceFont.largeTitle).foregroundStyle(MeminaPieceTheme.text)
                                .frame(width: 20).accessibilityHidden(true)
                        }
                    }
                }
                .frame(height: rowHeight * 5)
                .overlay(alignment: .center) {
                    VStack { Rectangle().frame(height: 1); Spacer(); Rectangle().frame(height: 1) }
                        .foregroundStyle(Color(hex: 0x759EF2).opacity(0.65)).frame(height: rowHeight)
                        .allowsHitTesting(false)
                }
                .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
            }.padding(.vertical, 18)
            MeminaPhysicalAction(title: "Set time", icon: "checkmark") {
                settleDigits(); confirmed = selection; onSelect(selection)
            }.accessibilityIdentifier("component-8-confirm")
            if let confirmed { Text(confirmed.display).font(MeminaPieceFont.subheadline).foregroundStyle(Color(hex: 0x759EF2)) }
        }
        .onChange(of: selection) { _, value in
            for index in 0..<4 where origins[index] == nil {
                let m = modulus(index)
                if MeminaPhysicalWheelMath.mod(Int(rolls[index].target.rounded()), m) != value.digits[index] {
                    rolls[index].to(Double(value.digits[index]), animated: !reduced)
                }
            }
            if confirmed != value { confirmed = nil }
        }
        .onChange(of: scene) { _, value in
            if value != .active { origins.removeAll(); settleDigits(animated: false) }
        }
        .onDisappear { origins.removeAll(); settleDigits(animated: false) }
        .onChange(of: reduced) { _, value in if value { settleDigits(animated: false) } }
        .modifier(MeminaPhysicalLifecycle(motions: rolls))
    }

    private func modulus(_ index: Int) -> Int {
        index == 0 ? 3 : index == 1 && selection.hour / 10 == 2 ? 4 : index == 2 ? 6 : 10
    }

    private func wheel(_ index: Int, at date: Date) -> some View {
        let position = rolls[index].sample(at: date).value
        let center = Int(position.rounded())
        let fraction = position - Double(center)
        return ZStack {
            ForEach(-2...2, id: \.self) { offset in
                let distance = Double(offset) - fraction
                Text(String(MeminaPhysicalWheelMath.mod(center + offset, modulus(index))))
                    .font(.custom("Sora-Regular", size: 28, relativeTo: .title2)).monospacedDigit()
                    .foregroundStyle(abs(distance) < 0.5 ? MeminaPieceTheme.text : MeminaPieceTheme.muted)
                    .opacity(max(0.18, 1 - abs(distance) * 0.28))
                    .frame(height: rowHeight).offset(y: distance * rowHeight)
            }
        }
        .frame(maxWidth: .infinity).frame(height: rowHeight * 5).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { value in
                if origins[index] == nil { origins[index] = rolls[index].grab() }
                let p = (origins[index] ?? position) - value.translation.height / rowHeight
                rolls[index].track(p); applyDigit(index, position: p)
            }
            .onEnded { value in
                let p = rolls[index].sample().value
                let velocity = rolls[index].sample().velocity
                let projected = MeminaPhysicalWheelMath.project(position: p, velocity: velocity)
                origins[index] = nil; applyDigit(index, position: projected)
                rolls[index].to(projected, animated: !reduced, initialVelocity: velocity)
            })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Hour tens", "Hour units", "Minute tens", "Minute units"][index])
        .accessibilityValue(String(selection.digits[index]))
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? 1.0 : -1.0
            let target = rolls[index].target.rounded() + delta
            applyDigit(index, position: target); rolls[index].to(target, animated: !reduced)
        }
        .accessibilityIdentifier("component-8-wheel-" + String(index))
    }

    private func applyDigit(_ index: Int, position: Double) {
        var digits = selection.digits
        digits[index] = MeminaPhysicalWheelMath.mod(Int(position.rounded()), modulus(index))
        if digits[0] == 2 && digits[1] > 3 {
            digits[1] = 3; rolls[1].to(3, animated: !reduced)
        }
        selection = .init(hour: digits[0] * 10 + digits[1], minute: digits[2] * 10 + digits[3])
    }

    private func settleDigits(animated: Bool? = nil) {
        for index in 0..<4 { rolls[index].to(Double(selection.digits[index]), animated: animated ?? !reduced) }
    }
}

nonisolated enum MeminaPhysicalWheelMath {
    static func mod(_ value: Int, _ count: Int) -> Int { ((value % max(1, count)) + max(1, count)) % max(1, count) }
    static func project(position: Double, velocity: Double) -> Double {
        let p = position.isFinite ? position : 0
        let v = velocity.isFinite ? velocity : 0
        return (p + max(-2, min(2, v * 0.06))).rounded()
    }
}

struct MeminaDayHighlights: View {
    nonisolated struct Source: Equatable, Sendable {
        let talkID: UUID
        let offset: Double
        init?(talkID: UUID, offset: Double) {
            guard offset.isFinite, offset >= 0 else { return nil }
            self.talkID = talkID; self.offset = offset
        }
    }
    nonisolated enum SpeakerAccent: Sendable { case blue, coral }
    nonisolated struct Highlight: Identifiable, Sendable {
        let id: String
        let date: Date
        let label: String
        let quote: String
        let context: String
        let speakerID: String?
        let speakerName: String
        let speakerAccent: SpeakerAccent
        let source: Source?
    }
    let highlights: [Highlight]
    @Binding var selectionID: String?
    let onOpenSource: (Source) -> Void
    var title = "Today, remembered"
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var slide = MeminaPhysicalScalar(0, duration: 0.72, bounce: 0.16)
    @State private var dragOrigin: Double?
    @State private var heights: [String: CGFloat] = [:]

    private var items: [Highlight] {
        var seen = Set<String>()
        return highlights.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }
    private var selectedIndex: Int { items.firstIndex { $0.id == selectionID } ?? 0 }
    private var cardHeight: CGFloat { max(300, heights.values.max() ?? 0) }

    var body: some View {
        let count = items.count
        VStack(spacing: 24) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text)
                Spacer(minLength: 12)
                Text(String(count) + (count == 1 ? " moment" : " moments"))
                    .font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            }
            if count == 0 {
                Text("No highlights yet").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                MeminaPhysicalClock(motions: [slide]) { date in
                    let p = slide.sample(at: date).value
                    GeometryReader { geometry in
                        let pitch = geometry.size.width + 28
                        ZStack {
                            VStack(spacing: 0) {
                                context(at: p - 1).rotationEffect(.degrees(-2)).offset(y: sin(p * .pi) * 3)
                                Spacer(minLength: 0)
                                context(at: p + 1).rotationEffect(.degrees(2)).offset(y: -sin(p * .pi) * 3)
                            }.padding(.horizontal, 18)
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                let distance = MeminaPhysicalCarouselMath.distance(index: index, position: p, count: count)
                                let amount = min(1, abs(distance))
                                card(item)
                                    .frame(width: geometry.size.width, height: cardHeight, alignment: .top)
                                    .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.08), lineWidth: 0.5))
                                    .shadow(color: .black.opacity(0.42), radius: 14, x: 0, y: 9)
                                    .scaleEffect(1 - amount * 0.07)
                                    .rotation3DEffect(.degrees(-distance * 7), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
                                    .rotationEffect(.degrees(distance * 2))
                                    .offset(x: distance * pitch, y: amount * 9)
                                    .opacity(1 - amount * 0.5).zIndex(20 - amount * 10)
                                    .allowsHitTesting(abs(distance) < 0.5)
                                    .accessibilityHidden(item.id != selectionID)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 10)
                            .onChanged { value in
                                if dragOrigin == nil { dragOrigin = slide.grab() }
                                slide.track((dragOrigin ?? p) - value.translation.width / pitch)
                            }
                            .onEnded { _ in
                                let current = slide.sample()
                                let target = MeminaPhysicalCarouselMath.project(position: current.value, velocity: current.velocity)
                                dragOrigin = nil
                                select(target: target, velocity: current.velocity)
                            })
                    }
                }
                .frame(height: cardHeight + 96).clipped()
                controls
            }
        }
        .onAppear {
            if let first = items.first, selectionID == nil { selectionID = first.id }
            slide.to(Double(selectedIndex), animated: false)
        }
        .onChange(of: selectionID) { _, _ in
            guard !items.isEmpty else { return }
            let currentTarget = MeminaPhysicalWheelMath.mod(Int(slide.target.rounded()), items.count)
            if currentTarget != selectedIndex {
                let delta = MeminaPhysicalCarouselMath.distance(index: selectedIndex, position: slide.target, count: items.count)
                slide.to(slide.target + delta, animated: !reduced)
            }
        }
        .onChange(of: items.map(\.id)) { _, _ in
            if !items.contains(where: { $0.id == selectionID }) { selectionID = items.first?.id }
            slide.to(Double(selectedIndex), animated: false)
        }
        .onChange(of: scene) { _, value in
            if value != .active { dragOrigin = nil; slide.to(Double(selectedIndex), animated: false) }
        }
        .onDisappear { dragOrigin = nil }
        .onChange(of: reduced) { _, value in
            if value {
                if dragOrigin != nil { select(target: slide.sample().value.rounded(), velocity: 0) }
                dragOrigin = nil
            }
        }
        .modifier(MeminaPhysicalLifecycle(motions: [slide]))
    }

    private func card(_ item: Highlight) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(item.label).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
            Text("“" + item.quote + "”")
                .font(.custom("Sora-Regular", size: 22, relativeTo: .title2))
                .foregroundStyle(MeminaPieceTheme.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                Text(item.speakerID == nil ? "?" : String(item.speakerName.prefix(1)))
                    .font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.ink)
                    .frame(width: 30, height: 30)
                    .background(item.speakerAccent == .blue ? Color(hex: 0x759EF2) : Color(hex: 0xECA587), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.speakerID == nil ? "Not identified" : item.speakerName)
                        .font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.text)
                    Text(item.date, format: .dateTime.hour().minute())
                        .font(MeminaPieceFont.caption2).foregroundStyle(MeminaPieceTheme.muted)
                }
                Spacer(minLength: 8)
                Button {
                    if let source = item.source { onOpenSource(source) }
                } label: {
                    MeminaPieceIcon("arrow.right", size: 18).foregroundStyle(MeminaPieceTheme.text)
                        .frame(width: 44, height: 44).background(MeminaPieceTheme.control, in: Circle())
                }.buttonStyle(MeminaSoftPressStyle()).disabled(item.source == nil)
                .accessibilityLabel(item.source == nil ? "Conversation source unavailable" : "Open original conversation")
                .accessibilityIdentifier("component-66-source-" + item.id)
            }
        }
        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[item.id] = $0 }
        .accessibilityElement(children: .contain)
    }

    private func context(at position: Double) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let amount = min(1, abs(MeminaPhysicalCarouselMath.distance(index: index, position: position, count: items.count)))
                Text(item.context).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    .opacity(1 - amount).blur(radius: amount * 3).offset(y: amount * 8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .topLeading)
        .padding(16).background(MeminaPieceTheme.raised.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { select(target: slide.target.rounded() - 1) } label: {
                MeminaPieceIcon("chevron.left", size: 20).frame(width: 44, height: 44)
            }.accessibilityLabel("Previous highlight").accessibilityIdentifier("component-66-previous")
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        positionControl(index: index, item: item)
                    }
                }
            }.scrollIndicators(.hidden)
            Button { select(target: slide.target.rounded() + 1) } label: {
                MeminaPieceIcon("arrow.right", size: 20).frame(width: 44, height: 44)
            }.accessibilityLabel("Next highlight").accessibilityIdentifier("component-66-next")
        }
        .foregroundStyle(MeminaPieceTheme.text).buttonStyle(MeminaSoftPressStyle())
        .accessibilityElement(children: .contain)
        .accessibilityValue(String(selectedIndex + 1) + " of " + String(items.count))
    }

    private func positionControl(index: Int, item: Highlight) -> some View {
        let selected = item.id == selectionID
        let ink: Color = selected ? MeminaPieceTheme.text : MeminaPieceTheme.muted.opacity(0.45)
        let traits: AccessibilityTraits = selected ? .isSelected : []
        return Button {
            let delta = MeminaPhysicalCarouselMath.distance(index: index, position: slide.target, count: items.count)
            select(target: slide.target + delta)
        } label: {
            Circle().fill(ink).frame(width: 5, height: 5).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Highlight " + String(index + 1))
        .accessibilityAddTraits(traits)
    }

    private func select(target: Double, velocity: Double? = nil) {
        guard !items.isEmpty else { return }
        let index = MeminaPhysicalWheelMath.mod(Int(target.rounded()), items.count)
        selectionID = items[index].id
        slide.to(target, animated: !reduced, initialVelocity: velocity)
    }
}

nonisolated enum MeminaPhysicalCarouselMath {
    static func distance(index: Int, position: Double, count: Int) -> Double {
        guard count > 0, position.isFinite else { return 0 }
        let n = Double(count)
        let raw = Double(index) - position + n / 2
        let wrapped = raw - floor(raw / n) * n
        return wrapped - n / 2
    }
    static func project(position: Double, velocity: Double) -> Double {
        let p = position.isFinite ? position : 0
        let v = velocity.isFinite ? velocity : 0
        return (p + max(-0.4, min(0.4, v * 0.09))).rounded()
    }
}

struct MeminaMemoryEmpty: View {
    nonisolated enum Kind: Equatable, Sendable {
        case talks, memory
        var title: String { self == .talks ? "A little room for your conversations" : "A little space for your memories" }
        var detail: String { self == .talks ? "Keep a conversation you want to return to" : "Your conversations will find a home here" }
    }
    let kind: Kind
    let primaryActionTitle: String
    let onPrimaryAction: () -> Void
    var onExplanationChange: (Bool) -> Void = { _ in }
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var assembly = MeminaPhysicalScalar(0, duration: 0.9, bounce: 0.23)
    @State private var tiltX = MeminaPhysicalScalar(0)
    @State private var tiltY = MeminaPhysicalScalar(0)
    @State private var disclosure = MeminaPhysicalScalar(0, duration: 0.5, bounce: 0.2)
    @State private var explained = false
    @State private var explanationHeight: CGFloat = 0
    @State private var rockReturn: Task<Void, Never>?
    @Environment(\.scenePhase) private var scene

    var body: some View {
        MeminaPhysicalClock(motions: [assembly, tiltX, tiltY, disclosure]) { date in
            let p = assembly.sample(at: date).value
            let x = tiltX.sample(at: date).value
            let y = tiltY.sample(at: date).value
            let q = max(0, min(1, disclosure.sample(at: date).value))
            VStack(spacing: 20) {
                Button(action: rock) {
                    MeminaPhysicalMemoryObject(assembly: p, tiltX: x, tiltY: y)
                        .frame(maxWidth: .infinity).frame(height: 240).contentShape(Rectangle())
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Tilt the memory container")
                .accessibilityIdentifier("component-69-object")
                .simultaneousGesture(DragGesture(minimumDistance: 5)
                    .onChanged { value in
                        rockReturn?.cancel()
                        tiltX.track(max(-23, min(23, value.translation.width / 6)))
                        tiltY.track(max(-12, min(12, -value.translation.height / 9)))
                    }
                    .onEnded { _ in tiltX.to(0, animated: !reduced); tiltY.to(0, animated: !reduced) })
                Text(kind.title).font(MeminaPieceFont.title3).foregroundStyle(MeminaPieceTheme.text)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(kind.detail).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                MeminaPhysicalAction(title: primaryActionTitle, action: onPrimaryAction)
                    .accessibilityIdentifier("component-69-primary")
                Button {
                    explained.toggle(); disclosure.to(explained ? 1 : 0, animated: !reduced)
                    onExplanationChange(explained)
                } label: {
                    Text(explained ? "Close explanation" : "How memories work")
                        .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                        .frame(minHeight: 44)
                }.buttonStyle(MeminaSoftPressStyle()).accessibilityIdentifier("component-69-explanation")
                .accessibilityValue(explained ? "Expanded" : "Collapsed")
                VStack(alignment: .leading, spacing: 12) {
                    Rectangle().fill(MeminaPieceTheme.control).frame(height: 1)
                    Text("Useful details stay connected to the conversation they came from")
                    Text("You choose which tasks and meetings to keep")
                }
                .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { explanationHeight = $0 }
                .frame(height: explanationHeight * q, alignment: .top).clipped()
                .opacity(q).offset(y: -7 * (1 - q)).blur(radius: 2 * (1 - q))
                .accessibilityHidden(!explained)
            }.padding(.horizontal, 12)
        }
        .onAppear { assembly.to(1, animated: !reduced) }
        .onDisappear { resetTilt() }
        .onChange(of: scene) { _, value in if value != .active { resetTilt() } }
        .onChange(of: reduced) { _, value in if value { resetTilt() } }
        .modifier(MeminaPhysicalLifecycle(motions: [assembly, tiltX, tiltY, disclosure]))
    }

    private func resetTilt() {
        rockReturn?.cancel(); rockReturn = nil
        tiltX.to(0, animated: false); tiltY.to(0, animated: false)
    }

    private func rock() {
        rockReturn?.cancel()
        guard !reduced else { tiltX.to(0, animated: false); tiltY.to(0, animated: false); return }
        tiltX.to(23); tiltY.to(-8)
        rockReturn = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard !Task.isCancelled, scene == .active else { return }
            tiltX.to(0); tiltY.to(0); rockReturn = nil
        }
    }
}

private struct MeminaPhysicalMemoryObject: View {
    let assembly: Double
    let tiltX: Double
    let tiltY: Double

    var body: some View {
        Canvas { context, size in
            let q = max(0, min(1.15, assembly))
            let rotation = MeminaPhysicalProjection(
                x: (-12 + tiltY) * .pi / 180,
                y: (-24 + tiltX) * .pi / 180,
                z: (7 + tiltX * 0.12) * .pi / 180,
                scale: 0.78 + q * 0.22,
                centerX: size.width / 2,
                centerY: 146 + (1 - q) * 26
            )
            var shadow = context
            shadow.addFilter(.blur(radius: 10))
            shadow.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 65 + tiltX * 0.35, y: 216, width: 135, height: 18)),
                        with: .color(.black.opacity(0.5)))
            var faces = MeminaPhysicalProjection.boxFaces(width: 130, height: 132, depth: 64)
            let sheetColors = [Color(hex: 0xF3F2EE), Color(hex: 0xB6C5E0), Color(hex: 0xEEC4B2)]
            for index in (0..<3).reversed() {
                let z = [14.0, -5, -20][index]
                let lift = (1 - q) * Double(34 + index * 16)
                faces.append(.init(points: [
                    .init(x: -50, y: -97 - lift, z: z), .init(x: 50, y: -97 - lift, z: z),
                    .init(x: 50, y: -3 - lift, z: z), .init(x: -50, y: -3 - lift, z: z)
                ], color: sheetColors[index]))
            }
            let ordered = faces.sorted { rotation.depth(of: $0.points) < rotation.depth(of: $1.points) }
            for face in ordered {
                let points = face.points.map(rotation.project)
                var path = Path(); path.addLines(points); path.closeSubpath()
                context.opacity = max(0, min(1, q))
                context.fill(path, with: .linearGradient(.init(colors: [face.color, face.color.opacity(0.86)]),
                    startPoint: points[0], endPoint: points[2]))
                context.stroke(path, with: .color(.white.opacity(0.14)), lineWidth: 0.7)
            }
            context.opacity = max(0, min(1, q))
            var handle = Path()
            for index in 0...32 {
                let angle = .pi + Double(index) / 32 * .pi
                let point = rotation.project(.init(x: cos(angle) * 28, y: -65 + sin(angle) * 33, z: 34))
                if index == 0 { handle.move(to: point) } else { handle.addLine(to: point) }
            }
            context.stroke(handle, with: .color(Color(hex: 0x9D7657)), style: .init(lineWidth: 5, lineCap: .round))
            if let mark = context.resolveSymbol(id: "approved-mark") {
                let center = rotation.project(.init(x: 0, y: 0, z: 33))
                let right = rotation.project(.init(x: 1, y: 0, z: 33))
                let down = rotation.project(.init(x: 0, y: 1, z: 33))
                var plane = context
                plane.concatenate(CGAffineTransform(a: right.x - center.x, b: right.y - center.y,
                    c: down.x - center.x, d: down.y - center.y, tx: center.x, ty: center.y))
                plane.draw(mark, at: .zero)
            }
            if let pin = context.resolveSymbol(id: "bookmark-pin") {
                var layer = context
                layer.opacity = max(0, min(1, q))
                layer.translateBy(x: size.width / 2 + 63, y: 55 - (1 - q) * 24)
                layer.rotate(by: .degrees(15 - tiltX * 0.4))
                layer.scaleBy(x: 0.6 + q * 0.4, y: 0.6 + q * 0.4)
                layer.draw(pin, at: .zero)
            }
        } symbols: {
            Image("MeminaMobileMark").renderingMode(.template).resizable().scaledToFit()
                .foregroundStyle(.white).frame(width: 42, height: 42).tag("approved-mark")
            MeminaPieceIcon("bookmark", size: 23).foregroundStyle(MeminaPieceTheme.ink)
                .frame(width: 47, height: 47).background(Color(hex: 0x759EF2), in: RoundedRectangle(cornerRadius: 13))
                .shadow(color: .black.opacity(0.35), radius: 7, x: 0, y: 7).tag("bookmark-pin")
        }
        .accessibilityHidden(true)
    }
}

private struct MeminaPhysicalProjection {
    struct Point { let x: Double; let y: Double; let z: Double }
    struct Face { let points: [Point]; let color: Color }
    let x: Double
    let y: Double
    let z: Double
    let scale: Double
    let centerX: Double
    let centerY: Double

    func rotated(_ point: Point) -> Point {
        let y1 = point.y * cos(x) - point.z * sin(x)
        let z1 = point.y * sin(x) + point.z * cos(x)
        let x2 = point.x * cos(y) + z1 * sin(y)
        let z2 = -point.x * sin(y) + z1 * cos(y)
        return .init(x: (x2 * cos(z) - y1 * sin(z)) * scale,
                     y: (x2 * sin(z) + y1 * cos(z)) * scale, z: z2 * scale)
    }
    func project(_ point: Point) -> CGPoint {
        let p = rotated(point)
        let perspective = 700 / (700 - p.z)
        return .init(x: centerX + p.x * perspective, y: centerY + p.y * perspective)
    }
    func depth(of points: [Point]) -> Double { points.map { rotated($0).z }.reduce(0, +) / Double(points.count) }
    static func boxFaces(width: Double, height: Double, depth: Double) -> [Face] {
        let a = width / 2, b = height / 2, c = depth / 2
        func point(_ x: Double, _ y: Double, _ z: Double) -> Point { .init(x: x, y: y, z: z) }
        return [
            .init(points: [point(-a,-b,-c),point(a,-b,-c),point(a,b,-c),point(-a,b,-c)], color: Color(hex: 0xB98F6E)),
            .init(points: [point(-a,-b,-c),point(-a,-b,c),point(-a,b,c),point(-a,b,-c)], color: Color(hex: 0xA57C5C)),
            .init(points: [point(a,-b,c),point(a,-b,-c),point(a,b,-c),point(a,b,c)], color: Color(hex: 0xCCAB8C)),
            .init(points: [point(-a,b,c),point(a,b,c),point(a,b,-c),point(-a,b,-c)], color: Color(hex: 0xAC8060)),
            .init(points: [point(-a,-b,c),point(a,-b,c),point(a,b,c),point(-a,b,c)], color: Color(hex: 0xE4C2A3))
        ]
    }
}

struct MeminaSelectedPhysicalStudy: View {
    let number: Int
    @State private var completed = false
    @State private var time = MeminaTimeWheels.Time(hour: 11, minute: 30)
    @State private var selectionID: String? = "thought"
    @State private var message: String?
    private let fixtureTalkID = UUID(uuidString: "00000000-0000-0000-0000-000000000038")!

    var body: some View {
        VStack(spacing: 18) {
            switch number {
            case 2:
                MeminaMeaningfulSuccess(milestone: .init(id: "first-conversation",
                    title: "Your first conversation", detail: "Ready to turn a moment into something you can keep",
                    completedTitle: "Nice work", completedDetail: "A conversation, now a memory",
                    continueTitle: "Keep the moment", completedContinueTitle: "Once more"),
                    completed: completed) { completed.toggle() }
            case 8:
                MeminaTimeWheels(selection: $time, onSelect: { message = "Selected " + $0.display },
                                 detail: "Choose a time for Thursday")
            case 66:
                MeminaDayHighlights(highlights: fixtureHighlights, selectionID: $selectionID) { source in
                    message = "Conversation source at " + source.offset.formatted(.number.precision(.fractionLength(1))) + " seconds"
                }
            case 69:
                MeminaMemoryEmpty(kind: .memory, primaryActionTitle: "Explore a conversation") {
                    message = "Conversation action selected"
                }
            default:
                Text("Component unavailable").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
            }
            if let message {
                Text(message).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    .accessibilityIdentifier("physical-study-output")
            }
        }
        .accessibilityIdentifier("selected-physical-study-" + String(number))
    }

    private var fixtureHighlights: [MeminaDayHighlights.Highlight] {
        let base = Date(timeIntervalSince1970: 1_791_443_040)
        return [
            .init(id: "thought", date: base, label: "A thought to keep", quote: "Let the conversation stay at the center",
                  context: "A calmer direction for Memina", speakerID: "fixture-maya", speakerName: "Maya", speakerAccent: .coral,
                  source: .init(talkID: fixtureTalkID, offset: 8.2)),
            .init(id: "chapter", date: base.addingTimeInterval(120), label: "Something to look forward to",
                  quote: "The first drawings will be ready on Thursday", context: "Planning the next chapter",
                  speakerID: "fixture-alex", speakerName: "Alex", speakerAccent: .blue,
                  source: .init(talkID: fixtureTalkID, offset: 16.8)),
            .init(id: "source", date: base.addingTimeInterval(240), label: "Words worth remembering",
                  quote: "A memory should always lead back to its source", context: "The shape of a good day",
                  speakerID: "fixture-maya", speakerName: "Maya", speakerAccent: .coral,
                  source: .init(talkID: fixtureTalkID, offset: 42.2))
        ]
    }
}

#Preview("2 Meaningful success") {
    ScrollView { MeminaSelectedPhysicalStudy(number: 2).padding(24) }.background(MeminaPieceTheme.background)
}
#Preview("8 Time wheels") {
    ScrollView { MeminaSelectedPhysicalStudy(number: 8).padding(24) }.background(MeminaPieceTheme.background)
}
#Preview("66 Day highlights") {
    ScrollView { MeminaSelectedPhysicalStudy(number: 66).padding(24) }.background(MeminaPieceTheme.background)
}
#Preview("69 Memory empty") {
    ScrollView { MeminaSelectedPhysicalStudy(number: 69).padding(24) }.background(MeminaPieceTheme.background)
}
#endif
