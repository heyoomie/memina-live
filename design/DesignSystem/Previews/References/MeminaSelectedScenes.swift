#if DEBUG
// Debug-only study, gallery or library: never part of a Release build.
import Foundation
import Observation
import SwiftUI

// Selected scene studies 61 / 74 / 75 / 78 / 90.
// Native counterparts of the reviewed component lab, not approved production placements.
// Source paths and the original authors are recorded in component-scenes-2026-10-08.json.

/// An analytical damped spring. Retargeting changes only the destination;
/// position and velocity remain the currently presented values.
nonisolated struct MeminaSceneSpring: Equatable, Sendable {
    private(set) var position: Double
    private(set) var velocity: Double
    private(set) var target: Double
    var duration: Double
    var bounce: Double

    init(_ position: Double, duration: Double = 0.65, bounce: Double = 0.08) {
        let value = position.isFinite ? position : 0
        self.position = value; velocity = 0; target = value
        self.duration = duration; self.bounce = bounce
    }

    var isSettled: Bool { abs(position - target) < 0.0002 && abs(velocity) < 0.002 }

    mutating func retarget(_ value: Double, duration: Double? = nil, bounce: Double? = nil) {
        guard value.isFinite else { return }
        target = value
        if let duration { self.duration = duration }
        if let bounce { self.bounce = bounce }
    }

    mutating func settle() { position = target; velocity = 0 }

    mutating func advance(_ interval: Double) {
        guard interval.isFinite, interval > 0 else { return }
        let dt = min(interval, 0.1)
        let omega = 5.8 / max(0.16, duration.isFinite ? duration : 0.65)
        let damping = max(0.64, min(1, 1 - (bounce.isFinite ? bounce : 0) * 1.8))
        let displacement = position - target
        let decay = exp(-damping * omega * dt)
        if damping > 0.999 {
            let slope = velocity + omega * displacement
            position = target + (displacement + slope * dt) * decay
            velocity = (velocity - omega * slope * dt) * decay
        } else {
            let frequency = omega * sqrt(1 - damping * damping)
            let coefficient = (velocity + damping * omega * displacement) / frequency
            let sine = sin(frequency * dt), cosine = cos(frequency * dt)
            let wave = displacement * cosine + coefficient * sine
            position = target + decay * wave
            velocity = decay * (-damping * omega * wave
                + frequency * (-displacement * sine + coefficient * cosine))
        }
        if !position.isFinite || !velocity.isFinite { settle() }
        if isSettled { settle() }
    }
}

/// The only clock owned by these studies. It stops entirely when hidden,
/// inactive, or reduced. The optional pond clock is decorative, never transport progress.
@MainActor @Observable final class MeminaSceneMotion {
    private(set) var springs: [MeminaSceneSpring]
    private(set) var elapsed = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var active = false
    @ObservationIgnored private var reduced = false
    @ObservationIgnored private var ambient = false

    init(_ values: [Double]) { springs = values.map { MeminaSceneSpring($0) } }
    isolated deinit { task?.cancel() }

    var isRunning: Bool { task != nil }
    func value(_ index: Int) -> Double { springs.indices.contains(index) ? springs[index].position : 0 }

    func retarget(_ values: [Double], duration: Double, bounce: Double = 0.08) {
        guard values.count == springs.count else { return }
        var next = springs
        for index in next.indices { next[index].retarget(values[index], duration: duration, bounce: bounce) }
        if reduced { for index in next.indices { next[index].settle() } }
        springs = next
        runIfNeeded()
    }

    func configure(active: Bool, reduced: Bool, ambient: Bool = false) {
        self.active = active; self.reduced = reduced; self.ambient = ambient
        if reduced {
            stop()
            var next = springs
            for index in next.indices { next[index].settle() }
            springs = next; elapsed = 0
        } else if !active { stop() }
        else { runIfNeeded() }
    }

    private func stop() { generation = UUID(); task?.cancel(); task = nil }

    private func runIfNeeded() {
        guard active, !reduced, task == nil, ambient || springs.contains(where: { !$0.isSettled }) else { return }
        let ticket = generation
        task = Task { @MainActor [weak self] in
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let now = ProcessInfo.processInfo.systemUptime
                let interval = min(1.0 / 30, max(0, now - previous))
                previous = now
                guard self?.advance(interval, ticket: ticket) == true else { break }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { break }
            }
            if self?.generation == ticket { self?.task = nil }
        }
    }

    private func advance(_ interval: Double, ticket: UUID) -> Bool {
        guard active, !reduced, generation == ticket else { return false }
        var next = springs
        for index in next.indices { next[index].advance(interval) }
        springs = next
        if ambient { elapsed += interval }
        return ambient || springs.contains(where: { !$0.isSettled })
    }
}

private struct MeminaSceneLifetime: ViewModifier {
    let motion: MeminaSceneMotion
    var active = true
    var ambient = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var visible = false
    private var running: Bool { active && visible && scenePhase == .active }

