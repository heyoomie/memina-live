import SwiftUI
import Observation

/// Bounded presentation of the local store, not a claim of server/database cursor pagination.
/// Views request another window explicitly. A reset or disappearance invalidates an in-flight append.
@Observable final class MeminaPageWindow {
    private(set) var limit: Int
    private(set) var endOffset = 0
    private(set) var isLoading = false
    /// The rows the latest Load more brought in, so they can settle out of glyphs as they arrive.
    private(set) var arrival: (range: Range<Int>, at: Date)?
    private var generation = 0
    let size: Int
    init(size: Int = 20) { self.size = max(1, size); limit = max(1, size) }
    func reset() { generation += 1; isLoading = false; limit = size; endOffset = 0; arrival = nil }
    func cancel() { generation += 1; isLoading = false }
    func reveal(index: Int) { limit = max(limit, ((max(0, index) / size) + 1) * size) }
    func focus(index: Int, total: Int, newestFirst: Bool) {
        guard index >= 0, index < total else { return }
        if !newestFirst { reveal(index: index); return }
        let end = max(0, total - endOffset)
        guard index < max(0, end - limit) || index >= end else { return }
        reset()
        // Jump to a bounded window around an old target instead of mounting all newer history.
        endOffset = max(0, total - min(total, index + size))
    }
    func load(total: Int) async {
        guard !isLoading, limit < total else { return }
        isLoading = true
        let token = generation
        defer { if generation == token { isLoading = false } }
        // Give the view a chance to present the loading state without simulating network latency.
        await Task.yield()
        guard !Task.isCancelled, generation == token else { return }
        let previous = limit
        limit = min(total, limit + size)
        arrival = (previous..<limit, .now)
        isLoading = false
        AccessibilityNotification.Announcement(String(memina: "Loaded \(limit - previous) more")).post()
    }
}

struct MeminaPageFooter: View {
    @Bindable var page: MeminaPageWindow
    let total: Int
    var identifier = "load-more"
    var onAppend: (() -> Void)? = nil
    var t3 = true
    var actionTitle = Text("Load more")
    var actionAlignment: Alignment = .center
    @State private var request = 0
    @State private var handledRequest = 0
    var body: some View {
        Group {
            if page.isLoading { MeminaPageLoading(t3: t3) }
            else if page.limit < total {
                MeminaPageAction(title: actionTitle, t3: t3, alignment: actionAlignment) { request += 1 }
                    .accessibilityIdentifier(identifier)
                    .accessibilityValue("\(min(page.limit, total)) of \(total)")
                    .accessibilityHint("Show the next \(min(page.size, total - page.limit)) items")
            }
        }
        .task(id: request) {
            if request > handledRequest {
                // Lazy rows can reappear after scrolling; consume each tap exactly once.
                handledRequest = request
                await page.load(total: total)
                await Task.yield()
                if !Task.isCancelled { onAppend?() }
            }
        }
        .onDisappear { page.cancel() }
    }
}

/// Shared window for independent list sections. Parent filters can pass a reset key via .id(filter).
struct MeminaPagedRows<Data: RandomAccessCollection, ID: Hashable, Row: View>: View {
    let data: Data
    let id: KeyPath<Data.Element, ID>
    let row: (Data.Element) -> Row
    let newestFirst: Bool
    let resetsOnFirstChange: Bool
    let identifier: String
    let onPrepend: ((ID) -> Void)?
    let focusedID: ID?
    let onFocusReady: ((ID?) -> Void)?
    let onLatest: (() -> Void)?
    let t3: Bool
    @State private var page: MeminaPageWindow

