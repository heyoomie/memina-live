import Foundation
import Observation

/// Saved under the original v1 key. Earlier builds also stored an authored introduction
/// (step, intent, example edits); those fields are ignored when decoding, so only
/// completion carries over.
nonisolated struct MeminaOnboardingSnapshot: Codable, Equatable {
    var version = 1
    var completed = false
}

@MainActor @Observable
final class MeminaOnboardingModel {
    private(set) var snapshot: MeminaOnboardingSnapshot
    private(set) var presented: Bool
    @ObservationIgnored private let defaults: UserDefaults
    nonisolated static let storageKey = "memina.onboarding.v1"

    init(defaults: UserDefaults = .standard, enabled: Bool = true, force: Bool = false, reset: Bool = false) {
        self.defaults = defaults
        if reset { defaults.removeObject(forKey: Self.storageKey) }
        let saved = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(MeminaOnboardingSnapshot.self, from: $0) }
        var initial: MeminaOnboardingSnapshot
        if let saved, saved.version == 1 { initial = saved }
        else { initial = MeminaOnboardingSnapshot() }
        if force, initial.completed { initial = MeminaOnboardingSnapshot() }
        snapshot = initial
        presented = enabled && !initial.completed
    }

    func finish() {
        snapshot.completed = true
        presented = false
        persist()
    }

    #if DEBUG
    /// Reopens the entry presentation without clearing completed progress or local data.
    func startForDevelopment() {
        presented = true
    }

    /// Preview exit only: neither account state nor saved onboarding progress changes.
    func continueForDevelopment(enabled: Bool) {
        guard enabled else { return }
        presented = false
    }
    #endif

    private func persist() {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}

nonisolated enum MeminaOnboardingLaunch {
    static var setupLanguage: Bool {
        #if DEBUG
        developer && MeminaLaunchOptions.current.contains(.onboardingSetup)
            && MeminaLaunchOptions.current.value(after: .onboardingSetup) != "day"
        #else
        false
        #endif
    }

    static var consent: Bool {
        #if DEBUG
        developer && MeminaLaunchOptions.current.contains(.onboardingConsent)
        #else
        false
        #endif
    }

    static var profile: Bool {
        #if DEBUG
        // The former day launch opens the profile, where the summary settings now live.
        developer && (MeminaLaunchOptions.current.contains(.onboardingProfile)
            || MeminaLaunchOptions.current.value(after: .onboardingSetup) == "day")
        #else
        false
        #endif
    }

    #if DEBUG
    static var quiet: Bool { MeminaLaunchOptions.current.contains(.onboardingQuiet) }
    static var developer: Bool { MeminaLaunchOptions.current.contains(.onboardingDeveloper) }
    static var still: Bool { MeminaLaunchOptions.current.contains(.onboardingStill) }
    static var testing: Bool { MeminaLaunchOptions.current.contains(.onboardingTesting) }
    static var forced: Bool { MeminaLaunchOptions.current.contains(.onboarding) }
    static var reset: Bool { MeminaLaunchOptions.current.contains(.onboardingReset) }
    #else
    static let quiet = false
    static let developer = false
    static let still = false
    static let testing = false
    static let forced = false
    static let reset = false
    #endif
}