    func body(content: Content) -> some View {
        content
            .onAppear { visible = true; synchronize() }
            .onDisappear { visible = false; synchronize() }
            .onScrollVisibilityChange(threshold: 0.05) { visible = $0; synchronize() }
            .onChange(of: running) { _, _ in synchronize() }
            .onChange(of: reduced) { _, _ in synchronize() }
    }
    private func synchronize() { motion.configure(active: running, reduced: reduced, ambient: ambient) }
}

/// Keep outgoing text nodes while they fade, so rapid changes retarget their
/// existing presentation instead of replacing a half-visible label.
private struct MeminaSceneTextExchange: View {
    struct Layer: Identifiable { let id = UUID(); let text: String; var current = true }
    let text: String
    let font: Font
    var color = MeminaPieceTheme.text
    var alignment: Alignment = .leading
    var active = true
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var layers: [Layer] = []
    @State private var height: CGFloat = 0
    @State private var revision = 0
    @State private var visible = false
    private var canAnimate: Bool { active && visible && scenePhase == .active && !reduced }

    var body: some View {
        Group {
            if !canAnimate {
                Text(text).font(font).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: alignment)
            } else {
                ZStack(alignment: alignment) {
                    if layers.isEmpty { measured(text, id: UUID()) }
                    ForEach(layers) { layer in
                        measured(layer.text, id: layer.id)
                            .opacity(layer.current ? 1 : 0)
                            .offset(y: layer.current ? 0 : -7)
                            .blur(radius: layer.current ? 0 : 1.6)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .frame(height: height > 0 ? height : nil, alignment: alignment)
                .clipped()
                .onPreferenceChange(MeminaSceneTextHeights.self) { sizes in
                    guard let id = layers.last?.id, let measured = sizes[id], measured > 0 else { return }
                    if height == 0 { height = measured }
                    else if abs(height - measured) > 0.5 {
                        withAnimation(.spring(duration: 0.45, bounce: 0.02)) { height = measured }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
        .onAppear { visible = true; layers = [Layer(text: text)] }
        .onDisappear { visible = false }
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
        .onChange(of: text) { _, value in exchange(value) }
        .onChange(of: canAnimate) { _, value in
            if !value { layers = [Layer(text: text)]; height = 0; revision += 1 }
        }
        .task(id: "\(revision)-\(canAnimate)") {
            guard canAnimate else { return }
            do { try await Task.sleep(for: .milliseconds(1000)) } catch { return }
            guard !Task.isCancelled else { return }
            layers.removeAll { !$0.current }
        }
    }

    private func measured(_ value: String, id: UUID) -> some View {
        Text(value).font(font).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: alignment)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: MeminaSceneTextHeights.self, value: [id: geometry.size.height])
                }
            }
    }
    private func exchange(_ value: String) {
        guard layers.last?.text != value else { return }
        revision += 1
        if !canAnimate { layers = [Layer(text: value)]; height = 0; return }
        withAnimation(.spring(duration: 0.45, bounce: 0.02)) {
            for index in layers.indices { layers[index].current = false }
            layers.append(Layer(text: value))
        }
    }
}

private struct MeminaSceneTextHeights: PreferenceKey {
    static var defaultValue: [UUID: CGFloat] { [:] }
    static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct MeminaSceneMeasuredReveal<Content: View>: View {
    let progress: Double
    let content: Content
    @State private var measuredHeight: CGFloat = 0
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var amount: CGFloat { CGFloat(min(1, max(0, progress))) }

    init(progress: Double, @ViewBuilder content: () -> Content) {
        self.progress = progress; self.content = content()
    }

    var body: some View {
        content.fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: MeminaSceneRevealHeight.self, value: geometry.size.height)
                }
            }
            .offset(y: reduced ? 0 : (1 - amount) * 12)
            .blur(radius: reduced ? 0 : (1 - amount) * 2)
            .opacity(amount)
            .frame(height: measuredHeight * amount, alignment: .top)
            .clipped()
            .accessibilityHidden(amount < 0.95)
            .onPreferenceChange(MeminaSceneRevealHeight.self) { value in measuredHeight = max(0, value) }
    }
}

private struct MeminaSceneRevealHeight: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct MeminaScenePrimaryButton: View {
    let title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).font(MeminaPieceFont.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                MeminaPieceIcon("arrow.right", size: 18, scales: false)
            }
            .foregroundStyle(MeminaPieceTheme.ink).padding(.horizontal, 22).padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(MeminaAppearance.accent, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(MeminaSoftPressStyle())
    }
}

// MARK: 61, greeting only. The rejected avatar/profile expansion is absent.

