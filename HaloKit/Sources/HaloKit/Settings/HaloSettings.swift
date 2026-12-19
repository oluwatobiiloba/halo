import Foundation
import HaloShared

/// The main mode: what the logo does when no alert or overlay is showing.
public enum BaseMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case steady, breathe, battery, mic, music, agents, load

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .steady: "Steady"
        case .breathe: "Breathe"
        case .battery: "Battery"
        case .mic: "Mic"
        case .music: "Music"
        case .agents: "Agents"
        case .load: "Load"
        }
    }

    public var symbol: String {
        switch self {
        case .steady: "sun.max"
        case .breathe: "wind"
        case .battery: "battery.75percent"
        case .mic: "mic"
        case .music: "music.note"
        case .agents: "sparkles"
        case .load: "cpu"
        }
    }

    public var summary: String {
        switch self {
        case .steady: "Stays on at your brightness."
        case .breathe: "Fades slowly in and out."
        case .battery: "Dims as the battery runs down."
        case .mic: "Reacts to sound in the room. Nothing is recorded."
        case .music: "Follows the beat of what your Mac plays and flashes on the drop. Nothing is recorded."
        case .agents: "Glows while Claude Code or Codex works and blinks when it needs you."
        case .load: "Glows brighter as your Mac works harder."
        }
    }
}

/// Everything the user can set. Stored as JSON in UserDefaults; keys missing from an older
/// version fall back to their defaults.
public struct HaloSettings: Codable, Equatable, Sendable {
    public var mode: BaseMode = .steady
    public var level = 0.6
    public var matchScreen = false
    public var isOff = false
    public var hotkeyEnabled = true
    public var allowFullBrightness = false

    public var breathePeriod = 5.0
    public var musicIntensity = 0.6
    public var musicClassic = false

    public var keepGlowingWhenClosed = false
    public var sleepLight = false

    public var callsEnabled = false
    public var notificationsEnabled = false
    public var notificationRules = NotificationRule.defaults
    public var meetingsEnabled = false
    public var onAirEnabled = false
    public var onAirLevel = 0.85
    public var chargingLight = false
    public var lowBatteryAlert = true
    public var commandAlerts = true
    public var commandSuccessPattern = Pattern.success.name
    public var commandFailurePattern = Pattern.failure.name

    public var focusMinutes = 25.0
    public var breakMinutes = 5.0

    public var customPatterns: [Pattern] = []

    public init() {}

    /// A built-in or custom pattern by name.
    public func pattern(named name: String) -> Pattern? {
        customPatterns.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } ?? Pattern.builtIn(named: name)
    }

    public var allPatterns: [Pattern] { Pattern.builtIns + customPatterns }

    // MARK: Storage

    static let storageKey = "settings.v1"

    public static func load(from defaults: UserDefaults = .standard) -> HaloSettings {
        guard let saved = defaults.data(forKey: storageKey) else { return HaloSettings() }
        return decodeMergingDefaults(saved) ?? HaloSettings()
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    /// Decodes saved JSON on top of the defaults, so new settings get default values and a
    /// single bad value doesn't reset everything.
    static func decodeMergingDefaults(_ data: Data) -> HaloSettings? {
        guard let savedObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaultData = try? JSONEncoder().encode(HaloSettings()),
              var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any] else { return nil }
        let decoder = JSONDecoder()
        for (key, value) in savedObject where merged[key] != nil {
            var candidate = merged
            candidate[key] = value
            if let d = try? JSONSerialization.data(withJSONObject: candidate), (try? decoder.decode(HaloSettings.self, from: d)) != nil {
                merged = candidate
            }
        }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
        return try? decoder.decode(HaloSettings.self, from: mergedData)
    }
}
