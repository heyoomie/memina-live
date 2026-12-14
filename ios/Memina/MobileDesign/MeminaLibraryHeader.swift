import SwiftUI
import UIKit

/// One session owns the date window; each root owns only its calendar presentation.
struct MeminaLibraryHeaderModifier: ViewModifier {
    @Environment(AppSession.self) private var session
    @Environment(\.bandIsVisible) private var isVisible
    @Environment(\.bandDockHeight) private var dockHeight
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var calendarOpen = false
    @State private var dateTrigger = CGRect.zero
    @Namespace private var calendarSpace
    @State private var deviceOpen = false
    @State private var profileOpen = false
    @State private var dayReveal = true
    /// Counts real date filter changes; mounting a tab never dims the page.
    @State private var revealRequest = 0
    @State private var observedDay = Calendar.current.startOfDay(for: .now)
    @State private var retainedDockHeight: CGFloat = 0
    var store: PeopleStore? = nil
    var fillsRootBackground = true
    @State private var headerHeight: CGFloat = 0

    func body(content: Content) -> some View {
        @Bindable var session = session
        content.opacity(dayReveal ? 1 : 0.65)
            .offset(y: dayReveal || reduceMotion ? 0 : 4)
            .accessibilityHidden(calendarOpen)
            // Reserve the header's actual height on the first layout pass of either tab.
            .safeAreaInset(edge: .top, spacing: 0) {
                header
                    .environment(\.bandIsVisible, isVisible && !deviceOpen && !profileOpen)
                    .allowsHitTesting(isVisible).accessibilityHidden(!isVisible)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    .zIndex(1)
            }
            .clipped()
            .background {
                if fillsRootBackground { MeminaT3.background.ignoresSafeArea() }
            }
            .overlay(alignment: .top) {
                T3CalendarPopover(isOpen: calendarOpen && isVisible, trigger: dateTrigger, space: calendarSpace,
                                  headerHeight: headerHeight, bottomInset: retainedDockHeight,
                                  horizontalInset: 24, close: closeCalendar) { panel }
            }
            .coordinateSpace(.named(calendarSpace))
            .onChange(of: session.libraryDateFilter.range) { _, _ in
                if isVisible { revealRequest += 1 }
            }
            .task(id: revealRequest) {
                guard revealRequest > 0 else { return }
                dayReveal = false
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: reduceMotion ? 0.16 : 0.26)) { dayReveal = true }
            }
            // A Today window follows the calendar day at midnight and after the app resumes,
            // whichever root is showing.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                followToday()
            }
            .onChange(of: scenePhase) { _, phase in if phase == .active { followToday() } }
            .toolbar(.hidden, for: .navigationBar)
            .background(BandNavigationGestures().frame(width: 0, height: 0))
            .navigationDestination(isPresented: $deviceOpen) { MeminaDeviceView() }
            .navigationDestination(isPresented: $profileOpen) {
                AccountView(store: session.account, people: store ?? session.people)
            }
            .transformPreference(BandDockHiddenPreference.self) { hidden in
                hidden = hidden || deviceOpen || profileOpen
            }
            .onChange(of: dockHeight, initial: true) { _, height in
                if height > 0 { retainedDockHeight = height }
            }
            .onChange(of: isVisible) { _, visible in if !visible { calendarOpen = false } }
    }

    @ViewBuilder private var header: some View {
        @Bindable var session = session
        T3HomeHeader(bandVariant: .integrated, filter: $session.libraryDateFilter, calendarOpen: $calendarOpen,
                     openDevice: { calendarOpen = false; deviceOpen = true },
                     openProfile: { calendarOpen = false; profileOpen = true },
                     calendarSpace: calendarSpace, dateTriggerChanged: { dateTrigger = $0 })
    }

    @ViewBuilder private var panel: some View {
        @Bindable var session = session
        let starts = (store ?? session.people).profileTalks.map(\.startedAt)
        let calendar = Calendar.current
        let days = Set(starts.map { calendar.startOfDay(for: $0) })
        T3HomeCalendar(filter: $session.libraryDateFilter, firstDate: starts.min(), talkDays: days, close: closeCalendar)
    }
    private func followToday() {
        let day = Calendar.current.startOfDay(for: .now)
        session.libraryDateFilter.followToday(from: observedDay, to: day)
        observedDay = day
    }
    private func closeCalendar() {
        calendarOpen = false
    }
}

extension View {
    func meminaLibraryHeader(store: PeopleStore? = nil, fillsRootBackground: Bool = true) -> some View {
        modifier(MeminaLibraryHeaderModifier(store: store, fillsRootBackground: fillsRootBackground))
    }
}
