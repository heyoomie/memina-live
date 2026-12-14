import SwiftUI

/// The full reading view uses the same sections and scrubber as the Home transcript.
struct MeminaTalkTranscriptPage: View {
    struct Actions {
        let seek: (Double) -> Void
        let scrubbing: (Bool) -> Void
        let play: () -> Void
        let jumpToPassage: (ProfileTranscriptLine) -> Void
        let correct: (MeminaTalkParticipantSelection, CGRect) -> Void
        let copied: () -> Void
    }

    let content: MeminaTalkDetailContent
    let player: AudioPlayerService
    let live: MeminaTalkLiveModel
    let waveform: MeminaTalkWaveform?
    let sourceLine: UUID?
    let sourceRevision: Int
    let followRevision: Int
    let actions: Actions
    @State private var page = MeminaPageWindow(size: 10)
    @State private var openSections = Set<UUID>()
    @State private var playbackSection: UUID?
    @State private var following = true
    @State private var nextScroll: ScrollTarget?
    @Environment(\.meminaPieceReduceMotion) private var appReduced

    private struct ScrollTarget: Equatable {
        let section: UUID
        let line: UUID
        let atSection: Bool
        let animated: Bool
    }

    private var motion: Animation? { appReduced ? nil : T3LoginTheme.transition }

    var body: some View {
        VStack(spacing: 0) {
            if player.duration > 0 {
                MeminaTranscriptAudioBar(player: player, peaks: waveform?.peaks ?? [],
                    markers: content.sections.map { $0.lines[0].offset },
                    play: actions.play, seek: actions.seek, scrubbing: actions.scrubbing)
                    .padding(.horizontal, 16).padding(.bottom, 4)
            }
            reader
        }
        .background { MeminaTalkPlaybackClock(player: player, timeline: content.timeline, live: live) }
    }

    private var reader: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if player.duration <= 0 {
                        if let error = player.errorMessage {
                            MeminaErrorMessage(title: error).padding(.bottom, 12)
                        } else if content.talk.audioFilename != nil {
                            MeminaProgressMessage(title: String(memina: "Loading audio")).padding(.bottom, 12)
                        } else if !content.sections.isEmpty {
                            MeminaEmptyCard(title: Text(memina: "Audio unavailable")).padding(.bottom, 12)
                        }
                    }
                    if content.sections.isEmpty {
                        MeminaEmptyCard(title: Text(memina: "No transcript yet"))
                    }
                    ForEach(content.sections.prefix(page.limit)) { section in
                        sectionRow(section).id(section.id)
                    }
                    MeminaPageFooter(page: page, total: content.sections.count, identifier: "transcript-load-more", t3: true)
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 20)
            }
            .accessibilityIdentifier("talk-transcript-scroll")
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    following = false
                    nextScroll = nil
                }
            }
            .task(id: sourceRevision) {
                if let sourceLine {
                    move(to: sourceLine, playback: false)
                } else if openSections.isEmpty, let first = content.sections.first {
                    openSections = [first.id]
                }
            }
            .onChange(of: content.sections.map(\.id)) { _, ids in
                openSections.formIntersection(ids)
                if let sourceLine {
                    move(to: sourceLine, playback: false)
                } else if openSections.isEmpty, let first = ids.first {
                    openSections = [first]
                }
            }
            .onChange(of: live.state.anchor) { _, anchor in
                if following && player.isPlaying { move(to: anchor, playback: true) }
            }
            .onChange(of: player.isPlaying) { _, playing in
                if playing {
                    following = true
                    move(to: content.timeline.liveState(at: player.currentTime).anchor, playback: true)
                }
            }
            .onChange(of: followRevision) { _, _ in
                following = true
                move(to: content.timeline.liveState(at: player.currentTime).anchor, playback: true)
            }
            .task(id: nextScroll) {
                guard let target = nextScroll else { return }
                // Scroll the parent into the lazy window before asking for its text row.
                await Task.yield()
                guard !Task.isCancelled else { return }
                if target.atSection || !target.animated {
                    withAnimation(target.animated ? motion : nil) { scroll.scrollTo(target.section, anchor: .top) }
                }
                if !target.atSection {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(target.animated ? motion : nil) { scroll.scrollTo(PassageID(line: target.line)) }
                }
                nextScroll = nil
            }
        }
    }

    private struct PassageID: Hashable { let line: UUID }

    private func sectionRow(_ section: MeminaConversationSection) -> some View {
        let open = openSections.contains(section.id)
        let first = section.lines[0]
        return VStack(alignment: .leading, spacing: 0) {
            MeminaTranscriptSectionHeader(section: section,
                title: section.title ?? section.shortExcerpt ?? content.voice(for: first)?.name
                    ?? String(memina: "Unknown speaker"), open: open) {
                withAnimation(motion) {
                    if open { openSections.remove(section.id) } else { openSections.insert(section.id) }
                }
            }
            if open {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(section.lines) { line in
                        MeminaTranscriptMessage(
                            line: line, voice: content.voice(for: line), showsIdentity: true,
                            playing: player.duration > 0 && live.state.active.contains(line.id),
                            referenced: sourceLine == line.id,
                            onSeek: { actions.jumpToPassage(line) },
                            onCorrectSpeaker: content.correctionSelection(for: line).map { selection in
                                { actions.correct(selection, $0) }
                            }, onCopied: actions.copied, grouped: true
                        )
                        .id(PassageID(line: line.id))
                    }
                }
                .padding(.leading, 22).padding(.bottom, 14)
                .transition(.opacity)
            }
            Rectangle().fill(T3LoginTheme.border).frame(height: 1).accessibilityHidden(true)
        }
    }

    private func move(to line: UUID?, playback: Bool) {
        guard let line, let index = content.sectionIndex(containing: line) else { return }
        let section = content.sections[index].id
        let changedSection = playbackSection != section || !openSections.contains(section)
        page.reveal(index: index)
        if playback {
            if changedSection {
                withAnimation(motion) { openSections = [section] }
                playbackSection = section
            }
        } else {
            openSections.insert(section)
        }
        nextScroll = ScrollTarget(section: section, line: line, atSection: playback && changedSection,
                                  animated: playback)
    }
}

/// A small clock reader publishes only changes to the highlighted passage.
struct MeminaTalkPlaybackClock: View {
    let player: AudioPlayerService
    let timeline: MeminaTalkTimeline
    let live: MeminaTalkLiveModel
    var time: (Double) -> Void = { _ in }

    var body: some View {
        let now = player.progress * player.duration
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: now, initial: true) { _, value in
                live.update(timeline.liveState(at: value))
                time(value)
            }
            .onChange(of: timeline.signature) { _, _ in live.update(timeline.liveState(at: now)) }
            .accessibilityHidden(true)
    }
}
