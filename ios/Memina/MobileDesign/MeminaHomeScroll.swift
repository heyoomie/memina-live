import SwiftUI

extension View {
    func meminaScrollHeaderFade(height: CGFloat) -> some View {
        mask(alignment: .top) {
            // Fade scrolling rows before they cross fixed header controls.
            VStack(spacing: 0) {
                Color.clear.frame(height: max(0, height - 10))
                LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom)
                    .frame(height: 14)
                Color.white
            }
        }
    }
}

/// Keeps the demo refresh beneath Home's fixed header, inside the scroll content mask.
struct MeminaHomeScroll<Content: View>: View {
    let headerHeight: CGFloat
    let refreshEnabled: Bool
    @ViewBuilder let content: Content

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.meminaPieceReduceMotion) private var appReduced
    @State private var pullStep = 0
    @State private var refreshStarted: Date?

    private let revealDistance: CGFloat = 16
    private let triggerDistance: CGFloat = 56
    private let step: CGFloat = 4
    private let loadingSpace: CGFloat = 36
    private var isRefreshing: Bool { refreshStarted != nil }
    private var canRefresh: Bool { refreshEnabled && scenePhase == .active }
    private var reducedMotion: Bool { appReduced }

    var body: some View {
        ScrollView {
            content
                .padding(.top, headerHeight + (isRefreshing ? loadingSpace : 0))
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(refreshEnabled ? .always : .automatic)
        .onScrollGeometryChange(for: Int.self) { geometry in
            guard canRefresh, !isRefreshing else { return 0 }
            return Int(min(triggerDistance, Self.pullDistance(geometry)) / step)
        } action: { _, distance in
            pullStep = distance
        }
        .onScrollPhaseChange { previous, phase, context in
            guard previous == .interacting, phase != .interacting else { return }
            if max(CGFloat(pullStep) * step, Self.pullDistance(context.geometry)) >= triggerDistance {
                beginRefresh()
            }
        }
        .overlay(alignment: .top) {
            if let refreshStarted {
                indicator(started: refreshStarted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Loading"))
                    .accessibilityIdentifier("home-refresh-loading")
                    .transition(.opacity)
            } else if canRefresh, CGFloat(pullStep) * step > revealDistance {
                let progress = (CGFloat(pullStep) * step - revealDistance) / (triggerDistance - revealDistance)
                icon(turn: reducedMotion ? 0 : 270 * (Double(progress) - 1))
                    .opacity(progress)
                    .accessibilityHidden(true)
            }
        }
        .task(id: refreshStarted) {
            guard let started = refreshStarted else { return }
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            guard refreshStarted == started else { return }
            withAnimation(reducedMotion ? nil : MeminaMotion.refreshEnd) { refreshStarted = nil }
        }
        .onChange(of: canRefresh) { _, enabled in if !enabled { reset() } }
        .onDisappear(perform: reset)
        .accessibilityActions {
            if canRefresh && !isRefreshing { Button("Refresh", action: beginRefresh) }
        }
        .accessibilityIdentifier("home-dashboard-scroll")
    }

    private func indicator(started: Date) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducedMotion)) { tick in
            let cycle = tick.date.timeIntervalSince(started).truncatingRemainder(dividingBy: 0.9) / 0.9
            icon(turn: reducedMotion ? 0 : cycle * 360)
        }
    }

    private func icon(turn: Double) -> some View {
        Circle()
            .trim(from: 0, to: 0.8)
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .foregroundStyle(T3LoginTheme.muted)
            .frame(width: 16.5, height: 16.5)
            .rotationEffect(.degrees(turn))
            .frame(height: loadingSpace)
            // Balance the visible header controls against the inset at the top of the greeting.
            .padding(.top, headerHeight + 2)
            .allowsHitTesting(false)
    }

    private static func pullDistance(_ geometry: ScrollGeometry) -> CGFloat {
        max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
    }

    private func beginRefresh() {
        guard canRefresh, !isRefreshing else { return }
        pullStep = 0
        withAnimation(reducedMotion ? nil : MeminaMotion.refresh) { refreshStarted = .now }
    }

    private func reset() {
        pullStep = 0
        refreshStarted = nil
    }
}
