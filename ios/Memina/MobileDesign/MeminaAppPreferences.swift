import Foundation
import Observation
import UIKit

/// User preferences are separate from account identity and library storage.
@MainActor @Observable
final class MeminaAppPreferences {
    static let shared: MeminaAppPreferences = {
        // Canvases, previews and tests never read or change the person's own preferences.
        MeminaAppPreferences(defaults: MeminaLaunchOptions.current.isIsolated ? nil : .standard)
    }()

    var reduceAnimations: Bool {
        didSet { defaults?.set(reduceAnimations, forKey: "memina.preferences.reduceAnimations") }
    }
    var keepScreenAwake: Bool {
        didSet { defaults?.set(keepScreenAwake, forKey: "memina.preferences.keepScreenAwake") }
    }
    /// Talks are recorded by the band's microphone over Bluetooth. The Simulator has no Bluetooth, so it starts with the iPhone microphone.
    var recordsWithBand: Bool {
        didSet { defaults?.set(recordsWithBand, forKey: "memina.preferences.recordsWithBand") }
    }
    /// When the day summary arrives, in minutes after midnight.
    var summaryMinutes: Int {
        didSet { defaults?.set(summaryMinutes, forKey: "memina.preferences.summaryMinutes") }
    }
    var audioRetention: MeminaAudioRetention {
        didSet { defaults?.set(audioRetention.rawValue, forKey: "memina.preferences.audioRetentionDays") }
    }
    var reviewSections: MeminaReviewSections {
        didSet { defaults?.set(reviewSections.rawValue, forKey: "memina.preferences.reviewSections") }
    }

    static var bandIsDefaultSource: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        reduceAnimations = defaults?.bool(forKey: "memina.preferences.reduceAnimations") ?? false
        keepScreenAwake = defaults?.bool(forKey: "memina.preferences.keepScreenAwake") ?? false
        recordsWithBand = defaults?.object(forKey: "memina.preferences.recordsWithBand") as? Bool ?? Self.bandIsDefaultSource
        audioRetention = MeminaAudioRetention(rawValue: defaults?.integer(forKey: "memina.preferences.audioRetentionDays") ?? 0) ?? .forever
        let saved = MeminaReviewSections(rawValue: defaults?.integer(forKey: "memina.preferences.reviewSections") ?? 0)
        reviewSections = saved.hasContent ? saved.intersection(.all) : .all
        summaryMinutes = defaults?.object(forKey: "memina.preferences.summaryMinutes") as? Int ?? MeminaClock.summary
    }
}

/// A stopped player cannot release another player's display hold.
@MainActor final class MeminaPlaybackDisplay {
    static let shared = MeminaPlaybackDisplay()
    private var owners = Set<UUID>()
    func update(_ id: UUID, active: Bool) {
        if active { owners.insert(id) } else { owners.remove(id) }
        UIApplication.shared.isIdleTimerDisabled = !owners.isEmpty
    }
}