    init(_ data: Data, id: KeyPath<Data.Element, ID>, pageSize: Int = 20, newestFirst: Bool = false, resetsOnFirstChange: Bool = true,
         identifier: String = "load-more", onPrepend: ((ID) -> Void)? = nil, focusedID: ID? = nil,
         onFocusReady: ((ID?) -> Void)? = nil, onLatest: (() -> Void)? = nil, t3: Bool = true,
         @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.data = data; self.id = id; self.row = row
        self.newestFirst = newestFirst; self.resetsOnFirstChange = resetsOnFirstChange; self.identifier = identifier; self.onPrepend = onPrepend
        self.focusedID = focusedID; self.onFocusReady = onFocusReady; self.onLatest = onLatest; self.t3 = t3
        _page = State(initialValue: MeminaPageWindow(size: pageSize))
    }
    var body: some View {
        Group {
            let available = data.prefix(max(0, data.count - page.endOffset))
            if newestFirst {
                let anchor = available.suffix(page.limit).first.map { $0[keyPath: id] }
                MeminaPageFooter(page: page, total: available.count, identifier: identifier, onAppend: {
                    if let anchor { onPrepend?(anchor) }
                }, t3: t3)
            }
            let shown = Array(newestFirst ? available.suffix(page.limit) : available.prefix(page.limit))
            let arrived = arrivals(shown)
            ForEach(shown, id: id) { element in
                row(element).meminaGlyphArrival(arrived[element[keyPath: id]])
            }
            if !newestFirst { MeminaPageFooter(page: page, total: data.count, identifier: identifier, t3: t3) }
            if page.endOffset > 0, let onLatest {
                MeminaPageAction(title: Text("Back to latest"), t3: t3, action: onLatest)
                    .accessibilityIdentifier(identifier + "-latest")
            }
        }
        .task(id: focusedID) {
            guard let onFocusReady else { return }
            if let focusedID, let index = data.firstIndex(where: { $0[keyPath: id] == focusedID }) {
                page.focus(index: data.distance(from: data.startIndex, to: index), total: data.count, newestFirst: newestFirst)
            } else { page.reset() }
            await Task.yield()
            if !Task.isCancelled { onFocusReady(focusedID) }
        }
        .onChange(of: data.first.map { $0[keyPath: id] }) { _, _ in if !newestFirst && resetsOnFirstChange { page.reset() } }
        .onChange(of: data.count) { old, new in if new < old { page.reset() } }
    }

    /// Order of each row a Load more has just brought in. Newest first, they arrive at the top.
    private func arrivals(_ shown: [Data.Element]) -> [ID: Int] {
        guard let arrival = page.arrival, Date.now.timeIntervalSince(arrival.at) < 1.2 else { return [:] }
        let count = min(shown.count, arrival.range.count)
        let rows = newestFirst ? shown.prefix(count) : shown.suffix(count)
        return Dictionary(rows.enumerated().map { ($1[keyPath: id], $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension MeminaPagedRows where Data.Element: Identifiable, ID == Data.Element.ID {
    init(_ data: Data, pageSize: Int = 20, newestFirst: Bool = false, resetsOnFirstChange: Bool = true, identifier: String = "load-more", onPrepend: ((ID) -> Void)? = nil,
         focusedID: ID? = nil, onFocusReady: ((ID?) -> Void)? = nil, onLatest: (() -> Void)? = nil,
         @ViewBuilder row: @escaping (Data.Element) -> Row) {
        self.init(data, id: \.id, pageSize: pageSize, newestFirst: newestFirst, resetsOnFirstChange: resetsOnFirstChange, identifier: identifier, onPrepend: onPrepend,
                  focusedID: focusedID, onFocusReady: onFocusReady, onLatest: onLatest, row: row)
    }
}

/// The Load more state: an MDS skeleton row and the MDS loader, both still under Reduce Motion.
struct MeminaPageLoading: View {
    var t3 = true
    @Environment(\.t3ChatControls) private var t3Controls
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Environment(\.mdsMotion) private var motion
    var body: some View {
        if t3 || t3Controls {
            HStack(spacing: 8) {
                T3LoginIcon(name: "loader-circle", size: 18)
                Text("Loading more").meminaText(.caption)
            }
            .foregroundStyle(T3LoginTheme.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityElement(children: .ignore).accessibilityLabel("Loading more")
        } else {
            VStack(spacing: 12) {
                MDSSkeleton().padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MeminaPieceTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                HStack(spacing: 8) {
                    MDSLoader(size: 18, label: String(memina: "Loading more")).foregroundStyle(MeminaPieceTheme.ice)
                    Text("Loading more").font(MeminaPieceFont.caption).foregroundStyle(MeminaPieceTheme.muted)
                }.frame(minHeight: 28)
            }
            .environment(\.mdsMotion, MDSMotion(reduced: reduceMotion || motion.reduced, slow: motion.slow))
            .accessibilityElement(children: .ignore).accessibilityLabel("Loading more")
        }
    }
}

private struct MeminaPageAction: View {
    let title: Text
    var t3 = true
    var alignment: Alignment = .center
    let action: () -> Void
    @Environment(\.t3ChatControls) private var t3Controls
    var body: some View {
        if t3 || t3Controls {
            Button(action: action) {
                title.meminaText(.button)
                    .foregroundStyle(MeminaT3.link)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: alignment).contentShape(.rect)
            }.buttonStyle(T3HomeControlStyle())
        } else {
            Button(action: action) {
                title.meminaText(.button)
                    .foregroundStyle(MeminaPieceTheme.ice)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: alignment).contentShape(.rect)
            }.buttonStyle(MeminaSoftPressStyle())
        }
    }
}
