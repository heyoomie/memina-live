// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina: native touch tracking, monotonic timing, semantic colors, Sora and Tabler
import SwiftUI

struct MeminaHoldToConfirm: View {
    var title: String
    var icon: String = "checkmark"
    var committedTitle: String = String(memina: "Confirmed")
    var duration: Double = 1.2
    var material: MeminaButtonMaterial? = .inset
    var tint: Color = MeminaPieceTheme.ice
    /// Texts around the control that fall apart while it is held.
    var crumble: MeminaHoldCrumble? = nil
    var action: () -> Void

    @Environment(\.self) private var environment
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var hold = MeminaHoldProgress()
    @State private var size: CGSize = .zero
    @State private var settledProgress = 0.0
    @State private var passed = 0
    @State private var ticks = 0
    @State private var commits = 0

    private var shape: AnyShape {
        if let material { return AnyShape(RoundedRectangle(cornerRadius: material.radius, style: .continuous)) }
        return AnyShape(Capsule())
    }
    private var committed: Bool { hold.phase == .committed }
    private var holding: Bool { hold.phase == .holding }
    private var fill: Color { committed ? MeminaPieceTheme.success : tint }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        let fillColor = fill
        let resolved = fillColor.resolve(in: environment)
        let luminance = 0.2126 * resolved.linearRed + 0.7152 * resolved.linearGreen + 0.0722 * resolved.linearBlue
        // Use whichever ink has greater WCAG contrast on this tint in the current appearance.
        let ink: Color = (luminance + 0.05) / 0.05 > 1.05 / (luminance + 0.05) ? .black : .white
        return TimelineView(.animation(minimumInterval: 1 / 60, paused: !holding)) { _ in
            let progress = holding ? hold.progress(at: now) : settledProgress
            let startWidth = min(60, size.width)
            let width = progress > 0 || holding || committed ? startWidth + max(0, size.width - startWidth) * progress : 0
            ZStack(alignment: .leading) {
                shape.fill(MeminaPieceTheme.raised)
                shape.fill(fillColor).frame(width: width)
                label(ink: MeminaPieceTheme.text)
                label(ink: ink)
                    .mask(alignment: .leading) { shape.frame(width: width) }
                milestones(ink: ink)
            }
            .frame(minHeight: 60)
            .clipShape(shape)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .scaleEffect(reduceMotion ? 1 : holding ? 1.03 : committed ? 1.025 : 1)
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: holding)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: committed)
        .opacity(isEnabled ? 1 : 0.45)
        .overlay {
            MeminaPressSurface(enabled: isEnabled && !committed, margin: 16) { event in
                switch event {
                case .began: begin()
                case .released, .cancelled: cancel()
                case .moved: break
                }
            }.accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(!isEnabled ? String(memina: "Disabled") : committed ? committedTitle : holding ? String(memina: "Holding") : String(memina: "Ready"))
        .accessibilityHint("Touch and hold to confirm or activate with VoiceOver")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard hold.activateAccessibly(enabled: isEnabled) else { return }
            complete()
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.15 + Double(passed) * 0.2), trigger: ticks)
        .sensoryFeedback(.success, trigger: commits)
        .task(id: hold.generation) {
            let ticket = hold.generation
            if holding {
                for step in 1...4 {
                    let deadline = hold.started + hold.duration * Double(step) / 4
                    do { try await Task.sleep(for: .seconds(max(0, deadline - now))) } catch { return }
                    guard !Task.isCancelled, ticket == hold.generation, holding, isEnabled else { return }
                    if step < 4 { passed = step; ticks += 1 }
                }
                guard hold.commit(generation: ticket, at: now, enabled: isEnabled) else { return }
                complete()
            }
            if committed {
                do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
                guard !Task.isCancelled, ticket == hold.generation else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                    settledProgress = 0
                    hold.reset(generation: ticket)
                }
            }
        }
        .onChange(of: isEnabled) { _, enabled in if !enabled { cancel() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancel() } }
        .onDisappear { cancel(); hold.reset(generation: hold.generation) }
    }

    private func label(ink: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                MeminaPieceIcon(committed ? "checkmark" : icon, size: 22, scales: false)
                    .foregroundStyle(ink)
            }.frame(width: 48, height: 48)
            Text(committed ? committedTitle : title)
                .font(MeminaPieceFont.body.weight(.semibold))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.trailing, 48)
        }.padding(6)
    }

    private func milestones(ink: Color) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(1..<4) { index in
                let on = passed >= index && holding
                Circle().fill(on ? ink.opacity(0.75) : MeminaPieceTheme.text.opacity(0.28))
                    .frame(width: 5, height: 5)
                    .scaleEffect(on && !reduceMotion ? 1.6 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: on)
                    .position(x: min(60, size.width) + max(0, size.width - 60) * Double(index) / 4, y: size.height - 9)
            }
        }.opacity(committed ? 0 : 1).allowsHitTesting(false)
    }

    private func begin() {
        guard hold.begin(at: now, duration: duration, enabled: isEnabled) else { return }
        settledProgress = 0
        passed = 0
        crumble?.begin(at: hold.started, duration: hold.duration)
    }

    private func cancel() {
        guard holding else { return }
        settledProgress = hold.progress(at: now)
        crumble?.release(at: now)
        hold.cancel()
        passed = 0
        withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.2)) { settledProgress = 0 }
    }

    private func complete() {
        settledProgress = 1
        passed = 0
        commits += 1
        crumble?.commit()
        action()
    }
}