nonisolated enum MeminaGreetingPeriod: String, CaseIterable, Sendable {
    case morning, afternoon, evening
    static func at(localHour: Int) -> Self {
        let hour = ((localHour % 24) + 24) % 24
        if (5..<12).contains(hour) { return .morning }
        if (12..<18).contains(hour) { return .afternoon }
        return .evening
    }
    var title: String {
        switch self { case .morning: "Good morning"; case .afternoon: "Good afternoon"; case .evening: "Good evening" }
    }
    func greeting(name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? title : title + ", " + name
    }
}

struct MeminaPersonalGreeting: View {
    let profileName: String
    let localHour: Int
    var sceneActive = true
    @State private var motion = MeminaSceneMotion([0])
    @Environment(\.meminaPieceReduceMotion) private var reduced
    private var period: MeminaGreetingPeriod { .at(localHour: localHour) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                ForEach(MeminaGreetingPeriod.allCases, id: \.self) { value in
                    Group {
                        if value == .evening { MeminaPieceIcon("moon", size: 30, scales: false) }
                        else { MeminaSceneSun().stroke(style: .init(lineWidth: 2, lineCap: .round)).frame(width: 30, height: 30) }
                    }
                        .foregroundStyle(MeminaAppearance.secondary)
                        .opacity(period == value ? 1 : 0)
                        .offset(y: reduced || period == value ? 0 : -8)
                        .scaleEffect(reduced || period == value ? 1 : 0.9)
                }
            }
                .frame(width: 38, height: 38)
                .animation(reduced ? nil : .spring(duration: 0.45, bounce: 0.04), value: period)
                .opacity(min(1, max(0, motion.value(0))))
                .offset(y: reduced ? 0 : (1 - motion.value(0)) * -8)
                .rotationEffect(.degrees(reduced ? 0 : (1 - motion.value(0)) * -12))
                .accessibilityHidden(true)
            MeminaSceneTextExchange(text: period.greeting(name: profileName),
                font: MeminaPieceFont.largeTitle, active: sceneActive)
            Text("A little room for what matters today").font(MeminaPieceFont.subheadline)
                .foregroundStyle(MeminaPieceTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MeminaSceneLifetime(motion: motion, active: sceneActive))
        .onAppear { motion.retarget([1], duration: 0.45, bounce: 0.04) }
        .accessibilityElement(children: .contain)
    }
}

/// A 24-unit sun in the selected Tabler line style, kept as a code-native vector because the
/// selected native asset set has no sun. This is not an SF Symbols fallback.
private struct MeminaSceneSun: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let origin = CGPoint(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        var path = Path(ellipseIn: CGRect(x: point(8, 8).x, y: point(8, 8).y, width: 8 * scale, height: 8 * scale))
        for (x1, y1, x2, y2) in [(3.0, 12.0, 4.0, 12.0), (12, 3, 12, 4), (20, 12, 21, 12), (12, 20, 12, 21),
                                  (5.6, 5.6, 6.3, 6.3), (17.7, 17.7, 18.4, 18.4),
                                  (5.6, 18.4, 6.3, 17.7), (17.7, 6.3, 18.4, 5.6)] {
            path.move(to: point(x1, y1)); path.addLine(to: point(x2, y2))
        }
        return path
    }
}

// MARK: 74, bounded living window for a future onboarding.

nonisolated enum MeminaOnboardingStep: Int, CaseIterable, Sendable {
    case step1, step2, step3
    var title: String {
        switch self {
        case .step1: "A little room to remember"
        case .step2: "Keep the things that matter"
        case .step3: "A day, held together"
        }
    }
    var detail: String {
        switch self {
        case .step1: "Let conversations become something you can return to"
        case .step2: "Find the ideas, tasks and meetings inside a conversation"
        case .step3: "Return to the important moments when you need them"
        }
    }
    var next: Self? { Self(rawValue: rawValue + 1) }
}

struct MeminaOnboardingWindow: View {
    @Binding var step: MeminaOnboardingStep
    var sceneActive = true
    var onContinue: () -> Void
    @State private var motion: MeminaSceneMotion

    init(step: Binding<MeminaOnboardingStep>, sceneActive: Bool = true, onContinue: @escaping () -> Void) {
        _step = step; self.sceneActive = sceneActive; self.onContinue = onContinue
        _motion = State(initialValue: MeminaSceneMotion([Double(step.wrappedValue.rawValue)]))
    }

