// Adapted from Swift Pieces, copyright 2026 Saivion Hayes
// Source commit 15e4a68ce09a58f7c93a8043f88fca9ea224af75
// MIT + Commons Clause: ../Licenses/SwiftPieces.txt
// memina adaptation: Ice controls, semantic feedback, Sora and Tabler
// swiftpieces:
// title: Streaming Reply
// description: The AI reply surface. A small header carries the assistant mark and a live phase label, text arrives token by token with a per-word fade and a color block cursor, inline code sits on butter blocks, user prompts are solid color blocks, and a long press lifts the message to reveal copy and regenerate.
// category: ai
// minIOSVersion: "17.0"
// version: "2.0.0"
// pro: streaming-markdown
// tags: [chat, streaming, markdown, ai, text-renderer, blocks]

import SwiftUI
import UIKit

/// A chat message that streams. Assistant replies sit on the ground under a mark and phase label; user messages are a solid color block.
/// - Parameters:
///   - text: The message body. Append to it as tokens arrive; new characters fade in at a bounded, continuous cadence. Inline markdown is rendered.
///   - role: `.assistant` (leading, header and open text) or `.user` (trailing, solid block).
///   - phase: `.thinking` shows dots, `.streaming` shows the cursor, `.done` settles, `.error` shows the message and a retry.
///   - tint: Block color for user messages and the streaming cursor. `nil` uses `style.userBlock` and `style.cursor`.
///   - fadeDuration: Seconds each new character takes to fade in.
///   - style: Colors, the assistant name and whether the header shows. Defaults to the house palette.
///   - onAction: Called with `.copy` or `.regenerate` from the long-press actions or the error retry.
struct MeminaStreamingReply: View {
    @Environment(\.meminaPieceReduceMotion) private var reduceMotion
    @Binding private var text: String
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 36
    @State private var reveal = MeminaReplyReveal()
    @State private var rendered = Text(verbatim: "")
    @State private var attributed = AttributedString("")
    @State private var start = Date()
    @State private var fadeGeneration = 0
    @State private var fading = false
    @State private var lifted = false
    @State private var liftCount = 0
    @State private var actionCount = 0
    @State private var copied = false
    @State private var dismissTask: Task<Void, Never>?

    private let role: Role
    private let phase: Phase
    private let tint: Color?
    private let fadeDuration: Double
    private let style: Style
    private let onAction: (Action) -> Void

    enum Role: Sendable { case user, assistant }
    enum Phase: Equatable, Sendable { case thinking, streaming, done, error(String) }
    enum Action: Sendable { case copy, regenerate }

    init(text: Binding<String>, role: Role = .assistant, phase: Phase = .done, tint: Color? = nil, fadeDuration: Double = 0.22, style: Style = .standard, onAction: @escaping (Action) -> Void = { _ in }) {
        _text = text
        self.role = role
        self.phase = phase
        self.tint = tint
        self.fadeDuration = max(0.01, fadeDuration)
        self.style = style
        self.onAction = onAction
    }

