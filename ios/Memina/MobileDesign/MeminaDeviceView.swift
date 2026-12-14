import SwiftUI
import UIKit

/// The band's connection in the header and its battery at the bottom, using the T3 visual roles.
struct MeminaDeviceView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @ScaledMetric(relativeTo: .title3) private var titlePointSize = MeminaTextRole.title.size
    /// Embedded callers can supply their own header.
    var showsHeader = true
    var backLabel = String(memina: "Back")
    var backIdentifier = "device-back"
    var titleIdentifier = "device-title"
    private var reduced: Bool { appReduced }

    private struct Link {
        let title: LocalizedStringResource
        let color: Color
        let connected: Bool
    }

    var body: some View {
        let telemetry = session.deviceTelemetry(at: .now)
        let link = link(telemetry)
        VStack(spacing: 0) {
            if showsHeader { header(link) }
            GeometryReader { viewport in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !showsHeader { connection(link) }
                        if !link.connected {
                            howToConnect.transition(reduced ? .identity : .opacity)
                        }
                        Spacer(minLength: 24)
                        MeminaDeviceBattery()
                    }
                    .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 24)
                    .frame(minHeight: viewport.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .accessibilityIdentifier("device-scroll")
            }
        }
        .animation(reduced ? nil : T3LoginTheme.transition, value: link.connected)
        .foregroundStyle(T3LoginTheme.text)
        .background(T3LoginTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: BandDockHiddenPreference.self, value: true)
        .background(BandNavigationGestures().frame(width: 0, height: 0))
    }

    private func header(_ link: Link) -> some View {
        let titleCapHeight = (UIFont(name: MDSFont.name(.semibold), size: titlePointSize)?.capHeight ?? titlePointSize)
        return HStack(spacing: 4) {
            Button {
                dismiss()
            } label: {
                Image("T3DeviceBack").renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 24, height: 24).accessibilityHidden(true)
                    .offset(y: -0.5)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel(Text(verbatim: backLabel))
            .accessibilityIdentifier(backIdentifier)
            VStack(alignment: .leading, spacing: 4) {
                Text("Memina band").meminaText(.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(titleIdentifier)
                connection(link)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alignmentGuide(VerticalAlignment.center) { dimensions in
                dimensions[.firstTextBaseline] - titleCapHeight / 2
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private func connection(_ link: Link) -> some View {
        HStack(spacing: 4) {
            Circle().fill(link.color).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(memina: link.title).meminaText(.counter)
                .foregroundStyle(T3LoginTheme.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("device-connection")
    }

    private func link(_ telemetry: MeminaDeviceTelemetry) -> Link {
        let audio = session.activeCapture.audio
        let bandTake = audio.recordingSource == .band && audio.state != .idle
        if bandTake && audio.state == .recording {
            return Link(title: "Connected", color: T3LoginTheme.success, connected: true)
        }
        if audio.isResuming || (audio.isStarting && audio.source == .band) || audio.bandPhase.isEstablishing {
            return Link(title: "Connecting", color: T3DeviceTone.warning, connected: false)
        }
        if telemetry.status.connected {
            return Link(title: "Connected", color: T3LoginTheme.success, connected: true)
        }
        return Link(title: "Not connected", color: T3LoginTheme.muted, connected: false)
    }

    private var howToConnect: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How to connect").meminaText(.item).accessibilityAddTraits(.isHeader)
            step(1, "Put on Memina band and keep it near your iPhone")
            step(2, "In App settings, turn on Record with Memina band")
            step(3, "Start a talk and Memina connects to the band by itself")
        }
        .modifier(T3DevicePanel())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("device-how-to-connect")
    }

    private func step(_ number: Int, _ text: LocalizedStringResource) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").meminaText(.counter).monospacedDigit()
                .foregroundStyle(MeminaT3.link).frame(minWidth: 16, alignment: .leading)
                .accessibilityHidden(true)
            Text(memina: text).meminaText(.secondary).foregroundStyle(T3LoginTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number), \(String(memina: text))")
    }
}

/// Only example battery values tick with the clock. Actual telemetry remains event driven.
private struct MeminaDeviceBattery: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var mounted = false
    private var reduced: Bool { appReduced }
    private var canAnimate: Bool { mounted && isVisible && scenePhase == .active && !reduced }

    var body: some View {
        let telemetry = session.deviceTelemetry(at: .now)
        Group {
            if telemetry.demoBattery {
                TimelineView(.animation(minimumInterval: 1, paused: scenePhase != .active || !mounted || !isVisible)) { tick in
                    reading(session.deviceTelemetry(at: tick.date))
                }
            } else {
                reading(telemetry)
            }
        }
        .onAppear { mounted = true }.onDisappear { mounted = false }
    }

    private func reading(_ telemetry: MeminaDeviceTelemetry) -> some View {
        let percent = telemetry.status.validBatteryPercent
        let stacked = typeSize.isAccessibilitySize
        let labelLayout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            labelLayout {
                Text("Battery").meminaText(.counter)
                    .foregroundStyle(T3LoginTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let percent {
                        T3HomeBatteryPercentage(percent: percent, charging: telemetry.charging,
                                                role: .screenTitle, chargingIconSize: 16)
                            .foregroundStyle(percent <= 30 ? T3DeviceTone.battery(percent) : T3LoginTheme.text)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("Unavailable").meminaText(.item).foregroundStyle(T3LoginTheme.muted)
                            .multilineTextAlignment(stacked ? .leading : .trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: stacked ? .leading : .trailing)
            }
            GeometryReader { geometry in
                Capsule().fill(Color.white.opacity(0.03)).overlay(alignment: .leading) {
                    if let percent {
                        Capsule().fill(T3DeviceTone.battery(percent))
                            .frame(width: geometry.size.width * CGFloat(percent) / 100)
                            .overlay {
                                if telemetry.charging && canAnimate && percent > 0 {
                                    T3DeviceChargingSweep()
                                }
                            }
                            .clipShape(.capsule)
                    }
                }
            }
            .frame(height: 8).accessibilityHidden(true)
            .animation(reduced ? nil : T3LoginTheme.transition, value: percent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel("Battery")
        .accessibilityValue(telemetry.status.validBatteryPercent.map { "\($0) percent\(telemetry.charging ? ", charging" : "")" } ?? "Unavailable")
        .accessibilityIdentifier("device-battery")
    }
}

/// T3 live-activity-focus: a 4.5rem window, 2.2s cycle, steps(30), and the original mask stops.
private struct T3DeviceChargingSweep: View {
    @State private var startedAt = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 2.2 / 30)) { tick in
            let elapsed = max(0, tick.date.timeIntervalSince(startedAt))
            let phase = floor(elapsed.truncatingRemainder(dividingBy: 2.2) / 2.2 * 30) / 30
            GeometryReader { geometry in
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: T3LoginTheme.text.opacity(0.12), location: 0.15),
                    .init(color: T3LoginTheme.text.opacity(0.55), location: 0.35),
                    .init(color: T3LoginTheme.text, location: 0.5),
                    .init(color: T3LoginTheme.text.opacity(0.55), location: 0.65),
                    .init(color: T3LoginTheme.text.opacity(0.12), location: 0.85),
                    .init(color: .clear, location: 1)
                ], startPoint: .leading, endPoint: .trailing)
                .frame(width: 72)
                .offset(x: -72 + phase * (geometry.size.width + 144))
            }
        }
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct T3DevicePanel: ViewModifier {
    func body(content: Content) -> some View {
        let shape = MeminaSquircle(cornerRadius: MeminaMobileCorners.container)
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(T3LoginTheme.surface, in: shape)
            .overlay { shape.strokeBorder(T3LoginTheme.border) }
    }
}

enum T3DeviceTone {
    static let warning = Color(hex: 0xFE9A00)
    static func battery(_ percent: Int) -> Color {
        percent <= 20 ? T3LoginTheme.error : percent <= 30 ? warning : T3LoginTheme.success
    }
}
