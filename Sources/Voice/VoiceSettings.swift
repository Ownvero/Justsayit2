import Foundation
import Speech

enum VoiceProfile: String, CaseIterable {
    case fast = "Fast", balanced = "Balanced", accurate = "Accurate", custom = "Custom"

    var help: String {
        switch self {
        case .fast: return "Request faster results and stop after 0.9 seconds of silence."
        case .balanced: return "Show partial text as you speak and stop after 1.4 seconds of silence."
        case .accurate: return "Show final phrases only and allow two seconds for pauses between thoughts."
        case .custom: return "Choose how quickly words appear and how long to wait for a pause."
        }
    }
}

/// Snapshot once per turn, so editing the Models pane cannot change a live capture.
struct VoiceSettings {
    let localeCode: String
    let profile: VoiceProfile
    let endpoint: Double
    let reporting: Set<SpeechTranscriber.ReportingOption>

    init(profile: VoiceProfile? = nil, defaults: UserDefaults = .standard, localeCode: String? = nil) {
        self.localeCode = localeCode ?? defaults.string(forKey: "voice.locale") ?? "en-GB"
        self.profile = profile ?? VoiceProfile(rawValue: defaults.string(forKey: "voice.profile") ?? "") ?? .balanced
        switch self.profile {
        case .fast:
            endpoint = 0.9
            reporting = [.volatileResults, .fastResults]
        case .balanced:
            endpoint = 1.4
            reporting = [.volatileResults]
        case .accurate:
            endpoint = 2.0
            reporting = []
        case .custom:
            let pause = defaults.object(forKey: "voice.pause") as? Double ?? 1.4
            endpoint = min(5, max(0.6, pause))
            var flags: Set<SpeechTranscriber.ReportingOption> = []
            if defaults.object(forKey: "voice.preview") as? Bool ?? true { flags.insert(.volatileResults) }
            if defaults.bool(forKey: "voice.quick") { flags.insert(.fastResults) }
            reporting = flags
        }
    }
}
