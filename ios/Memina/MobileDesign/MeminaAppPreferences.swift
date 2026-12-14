import Foundation
import Observation
import UIKit

/// User preferences are separate from account identity and library storage.
@MainActor @Observable
final class MeminaAppPreferences {
    static let shared: MeminaAppPreferences = {
        MeminaAppPreferences(defaults: .standard)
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
    var summaryMinutes: Int {
        didSet { defaults?.set(summaryMinutes, forKey: "memina.preferences.summaryMinutes") }
    }
    var summaryStyle: MeminaSummaryStyle {
        didSet { defaults?.set(summaryStyle.rawValue, forKey: "memina.preferences.summaryStyle") }
    }
    var summaryTone: MeminaSummaryTone {
        didSet { defaults?.set(summaryTone.rawValue, forKey: "memina.preferences.summaryTone") }
    }
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        reduceAnimations = defaults?.bool(forKey: "memina.preferences.reduceAnimations") ?? false
        keepScreenAwake = defaults?.bool(forKey: "memina.preferences.keepScreenAwake") ?? false
        recordsWithBand = defaults?.object(forKey: "memina.preferences.recordsWithBand") as? Bool ?? false
        summaryMinutes = defaults?.object(forKey: "memina.preferences.summaryMinutes") as? Int ?? MeminaClock.summary
        summaryStyle = defaults?.string(forKey: "memina.preferences.summaryStyle").flatMap(MeminaSummaryStyle.init(rawValue:)) ?? .short
        summaryTone = defaults?.string(forKey: "memina.preferences.summaryTone").flatMap(MeminaSummaryTone.init(rawValue:)) ?? .friendly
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