    var body: some View {
        VStack(spacing: 24) {
            MeminaPondDrawing(time: motion.elapsed, scene: min(2, max(0, motion.value(0))))
                .aspectRatio(440.0 / 250, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("A small water scene with fish and flowers")
            VStack(spacing: 14) {
                MeminaSceneTextExchange(text: step.title, font: MeminaPieceFont.title3,
                    alignment: .center, active: sceneActive)
                MeminaSceneTextExchange(text: step.detail, font: MeminaPieceFont.subheadline,
                    color: MeminaPieceTheme.muted, alignment: .center, active: sceneActive)
            }
            HStack(spacing: 0) {
                ForEach(MeminaOnboardingStep.allCases, id: \.self) { item in
                    Button { step = item } label: {
                        Circle().fill(step == item ? MeminaAppearance.accent : MeminaPieceTheme.text.opacity(0.28))
                            .frame(width: step == item ? 8 : 5, height: step == item ? 8 : 5)
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Step \(item.rawValue + 1)")
                        .accessibilityAddTraits(step == item ? .isSelected : [])
                }
            }
            MeminaScenePrimaryButton(title: step == .step3 ? "Try a conversation" : "Continue") {
                if let next = step.next { step = next } else { onContinue() }
            }
        }
        .modifier(MeminaSceneLifetime(motion: motion, active: sceneActive, ambient: true))
        .onChange(of: step) { _, value in motion.retarget([Double(value.rawValue)], duration: 1.05, bounce: 0.05) }
    }
}

private struct MeminaPondDrawing: View {
    let time: Double
    let scene: Double
    var body: some View {
        Canvas { context, size in
            let sx = size.width / 440, sy = size.height / 250
            func point(_ x: Double, _ y: Double) -> CGPoint { .init(x: x * sx, y: y * sy) }
            var water = Path()
            water.move(to: point(0, 36))
            water.addCurve(to: point(151, 27), control1: point(60, 10), control2: point(94, 48))
            water.addCurve(to: point(320, 20), control1: point(230, -2), control2: point(260, 40))
            water.addCurve(to: point(440, 14), control1: point(375, 0), control2: point(410, 23))
            water.addLine(to: point(440, 250)); water.addLine(to: point(0, 250)); water.closeSubpath()
            context.drawLayer { layer in
                layer.clip(to: water)
                layer.fill(water, with: .linearGradient(Gradient(colors: [
                    Color(hex: 0x6388BB), Color(hex: 0x33475E), Color(hex: 0x759EF2).opacity(0.55)
                ]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                for index in 0..<12 {
                    var ripple = Path()
                    for x in stride(from: 0.0, through: 440, by: 8) {
                        let y = 30 + Double(index) * 21 + sin(x * 0.025 + time * 0.5 + Double(index)) * 3
                            + sin(x * 0.014 - time * 0.4) * 5
                        if x == 0 { ripple.move(to: point(x, y)) } else { ripple.addLine(to: point(x, y)) }
                    }
                    layer.stroke(ripple, with: .color(.white.opacity(0.08)), lineWidth: 0.6)
                }
                for index in 0..<5 {
                    let phase = time * 0.17 + Double(index) * 1.3 + scene * 0.5
                    let x = 220 + cos(phase) * (95 - scene * 9)
                    let y = 115 + sin(phase * 0.83 + Double(index)) * (55 + scene * 7)
                    let angle = atan2(cos(phase * 0.83 + Double(index)) * 0.83 * 55, -sin(phase) * 95)
                    var fish = layer
                    fish.translateBy(x: x * sx, y: y * sy); fish.rotate(by: .radians(angle))
                    let radius = CGFloat(index.isMultiple(of: 2) ? 9 : 12) * min(sx, sy)
                    fish.fill(Path(ellipseIn: .init(x: -radius, y: -radius * 0.36, width: radius * 2, height: radius * 0.72)),
                              with: .color(index.isMultiple(of: 2) ? MeminaAppearance.secondary : Color(hex: MeminaReferenceColors.mist)))
                    var tail = Path()
                    tail.move(to: .init(x: -radius * 0.6, y: 0))
                    tail.addLine(to: .init(x: -radius * 1.6, y: -radius * 0.48 + CGFloat(sin(time * 6 + Double(index))) * radius * 0.1))
                    tail.addLine(to: .init(x: -radius * 1.6, y: radius * 0.48 + CGFloat(sin(time * 6 + Double(index))) * radius * 0.1))
                    tail.closeSubpath()
                    fish.fill(tail, with: .color(index.isMultiple(of: 2) ? MeminaAppearance.secondary : Color(hex: MeminaReferenceColors.mist)))
                }
                for (x, y, angle, radius) in [(48.0, 72.0, -0.4, 39.0), (63, 100, 0.6, 31),
                                               (388, 182, 0.8, 39), (350, 198, 2.2, 32)] {
                    var leaf = layer
                    leaf.translateBy(x: x * sx, y: y * sy); leaf.rotate(by: .radians(angle))
                    let r = radius * min(sx, sy)
                    var path = Path(); path.move(to: .init(x: -r, y: 0))
                    path.addCurve(to: .init(x: r, y: 0), control1: .init(x: -r * 0.2, y: -r * 0.75),
                                  control2: .init(x: r * 0.75, y: -r * 0.5))
                    path.addCurve(to: .init(x: -r, y: 0), control1: .init(x: r * 0.3, y: r * 0.7),
                                  control2: .init(x: -r * 0.8, y: r * 0.6))
                    leaf.fill(path, with: .color(Color(hex: 0x4A5769)))
                }
                for (x, y, radius) in [(50.0, 98.0, 16.0), (391, 199, 12), (325, 225, 9)] {
                    var flower = layer; flower.translateBy(x: x * sx, y: y * sy)
                    let r = radius * min(sx, sy)
                    for _ in 0..<6 {
                        flower.rotate(by: .degrees(60))
                        flower.fill(Path(ellipseIn: .init(x: -r * 0.15, y: -r * 0.34, width: r * 1.4, height: r * 0.68)),
                                    with: .color(Color(hex: MeminaReferenceColors.mist)))
                    }
                    flower.fill(Path(ellipseIn: .init(x: -r * 0.22, y: -r * 0.22, width: r * 0.44, height: r * 0.44)),
                                with: .color(MeminaAppearance.secondary))
                }
            }
        }
        .background(MeminaPieceTheme.background)
    }
}

// MARK: 75, preview-only archive with coordinated cover, clasp, pages and shadow.

nonisolated enum MeminaArchiveMaterial: String, CaseIterable, Sendable {
    case rose, blue, mist
    var index: Double { switch self { case .rose: 0; case .blue: 1; case .mist: 2 } }
    var title: String { self == .rose ? "Coral" : rawValue.capitalized }
}

nonisolated struct MeminaArchiveMemory: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let context: String
    init(id: UUID = UUID(), title: String, context: String) { self.id = id; self.title = title; self.context = context }
}

struct MeminaMemoryArchive: View {
    @Binding var open: Bool
    @Binding var material: MeminaArchiveMaterial
    let previewMemories: [MeminaArchiveMemory]
    var sceneActive = true
    @State private var motion: MeminaSceneMotion

    init(open: Binding<Bool>, material: Binding<MeminaArchiveMaterial>,
         previewMemories: [MeminaArchiveMemory], sceneActive: Bool = true) {
        _open = open; _material = material; self.previewMemories = previewMemories; self.sceneActive = sceneActive
        _motion = State(initialValue: MeminaSceneMotion([open.wrappedValue ? 1 : 0, material.wrappedValue.index]))
    }

    var body: some View {
        VStack(spacing: 20) {
            Button { open.toggle() } label: {
                MeminaArchiveDrawing(open: motion.value(0), material: motion.value(1), memories: Array(previewMemories.prefix(3)))
                    .frame(maxWidth: .infinity).frame(height: 310).contentShape(.rect)
            }.buttonStyle(MeminaSoftPressStyle())
                .accessibilityLabel(open ? "Close memory archive" : "Open memory archive")
                .accessibilityValue(open ? "Opened, \(previewMemories.count) preview memories" : "Closed")
                .accessibilityHint(previewMemories.prefix(3).map(\.title).joined(separator: ", "))
            MeminaSceneTextExchange(text: "Your days, kept close", font: MeminaPieceFont.title3,
                alignment: .center, active: sceneActive)
            Text("Small moments make a life worth remembering").font(MeminaPieceFont.subheadline)
                .foregroundStyle(MeminaPieceTheme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                ForEach(MeminaArchiveMaterial.allCases, id: \.self) { value in
                    Button { material = value } label: {
                        Circle().fill(MeminaArchiveDrawing.tint(value.index))
                            .frame(width: 22, height: 22)
                            .padding(5).overlay(Circle().strokeBorder(material == value ? MeminaPieceTheme.text : .clear, lineWidth: 1))
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel(value.title + " material")
                        .accessibilityAddTraits(material == value ? .isSelected : [])
                }
            }
            MeminaSceneTextExchange(text: open
                ? (previewMemories.isEmpty ? "No memories here yet" : "\(min(3, previewMemories.count)) memories in reach")
                : "Open the archive", font: MeminaPieceFont.caption, color: MeminaPieceTheme.muted,
                alignment: .center, active: sceneActive)
        }
        .modifier(MeminaSceneLifetime(motion: motion, active: sceneActive))
        .onChange(of: open) { _, value in motion.retarget([value ? 1 : 0, material.index], duration: 0.85, bounce: 0.12) }
        .onChange(of: material) { _, value in motion.retarget([open ? 1 : 0, value.index], duration: 0.65, bounce: 0) }
    }
}

private struct MeminaArchiveDrawing: View {
    let open: Double
    let material: Double
    let memories: [MeminaArchiveMemory]
    private var amount: Double { min(1.03, max(-0.03, open)) }

    static func tint(_ position: Double) -> Color {
        let palettes: [(Double, Double, Double)] = [(236, 165, 135), (117, 158, 242), (242, 242, 240)]
        let value = position.isFinite ? min(2, max(0, position)) : 0
        let a = Int(value.rounded(.down)), b = min(2, a + 1), fraction = value - Double(a)
        let first = palettes[a], next = palettes[b]
        return Color(red: (first.0 + (next.0 - first.0) * fraction) / 255,
                     green: (first.1 + (next.1 - first.1) * fraction) / 255,
                     blue: (first.2 + (next.2 - first.2) * fraction) / 255)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(1, max(0.5, geometry.size.width / 310))
            let tint = Self.tint(material)
            ZStack {
                Ellipse().fill(.black.opacity(0.32)).frame(width: 204 + amount * 32, height: 18)
                    .blur(radius: 14).offset(x: amount * 12, y: 126)
                ZStack {
                    RoundedRectangle(cornerRadius: 22).fill(tint.mix(with: .black, by: 0.35))
                        .frame(width: 214, height: 208).offset(x: 9, y: 6)
                    RoundedRectangle(cornerRadius: 8).fill(tint.mix(with: .black, by: 0.27))
                        .frame(width: 20, height: 190).offset(x: -107)
                    ForEach(Array(memories.enumerated()), id: \.element.id) { index, memory in
                        let phase = min(1, max(0, (amount - Double(index) * 0.055) / (1 - Double(index) * 0.055)))
                        VStack(alignment: .leading, spacing: 12) {
                            Text(memory.title).font(MeminaPieceFont.caption.weight(.semibold))
                                .foregroundStyle(MeminaPieceTheme.ink)
                            Text(memory.context).font(MeminaPieceFont.caption2)
                                .foregroundStyle(Color(hex: 0x4A5769))
                            Spacer(minLength: 0)
                        }
                        .padding(18).frame(width: 188, height: 164, alignment: .topLeading)
                        .background(Color(hex: index == 0 ? 0xF2F2F0 : index == 1 ? 0xE8E6E3 : 0xD8DEE8),
                                    in: RoundedRectangle(cornerRadius: 13))
                        .rotationEffect(.degrees([-2.0, 6, -8][index] + [3.0, 8, -4][index] * phase))
                        .offset(x: phase * [3.0, 9, 13][index], y: -phase * [23.0, 11, 3][index])
                        .shadow(color: .black.opacity(0.15), radius: 6, x: 0, y: 4)
                        .zIndex(Double(3 - index))
                    }
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 22)
                            .fill(LinearGradient(colors: [tint.opacity(0.72), tint.opacity(0.88)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text("Memina\nMemory archive").font(MeminaPieceFont.caption.weight(.medium))
                            .foregroundStyle(MeminaPieceTheme.ink).padding(22)
                        RoundedRectangle(cornerRadius: 22)
                            .fill(LinearGradient(colors: [.white.opacity(0.27), .clear, .clear, .white.opacity(0.12)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        RoundedRectangle(cornerRadius: 8).fill(tint.mix(with: .white, by: 0.28))
                            .frame(width: 28, height: 46)
                            .overlay { RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.42)).frame(width: 10, height: 18) }
                            .rotation3DEffect(.degrees(amount * 24), axis: (x: 0, y: 1, z: 0))
                            .offset(x: 189 + amount * 8, y: 84)
                    }
                    .frame(width: 214, height: 208)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .rotation3DEffect(.degrees(-86 * amount), axis: (x: 0, y: 1, z: 0),
                                      anchor: .leading, perspective: 0.35)
                    .zIndex(10)
                }
                .rotation3DEffect(.degrees(-12 + 3 * amount), axis: (x: 1, y: 0, z: 0), perspective: 0.3)
                .rotation3DEffect(.degrees(-19 + 27 * amount), axis: (x: 0, y: 1, z: 0), perspective: 0.3)
                .rotationEffect(.degrees(-6 + 6 * amount)).offset(y: -4 * amount)
            }
            .scaleEffect(scale)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }.accessibilityHidden(true)
    }
}

// MARK: 78, the existing approved mark, optional first-time introduction.

nonisolated enum MeminaBrandIntroductionPhase: String, Sendable { case mark, welcome }

struct MeminaBrandIntroduction: View {
    @Binding var phase: MeminaBrandIntroductionPhase
    let approvedMark: Image
    var sceneActive = true
    var onContinue: () -> Void
    var onSkip: () -> Void
    @State private var motion = MeminaSceneMotion([0, 0])

    init(phase: Binding<MeminaBrandIntroductionPhase>, approvedMark: Image = Image("MeminaMobileMark"),
         sceneActive: Bool = true, onContinue: @escaping () -> Void, onSkip: @escaping () -> Void) {
        _phase = phase; self.approvedMark = approvedMark; self.sceneActive = sceneActive
        self.onContinue = onContinue; self.onSkip = onSkip
    }

    var body: some View {
        let assembled = min(1.04, max(0, motion.value(0)))
        let welcome = min(1, max(0, motion.value(1)))
        VStack(spacing: 24) {
            ZStack {
                ForEach(0..<3) { index in
                    let arrival = min(1.04, max(0, (assembled - Double(index) * 0.06) / (1 - Double(index) * 0.06)))
                    let color = [MeminaAppearance.secondary, MeminaAppearance.accent, Color(hex: 0x3D414A)][index]
                    RoundedRectangle(cornerRadius: 32 - welcome * 8)
                        .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.09), color],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 142 - welcome * 37, height: 142 - welcome * 37)
                        .offset(x: [9.0, 3, 0][index] * (1 - welcome) + [24.0, -18, 10][index] * (1 - arrival),
                                y: [9.0, 4, 0][index] * (1 - welcome) + [27.0, -22, 15][index] * (1 - arrival))
                        .rotationEffect(.degrees((1 - arrival) * [12.0, -14, 7][index]))
                        .opacity(min(1, arrival))
                        .shadow(color: .black.opacity(0.26), radius: 12, x: 0, y: 7)
                }
                approvedMark.renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(MeminaPieceTheme.text)
                    .frame(width: 82 - welcome * 24, height: 82 - welcome * 24)
                    .scaleEffect(0.75 + assembled * 0.25)
                    .opacity(min(1, max(0, (assembled - 0.2) / 0.8)))
            }
            .frame(height: 180 - welcome * 42)
            .rotation3DEffect(.degrees(-8 * (1 - welcome)), axis: (x: 1, y: 0, z: 0))
            .rotation3DEffect(.degrees(-13 * (1 - welcome)), axis: (x: 0, y: 1, z: 0))
            .accessibilityHidden(true)
            MeminaSceneMeasuredReveal(progress: welcome) {
                VStack(spacing: 14) {
                    Text("A little more presence").font(MeminaPieceFont.largeTitle)
                    Text("Conversations become memories\nYou choose what stays with you")
                        .font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            MeminaScenePrimaryButton(title: phase == .mark ? "Meet Memina" : "Get started") {
                if phase == .mark { phase = .welcome } else { onContinue() }
            }
            Button(action: onSkip) {
                Text("Go to a conversation").font(MeminaPieceFont.subheadline)
                    .foregroundStyle(MeminaPieceTheme.muted).frame(minHeight: 44)
            }.buttonStyle(MeminaSoftPressStyle())
        }
        .frame(maxWidth: .infinity)
        .modifier(MeminaSceneLifetime(motion: motion, active: sceneActive))
        .onAppear { motion.retarget([1, phase == .welcome ? 1 : 0], duration: 1.1, bounce: 0.13) }
        .onChange(of: phase) { _, value in motion.retarget([1, value == .welcome ? 1 : 0], duration: 0.85, bounce: 0.1) }
    }
}

// MARK: 90, a library-only header driven by the caller's actual scroll geometry.

struct MeminaCollapsingTalkHeader: View {
    let title: String
    let context: String
    let scrollOffset: Double
    var sceneActive = true
    var onSearch: (String) -> Void
    var onBack: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.meminaPieceReduceMotion) private var reduced
    @State private var motion = MeminaSceneMotion([0])
    @State private var searching = false
    @State private var query = ""
    @FocusState private var focus: Bool
    private var collapse: Double { min(1, max(0, motion.value(0))) }
    static func fraction(scrollOffset: Double) -> Double { scrollOffset.isFinite ? min(1, max(0, scrollOffset / 100)) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) { MeminaPieceIcon("chevron.backward", size: 20, scales: false).frame(width: 44, height: 44) }
                    .accessibilityLabel("Back")
                if !typeSize.isAccessibilitySize {
                    Text(title).font(MeminaPieceFont.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(collapse).accessibilityHidden(collapse < 0.95)
                } else { Spacer(minLength: 0) }
                Button { searching.toggle(); focus = searching; updateTarget() } label: {
                    MeminaPieceIcon(searching ? "xmark" : "magnifyingglass", size: 20, scales: false).frame(width: 44, height: 44)
                }.accessibilityLabel(searching ? "Close search" : "Search this talk")
            }.buttonStyle(MeminaSoftPressStyle()).foregroundStyle(MeminaPieceTheme.text)
            if typeSize.isAccessibilitySize, collapse > 0.95 {
                Text(title).font(MeminaPieceFont.headline).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(MeminaPieceTheme.text).padding(.vertical, 8)
            }
            MeminaSceneMeasuredReveal(progress: 1 - collapse) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(MeminaPieceFont.largeTitle).foregroundStyle(MeminaPieceTheme.text)
                    Text(context).font(MeminaPieceFont.subheadline).foregroundStyle(MeminaPieceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20).padding(.bottom, 20)
                    .scaleEffect(reduced ? 1 : 1 - collapse * 0.08, anchor: .topLeading)
            }
            if searching {
                HStack(spacing: 8) {
                    TextField("Find a phrase", text: $query).font(MeminaPieceFont.body)
                        .focused($focus).tint(MeminaAppearance.accent).foregroundStyle(MeminaPieceTheme.text)
                        .accessibilityLabel("Search this talk").onSubmit { onSearch(query) }
                    Button { onSearch(query) } label: {
                        MeminaPieceIcon("arrow.right", size: 18, scales: false).frame(width: 44, height: 44)
                    }.buttonStyle(MeminaSoftPressStyle()).accessibilityLabel("Find phrase")
                }
                .padding(12).background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .modifier(MeminaSceneLifetime(motion: motion, active: sceneActive))
        .onAppear { updateTarget() }
        .onChange(of: scrollOffset) { _, _ in updateTarget() }
        .onChange(of: sceneActive) { _, _ in updateTarget() }
    }
    private func updateTarget() {
        motion.retarget([searching ? 1 : Self.fraction(scrollOffset: scrollOffset)], duration: 0.25, bounce: 0)
    }
}

/// Isolated entry used by the selected-component catalogue and standalone Previews.
/// The local examples and actions do not touch AppSession, recordings or storage.
struct MeminaSelectedScenesStudy: View {
    let number: Int
    @State private var hour = 8
    @State private var step = MeminaOnboardingStep.step1
    @State private var sceneActive = true
    @State private var archiveOpen = false
    @State private var material = MeminaArchiveMaterial.rose
    @State private var phase = MeminaBrandIntroductionPhase.mark
    @State private var offset = 0.0
    @State private var status = ""
    private static let memories = [
        MeminaArchiveMemory(title: "The next chapter", context: "A conversation with Maya"),
        MeminaArchiveMemory(title: "Thursday at eleven", context: "A moment to look forward to"),
        MeminaArchiveMemory(title: "Words to keep", context: "A quieter direction")
    ]

    var body: some View {
        Group {
            switch number {
            case 61:
                VStack(alignment: .leading, spacing: 32) {
                    MeminaPersonalGreeting(profileName: "Alex", localHour: hour)
                    HStack(spacing: 4) {
                        ForEach([(8, "Morning"), (14, "Afternoon"), (20, "Evening")], id: \.0) { value in
                            Button { hour = value.0 } label: {
                                Text(value.1).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.text)
                                    .padding(.horizontal, 9).frame(minHeight: 44)
                                    .background(hour == value.0 ? MeminaPieceTheme.control : .clear,
                                                in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(MeminaSoftPressStyle())
                                .accessibilityAddTraits(hour == value.0 ? .isSelected : [])
                        }
                    }
                }
            case 74:
                VStack(spacing: 16) {
                    MeminaOnboardingWindow(step: $step, sceneActive: sceneActive) { status = "Continue selected" }
                    Button { sceneActive.toggle() } label: {
                        Text(sceneActive ? "Pause scene" : "Resume scene").font(MeminaPieceFont.caption)
                            .foregroundStyle(MeminaPieceTheme.muted).frame(minHeight: 44)
                    }.buttonStyle(MeminaSoftPressStyle())
                }
            case 75:
                MeminaMemoryArchive(open: $archiveOpen, material: $material, previewMemories: Self.memories)
            case 78:
                MeminaBrandIntroduction(phase: $phase, onContinue: { status = "Continue selected" },
                    onSkip: { status = "Skip selected" })
            case 90:
                VStack(spacing: 0) {
                    MeminaCollapsingTalkHeader(title: "Planning the next chapter", context: "Thursday, 11:00",
                        scrollOffset: offset, onSearch: { status = $0.isEmpty ? "Enter a phrase" : "Find: " + $0 },
                        onBack: { status = "Back selected" })
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            ForEach(0..<10) { index in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(index.isMultiple(of: 2) ? "Alex" : "Maya")
                                        .font(MeminaPieceFont.caption.weight(.semibold))
                                        .foregroundStyle(index.isMultiple(of: 2) ? MeminaAppearance.accent : MeminaAppearance.secondary)
                                    Text(["We can make the next version a little quieter",
                                          "Let the conversation stay at the center",
                                          "The first drawings will be ready on Thursday"][index % 3])
                                        .font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.text)
                                        .fixedSize(horizontal: false, vertical: true)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.padding(.vertical, 16)
                    }
                    .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top }
                        action: { _, value in offset = value }
                }.frame(height: 530)
            default:
                Text("Select a scene").font(MeminaPieceFont.body).foregroundStyle(MeminaPieceTheme.muted)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(MeminaPieceTheme.background)
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            if !status.isEmpty {
                Text(status).font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                    .padding(10).background(MeminaPieceTheme.control, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("scene-action-result")
            }
        }
    }
}

#Preview("61 Personal greeting") { MeminaSelectedScenesStudy(number: 61) }
#Preview("74 Onboarding window") { MeminaSelectedScenesStudy(number: 74) }
#Preview("75 Memory archive") { MeminaSelectedScenesStudy(number: 75) }
#Preview("78 Brand introduction") { MeminaSelectedScenesStudy(number: 78) }
#Preview("90 Collapsing talk header") { MeminaSelectedScenesStudy(number: 90) }
#endif