    private var isUser: Bool { role == .user }
    private var errorMessage: String? { if case .error(let m) = phase { m } else { nil } }
    private var liftSpring: Animation { reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.25) }
    private var userBlock: Color { tint ?? style.userBlock }
    private var cursorColor: Color { tint ?? style.cursor }
    private var textColor: Color { isUser ? style.ink : style.text }

    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 10) {
            surface
                .scaleEffect(lifted ? 1.02 : 1, anchor: isUser ? .bottomTrailing : .bottomLeading)
                .shadow(color: .black.opacity(lifted ? 0.18 : 0), radius: lifted ? 22 : 0, y: lifted ? 10 : 0)
                .onLongPressGesture(minimumDuration: 0.35) { lifted = true; liftCount += 1 }
                .onTapGesture { if lifted { lifted = false } }
            if lifted { actions.transition(.scale(scale: 0.9, anchor: isUser ? .topTrailing : .topLeading).combined(with: .opacity)) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .animation(liftSpring, value: lifted)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: liftCount)
        .sensoryFeedback(.success, trigger: actionCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isUser ? String(memina: "You") : style.assistantName): \(text)")
        .accessibilityValue(phaseLabel)
        .accessibilityAction(named: "Copy") { perform(.copy) }
        .accessibilityAction(named: "Regenerate") { perform(.regenerate) }
        .onDisappear { dismissTask?.cancel() }
        .onAppear { prepare(text, animated: false) }
        .onChange(of: text) { _, new in prepare(new, animated: !reduceMotion && !isUser) }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { prepare(text, animated: false) }
        }
        .task(id: fadeGeneration) {
            let delay = max(0, (reveal.births.last ?? -1_000) + fadeDuration - Date().timeIntervalSince(start))
            do {
                try await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                fading = false
            } catch {}
        }
        .task(id: actionCount) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    // MARK: Surface

    @ViewBuilder
    private var surface: some View {
        if isUser {
            streamedText
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(userBlock, in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22, style: .continuous))
                .padding(.leading, 48)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if style.showsHeader { header }
                if phase == .thinking { MeminaThinkingDots(size: 7, spacing: 6, reduceMotion: reduceMotion, colors: style.dots) }
                if !text.isEmpty { streamedText }
                if let errorMessage { errorRow(errorMessage) }
            }
            .animation(.easeOut(duration: 0.25), value: phase)
            .padding(.vertical, 4)
            .padding(.trailing, 24)
            .background {
                // Lifted replies gain a card so the actions have something to hang from.
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(style.surface)
                    .padding(-12)
                    .opacity(lifted ? 1 : 0)
            }
        }
    }

    /// Mark, name and a live phase label.
    private var header: some View {
        HStack(spacing: 8) {
            MeminaAssistantOrb(size: avatarSize, palette: .ice, style: .particles,
                               reduceMotionOverride: reduceMotion || (phase != .thinking && phase != .streaming))
                .background(MeminaPieceTheme.surface, in: Circle())

            Text(style.assistantName)
                .meminaText(.label)
                .foregroundStyle(style.text)
            if !phaseLabel.isEmpty {
                Text(phaseLabel.uppercased())
                    .meminaText(.counter)
                    .tracking(0.8)
                    .foregroundStyle(style.muted)
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
        }
        .accessibilityHidden(true)
    }

    private var phaseLabel: String {
        switch phase {
        case .thinking: String(memina: "Thinking")
        case .streaming: String(memina: "Writing")
        case .done: ""
        case .error: String(memina: "Stopped")
        }
    }

    @ViewBuilder
    private var streamedText: some View {
        let showsCursor = phase == .streaming && !isUser
        // Text/Markdown are prepared on input changes, never rebuilt every frame.
        let content = showsCursor ? Text("\(rendered)\(cursor.customAttribute(CursorMark()))") : rendered
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !(fading || showsCursor) || reduceMotion || scenePhase != .active)) { context in
            let now = context.date.timeIntervalSince(start)
            content.textRenderer(TokenFade(now: now, births: reveal.births, fade: fadeDuration,
                cursorOpacity: reduceMotion ? 1 : 0.7 + 0.3 * sin(now * 3)))
        }
        .font(isUser ? MeminaPieceFont.body.weight(.medium) : MeminaPieceFont.body)
        .lineSpacing(3)
        .foregroundStyle(textColor)
        .tint(textColor)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A capsule the height of the body font's cap height, drawn inline so it flows with the text.
    private var cursor: Text {
        let font = MeminaPieceFont.ui(16, style: .body)
        let size = CGSize(width: font.capHeight * 0.6, height: font.capHeight * 1.1)
        let image = UIGraphicsImageRenderer(size: CGSize(width: size.width + 4, height: size.height)).image { _ in
            UIBezierPath(roundedRect: CGRect(x: 4, y: 0, width: size.width, height: size.height), cornerRadius: size.width / 2).fill()
        }
        return Text(Image(uiImage: image.withRenderingMode(.alwaysTemplate))).foregroundStyle(cursorColor)
    }

    private var actions: some View {
        HStack(spacing: 2) {
            actionButton(copied ? String(memina: "Copied") : String(memina: "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc", action: .copy)
            if !isUser { actionButton(String(memina: "Regenerate"), systemImage: "arrow.clockwise", action: .regenerate) }
        }
        .padding(4)
        .background(style.actionFill, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .padding(.top, 4)
    }

    private func actionButton(_ title: String, systemImage: String, action: Action) -> some View {
        Button { perform(action) } label: {
            MeminaPieceLabel(title, icon: systemImage)
                .meminaText(.button)
                .foregroundStyle(style.actionInk)
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(ActionPress(reduceMotion: reduceMotion))
    }

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .meminaText(.secondary)
                .foregroundStyle(MeminaPieceTheme.error)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button { perform(.regenerate) } label: {
                MeminaPieceLabel(String(memina: "Retry"), icon: "arrow.clockwise")
                    .meminaText(.button)
                    .foregroundStyle(style.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(style.signal, in: Capsule())
            }
            .buttonStyle(ActionPress(reduceMotion: reduceMotion))
        }
        .transition(.opacity)
    }

    private func perform(_ action: Action) {
        if action == .copy {
            UIPasteboard.general.string = text
            copied = true
        } else {
            lifted = false
        }
        actionCount += 1
        onAction(action)
        if action == .copy {
            dismissTask?.cancel()
            dismissTask = Task {
                try? await Task.sleep(for: .seconds(0.9))
                guard !Task.isCancelled else { return }
                lifted = false
            }
        }
    }

    // MARK: Tokens

    private func prepare(_ source: String, animated: Bool) {
        attributed = Self.parse(source, style: style)
        let now = Date().timeIntervalSince(start)
        reveal.update(String(attributed.characters), at: now, animated: animated)
        rendered = attributed.characters.indices.enumerated().reduce(Text(verbatim: "")) { result, item in
            let next = attributed.characters.index(after: item.element)
            let glyph = Text(AttributedString(attributed[item.element..<next])).customAttribute(TokenIndex(index: item.offset))
            return Text("\(result)\(glyph)")
        }
        fading = animated && !reveal.births.isEmpty
        fadeGeneration += 1
    }

    private static func parse(_ text: String, style: Style) -> AttributedString {
        var result = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        // Inline code uses a neutral surface, separate from chart colors.
        for run in result.runs where run.inlinePresentationIntent?.contains(.code) == true {
            result[run.range].backgroundColor = style.code
            result[run.range].foregroundColor = style.text
        }
        return result
    }

}

extension MeminaStreamingReply {
    /// Look of a `MeminaStreamingReply`. Start from `.standard` and change what you need.
    struct Style: Sendable {
        /// Block behind user messages, unless `tint` is passed.
        var userBlock: Color = MeminaPieceTheme.ice
        /// The streaming cursor, unless `tint` is passed.
        var cursor: Color = MeminaPieceTheme.ice
        /// Block behind inline `code`.
        var code: Color = MeminaPieceTheme.control
        /// The three thinking dots, in order.
        var dots: [Color] = [MeminaPieceTheme.ice]
        /// Retry button uses the primary action color.
        var signal: Color = MeminaPieceTheme.ice
        /// Dark ink used on every block.
        var ink: Color = MDSTheme.adaptive(\.onAccent)
        /// Assistant text and name.
        var text: Color = MDSTheme.adaptive(\.text)
        /// Phase label and secondary copy.
        var muted: Color = MDSTheme.adaptive(\.secondary)
        /// Card behind a lifted assistant reply.
        var surface: Color = MDSTheme.adaptive(\.surface)
        /// The floating Copy and Regenerate capsule.
        var actionFill: Color = MDSTheme.adaptive(\.text)
        var actionInk: Color = MDSTheme.adaptive(\.page)
        /// Name shown in the header and read by VoiceOver.
        var assistantName: String = "Memina"
        /// Show the mark, name and phase label above assistant replies.
        var showsHeader: Bool = true

        init() {}

        /// The house palette: Ice prompts/cursor, neutral code, high-contrast actions.
        static let standard = Style()
    }
}

@available(iOS 18, *)
private struct TokenIndex: TextAttribute { let index: Int }

@available(iOS 18, *)
private struct CursorMark: TextAttribute {}

/// Opacity-only character reveal keeps the baseline and completed text still.
@available(iOS 18, *)
private struct TokenFade: TextRenderer {
    var now: Double
    var births: [Double]
    var fade: Double
    var cursorOpacity: Double

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                var opacity = 1.0
                if let token = run[TokenIndex.self], births.indices.contains(token.index) {
                    let progress = min(max((now - births[token.index]) / fade, 0), 1)
                    opacity = progress * progress * (3 - 2 * progress)
                }
                if run[CursorMark.self] != nil {
                    opacity = now >= (births.last ?? -1_000) ? cursorOpacity : 0
                }
                var local = context
                local.opacity = opacity
                local.draw(run)
            }
        }
    }
}

private struct ActionPress: ButtonStyle {
    let reduceMotion: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}
