import AppIntents
import HaloKit
import HaloShared

/// Shortcuts actions. Use them from Focus filters, personal automations (time of day, arriving
/// home) or anything that can run a Shortcut, such as Home Assistant.

struct FlashLogoIntent: AppIntent {
    static let title: LocalizedStringResource = "Flash Logo"
    static let description = IntentDescription("Plays a light pattern on the Apple logo.")

    @Parameter(title: "Pattern", default: "Notification")
    var pattern: String

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.handle(.flash(pattern: pattern))
        return .result()
    }
}

struct SetLogoBrightnessIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Logo Brightness"
    static let description = IntentDescription("Sets how bright the Apple logo glows.")

    @Parameter(title: "Brightness", default: 60, inclusiveRange: (0, 100))
    var percent: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.handle(.level(Double(percent) / 100))
        return .result()
    }
}

enum LogoModeEntity: String, AppEnum {
    case steady, breathe, battery, mic, music, agents, load

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Logo Mode"
    static let caseDisplayRepresentations: [LogoModeEntity: DisplayRepresentation] = [
        .steady: "Steady", .breathe: "Breathe", .battery: "Battery", .mic: "Mic",
        .music: "Music", .agents: "Agents", .load: "Load",
    ]
}

struct SetLogoModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Logo Mode"
    static let description = IntentDescription("Chooses what the Apple logo does.")

    @Parameter(title: "Mode", default: .steady)
    var mode: LogoModeEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.handle(.mode(mode.rawValue))
        return .result()
    }
}

enum LogoPowerEntity: String, AppEnum {
    case on, off, toggle
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Logo Power"
    static let caseDisplayRepresentations: [LogoPowerEntity: DisplayRepresentation] = [.on: "On", .off: "Off", .toggle: "Toggle"]
}

struct SetLogoPowerIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn Logo On or Off"
    static let description = IntentDescription("Turns the Apple logo light on or off. Off stays off after Halo quits.")

    @Parameter(title: "Light", default: .toggle)
    var power: LogoPowerEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let value: HaloRequest.Power = switch power { case .on: .on; case .off: .off; case .toggle: .toggle }
        AppModel.shared.handle(.power(value))
        return .result()
    }
}

struct BlinkMorseIntent: AppIntent {
    static let title: LocalizedStringResource = "Blink Morse Code"
    static let description = IntentDescription("Blinks text in Morse code on the Apple logo.")

    @Parameter(title: "Text")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.handle(.morse(text))
        return .result()
    }
}

struct HaloShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetLogoPowerIntent(), phrases: ["Toggle the logo light with \(.applicationName)"],
                    shortTitle: "Logo On or Off", systemImageName: "light.max")
        AppShortcut(intent: FlashLogoIntent(), phrases: ["Flash the logo with \(.applicationName)"],
                    shortTitle: "Flash Logo", systemImageName: "light.beacon.max")
    }
}
