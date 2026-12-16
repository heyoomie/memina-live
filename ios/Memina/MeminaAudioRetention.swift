import SwiftUI

nonisolated enum MeminaAudioRetention: Int, CaseIterable {
    case forever = 0, week = 7, month = 30, quarter = 90

    var title: LocalizedStringResource {
        switch self {
        case .forever: "Forever"
        case .week: "7 days"
        case .month: "30 days"
        case .quarter: "90 days"
        }
    }

    func expiredFiles(in talks: [ProfileTalk], protecting pending: Set<String>, now: Date) -> Set<String> {
        guard self != .forever else { return [] }
        let cutoff = now.addingTimeInterval(-Double(rawValue) * 86_400)
        var protected = Set(pending.map { $0.lowercased() })
        var candidates = Set<String>()
        for talk in talks {
            guard let filename = talk.audioFilename else { continue }
            guard talk.duration.isFinite, talk.duration >= 0,
                  talk.startedAt.addingTimeInterval(talk.duration) <= cutoff,
                  !talk.transcript.isEmpty, !talk.isTranscriptExcerpt,
                  !["queued", "running", "processing", "pending"].contains(talk.summaryStatus ?? ""),
                  !["queued", "running", "processing", "pending"].contains(talk.analysisStatus ?? "") else {
                protected.insert(filename.lowercased())
                continue
            }
            candidates.insert(filename)
        }
        return candidates.filter { !protected.contains($0.lowercased()) }
    }

    static func remove(_ filename: String, from directory: URL) -> Bool {
        // Only UUID-based names created by AudioService and BandArchiveStore.
        let name = filename.hasPrefix("band-") ? String(filename.dropFirst(5)) : filename
        guard name.hasSuffix(".wav") || name.hasSuffix(".m4a"),
              UUID(uuidString: String(name.dropLast(4))) != nil else { return false }
        let url = directory.appending(path: filename, directoryHint: .notDirectory)
        do {
            let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { return false }
            try FileManager.default.removeItem(at: url)
            return true
        } catch let error as CocoaError {
            return error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile
        } catch { return false }
    }
}

struct MeminaAudioExpiry: ViewModifier {
    let session: AppSession
    @Environment(\.scenePhase) private var scene

    func body(content: Content) -> some View {
        let policy = MeminaAppPreferences.shared.audioRetention
        let enabled = scene == .active && !MeminaLaunchOptions.current.isIsolated && session.usesOwnLibrary
        content.task(id: enabled ? policy : .forever) {
            guard enabled, policy != .forever else { return }
            while !Task.isCancelled {
                let capture = session.developer.capture
                if capture.journalProblem == nil, !capture.isBusy, !capture.isRefreshing,
                   capture.audio.state == .idle, !capture.player.isPlaying {
                    session.developer.store.expireAudio(policy, in: AudioService.recordingsDirectory,
                        protecting: Set(capture.recordings.map(\.filename)), now: .now)
                }
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
    }
}
