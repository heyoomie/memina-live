import SwiftUI

/// Previous band / date / profile arrangement. Values come from T3 button, toggle and calendar sources.
struct T3HomeHeader: View {
    var bandVariant: T3HomeBandVariant = .original
    @Environment(AppSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.bandIsVisible) private var isVisible
    @ScaledMetric(relativeTo: .subheadline) private var dockLabelPointSize = MeminaDockLayout.labelBaseSize
    @ScaledMetric(relativeTo: .subheadline) private var streakPointSize = MeminaTextRole.selectedSegment.size
    @ScaledMetric(relativeTo: .subheadline) private var dateScale: CGFloat = 1
    @State private var availableWidth: CGFloat = 0
    #if DEBUG
    @State private var streakDate = Date.now
    #endif
    @Binding var filter: MeminaTalkDateFilter
    @Binding var calendarOpen: Bool
    let openDevice: () -> Void
    let openProfile: () -> Void
    var bandFrameChanged: ((CGRect) -> Void)? = nil
    var floatsOverContent = false
    var calendarSpace: Namespace.ID
    var dateTriggerChanged: (CGRect) -> Void
    private var dateControlHeight: CGFloat { max(30, MeminaTextRole.selectedSegment.line * dateScale + 6) }
    private var dateControlWidth: CGFloat {
        max(156, 2 * 44 + 12 + ceil(MeminaTextRole.selectedSegment.labelWidth(filter.title) * dateScale))
    }
    private let dateInset: CGFloat = 2
    private var railSideInset: CGFloat { typeSize.isAccessibilitySize ? 0 : 8 }
    private let railRadius = MeminaMobileCorners.control
    private let streakIconSize: CGFloat = 20
    private let streakIconGap: CGFloat = 3
    private let streakAvatarGap: CGFloat = 2

    var body: some View {
        let dockWidths = MeminaDockLayout.itemWidths(labelPointSize: dockLabelPointSize)
        let sideInset = MeminaDockLayout.fit(availableWidth: availableWidth, widths: dockWidths).sideInset
        let streak = streakDays
        let sideSlot = sideSlotWidth(streak: streak, inset: sideInset)
        let dateSpace = availableWidth - 2 * (sideInset + sideSlot)
        let tightDateRail = availableWidth > 0 && dateSpace < dateControlWidth + 16
        return Group {
            if typeSize.isAccessibilitySize || (availableWidth > 0 && dateSpace < dateControlWidth) {
                VStack(spacing: 4) {
                    HStack {
                        band.meminaHomeArrival(.icon, on: .mount)
                        Spacer(minLength: 8)
                        profileControls(streak: streak).meminaHomeArrival(.icon, order: 1, on: .mount)
                    }
                    dateRail().meminaHomeArrival(.label, order: 2, on: .mount)
                }
            } else {
                HStack(spacing: tightDateRail ? 0 : 8) {
                    band.frame(width: sideSlot, alignment: .leading)
                        .meminaHomeArrival(.icon, on: .mount)
                    dateRail().meminaHomeArrival(.label, order: 1, on: .mount)
                    profileControls(streak: streak).frame(width: sideSlot, alignment: .trailing)
                        .meminaHomeArrival(.icon, order: 2, on: .mount)
                }
            }
        }
        .foregroundStyle(T3LoginTheme.text)
        .padding(.horizontal, sideInset).padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background {
            if !floatsOverContent { T3LoginTheme.background }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-t3-header")
    }

    private var streakDays: Int? {
        #if DEBUG
        // Only sample days stand in for wear while the sensor is unverified.
        guard session.demoEnabled, !session.usesOwnLibrary else { return 0 }
        return session.people.achievementHistory.consecutiveBandDays(asOf: streakDate)
        #else
        nil
        #endif
    }

    private func sideSlotWidth(streak: Int?, inset: CGFloat) -> CGFloat {
        let baseSlot: CGFloat = bandVariant == .original ? 72 : 80
        guard let streak else { return baseSlot }
        let numberWidth = MeminaDockLayout.titleWidth(streak.formatted(), pointSize: streakPointSize)
        let profileWidth = 44 + streakAvatarGap + streakIconSize + streakIconGap + ceil(numberWidth) + 2
        // Keep both sides symmetric and leave the three date buttons their touch targets.
        let maximumSlot = max(baseSlot, (availableWidth - 2 * inset - 3 * 44) / 2)
        return min(maximumSlot, max(baseSlot, profileWidth))
    }

    private var band: some View {
        TimelineView(.animation(minimumInterval: 1, paused: scenePhase != .active || !isVisible)) { tick in
            let telemetry = session.deviceTelemetry(at: tick.date)
            Button(action: openDevice) {
                Group {
                    if bandVariant == .original {
                        VStack(spacing: 0) {
                            Image("MeminaHomeBandMark").renderingMode(.template).resizable().scaledToFit()
                                .frame(width: 28, height: 28)
                                .overlay(alignment: .topTrailing) {
                                    MeminaBandMicrophoneIndicator(state: telemetry.status.microphone)
                                        .offset(x: 5, y: -3)
                                }
                            HStack(spacing: 4) {
                                T3HomeBattery(percent: telemetry.status.validBatteryPercent)
                                if let percent = telemetry.status.validBatteryPercent {
                                    T3HomeBatteryPercentage(percent: percent, charging: telemetry.charging, role: .badge)
                                }
                            }
                            .foregroundStyle(telemetry.status.validBatteryPercent.map(batteryColor) ?? T3LoginTheme.muted)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    } else {
                        T3HomeBandVariantContent(variant: bandVariant, telemetry: telemetry,
                                                 batteryTone: telemetry.status.validBatteryPercent.map(batteryColor) ?? T3LoginTheme.muted)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(T3HomeControlStyle())
            .accessibilityLabel("Memina band")
            .accessibilityValue("\(telemetry.connectionTitle), \(telemetry.status.microphone.title), \(telemetry.recordingTitle), \(telemetry.status.validBatteryPercent.map { String(memina: "Battery \($0) percent") } ?? String(memina: "Battery unavailable"))\(telemetry.charging ? ", " + String(memina: "Charging") : "")")
            .accessibilityHint("Opens your device")
            .accessibilityIdentifier("talk-band-status")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bandFrameChanged?($0) }
        }
        .environment(\.bandIsVisible, isVisible && scenePhase == .active)
    }

    private func batteryColor(_ percent: Int) -> Color {
        if percent <= 20 { return T3LoginTheme.error }
        // T3 default CSS warning = amber-500, as captured by the source audit.
        if percent <= 30 { return Color(hex: 0xFE9A00) }
        return T3LoginTheme.success
    }

    private var profile: some View {
        Button(action: openProfile) {
            T3HomeAvatar(recipe: session.account.profile.avatar, photoData: session.account.profile.photoData,
                         size: dateControlHeight, radius: railRadius)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(T3HomeControlStyle())
        .accessibilityLabel("Your profile")
        .accessibilityIdentifier("memina-account")
    }

    private func profileControls(streak: Int?) -> some View {
        HStack(spacing: streakAvatarGap) {
            #if DEBUG
            if let streak {
                bandStreak(streak)
                    .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in streakDate = .now }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active { streakDate = .now }
                    }
            }
            #endif
            profile
        }
    }

    #if DEBUG
    private func bandStreak(_ days: Int) -> some View {
        let motion = appReduced || !isVisible || scenePhase != .active ? nil : T3LoginTheme.transition
        return HStack(spacing: streakIconGap) {
            Image(decorative: "MeminaBandStreakFlame")
                .renderingMode(days == 0 ? .template : .original)
                .resizable()
                .scaledToFit()
                .frame(width: streakIconSize, height: streakIconSize)
                .foregroundStyle(T3LoginTheme.muted)
            Text(days, format: .number)
                .meminaText(.selectedSegment)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(days == 0 ? T3LoginTheme.muted : T3LoginTheme.text)
                .contentTransition(motion == nil ? .identity : .numericText(value: Double(days)))
                .animation(motion, value: days)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(memina: "Band streak"))
        .accessibilityValue(Text(memina: "\(days) days"))
        .accessibilityIdentifier("header-band-streak")
    }
    #endif

    private func dateRail() -> some View {
        let accessible = typeSize.isAccessibilitySize
        let coordinateSpace = calendarSpace
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Button { move(-1) } label: {
                    T3LoginIcon(name: "chevron-left", size: 16)
                        .padding(.leading, 8)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                    .buttonStyle(dateSegmentStyle(edge: .leading))
                    .accessibilityLabel("Previous dates").accessibilityIdentifier("talk-date-previous")
                Button { calendarOpen.toggle() } label: {
                    T3HomeDateCaption(filter: filter)
                        .meminaText(.selectedSegment)
                        .monospacedDigit()
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                        .padding(.horizontal, accessible ? 8 : 2).frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(dateSegmentStyle())
                .accessibilityLabel("Choose dates, \(filter.title)")
                .accessibilityValue(calendarOpen ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("talk-date-picker")
                .onGeometryChange(for: CGRect.self) { proxy in
                    let frame = proxy.frame(in: .named(coordinateSpace))
                    let faceHeight = accessible ? frame.height - 2 * dateInset : dateControlHeight - 2 * dateInset
                    return frame.insetBy(dx: 0, dy: max(0, (frame.height - faceHeight) / 2))
                } action: { dateTriggerChanged($0) }
                Button { move(1) } label: {
                    T3LoginIcon(name: "chevron-right", size: 16)
                        .padding(.trailing, 8)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                    .buttonStyle(dateSegmentStyle(edge: .trailing))
                    .disabled((filter.range?.upperBound ?? .now) >= Calendar.current.startOfDay(for: .now))
                    .accessibilityLabel("Next dates").accessibilityIdentifier("talk-date-next")
            }
            .background {
                let shape = RoundedRectangle(cornerRadius: railRadius, style: .continuous)
                shape.fill(T3LoginTheme.input.opacity(0.4))
                    .background {
                        if floatsOverContent { shape.fill(T3LoginTheme.background) }
                    }
                    .frame(height: typeSize.isAccessibilitySize ? nil : dateControlHeight)
                    .padding(.horizontal, railSideInset)
            }
            .frame(maxWidth: typeSize.isAccessibilitySize ? max(244, dateControlWidth + 8) : dateControlWidth)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity)
    }

    private func dateSegmentStyle(edge: HorizontalEdge? = nil) -> T3HomeControlStyle {
        let radius = MeminaMobileCorners.innerRadius(outerRadius: railRadius, inset: dateInset)
        let verticalInset = typeSize.isAccessibilitySize ? dateInset : 0
        let endInset = railSideInset + dateInset
        return T3HomeControlStyle(selected: edge == nil, opensPopup: edge == nil, radius: radius,
                                  visualHeight: typeSize.isAccessibilitySize ? nil : dateControlHeight - 2 * dateInset,
                                  visualInsets: EdgeInsets(top: verticalInset, leading: edge == .leading ? endInset : 0,
                                                          bottom: verticalInset, trailing: edge == .trailing ? endInset : 0))
    }

    private func move(_ direction: Int) {
        withAnimation(appReduced ? nil : T3HomeMotion.transition) {
            calendarOpen = false
            filter.move(direction)
        }
    }
}

/// Resolve direction before changing the displayed label, including changes arriving from the calendar.
struct T3HomeDateCaption: View {
    private struct Value: Equatable {
        let title: String
        let range: ClosedRange<Date>?
    }
    private let value: Value
    @State private var displayed: Value
    @State private var backwards = false
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bandIsVisible) private var isVisible
    private var reduced: Bool { appReduced }

    init(filter: MeminaTalkDateFilter) {
        self.init(title: filter.title, range: filter.range)
    }

    init(title: String, range: ClosedRange<Date>?) {
        let value = Value(title: title, range: range)
        self.value = value
        _displayed = State(initialValue: value)
    }

    var body: some View {
        ZStack {
            Text(displayed.title)
                .id(displayed.title)
                .transition(reduced ? .identity : .push(from: backwards ? .top : .bottom))
        }
        .frame(maxWidth: .infinity)
        .clipped()
        .onChange(of: value) { old, new in
            backwards = (new.range?.lowerBound ?? .distantFuture) < (old.range?.lowerBound ?? .distantFuture)
            withAnimation(reduced || scenePhase != .active || !isVisible ? nil : T3LoginTheme.transition) {
                displayed = new
            }
        }
    }
}

/// T3 ghost / segmented states, with native 44 pt touch regions and interruptible 150 ms feedback.
struct T3HomeControlStyle: ButtonStyle {
    var selected = false
    var opensPopup = false
    var radius: CGFloat? = nil
    var panelShape: MeminaSquircle? = nil
    var visualHeight: CGFloat? = nil
    var visualInsets = EdgeInsets()
    var hoverFeedback = true
    var scalesOnPress = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var hovered = false

    static var disclosure: Self {
        Self(hoverFeedback: false, scalesOnPress: false)
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = panelShape ?? MeminaSquircle(cornerRadius: radius ?? MeminaMobileCorners.control)
        let pressOpacity = configuration.isPressed && !scalesOnPress ? 0.8 : 1.0
        return configuration.label
            .background {
                shape
                    .fill(selected ? T3LoginTheme.input.opacity(0.72) : (configuration.isPressed || hovered) && hoverFeedback ? T3LoginTheme.control : .clear)
                    .frame(height: visualHeight)
                    .padding(visualInsets)
            }
            .overlay {
                if focused {
                    shape.strokeBorder(T3LoginTheme.primary, lineWidth: 2)
                        .frame(height: visualHeight).padding(visualInsets)
                }
            }
            .opacity(enabled ? pressOpacity : 0.64)
            .scaleEffect(configuration.isPressed && scalesOnPress && !opensPopup && !appReduced ? MeminaMotion.pressScale : 1)
            .onHover { hovered = $0 }
            .animation(appReduced ? nil : MeminaMotion.press, value: configuration.isPressed)
            .animation(appReduced ? nil : T3LoginTheme.transition, value: hovered)
    }
}

private struct T3HomeBattery: View {
    let percent: Int?
    var body: some View {
        T3LoginIcon(name: "battery", size: 16)
            .overlay(alignment: .leading) {
                if let percent, percent > 0 {
                    // Continuous fill is data geometry inside the unchanged Lucide battery outline.
                    Rectangle().frame(width: 8 * CGFloat(percent) / 100, height: 4)
                        .offset(x: 3)
                }
            }
            .opacity(percent == nil ? 0.64 : 1)
    }
}

/// The shared avatar within the exact bounds of a T3 profile control.
struct T3HomeAvatar: View {
    let recipe: AvatarRecipe
    let photoData: Data?
    var size: CGFloat = 36
    var radius: CGFloat = 8
    var body: some View {
        PersonAvatar(recipe: recipe, photoData: photoData, size: size, cornerRadius: radius)
    }
}

/// Existing T3 200 ms surface duration and standard curve; no new spring or overshoot.
enum T3HomeMotion {
    static let transition = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.2)
}
