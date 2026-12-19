import Foundation

/// Halo's first builds used a different bundle identifier. On the first launch under the current
/// one, copy the old preferences across: the settings, and the saved copy of Apple's logo curves
/// that Halo restores on quit.
enum LegacyDefaults {
    static let previousIdentifiers = ["io.github.halo-logo.Halo"]

    static func migrate(_ defaults: UserDefaults = .standard) {
        guard let current = Bundle.main.bundleIdentifier,
              defaults.persistentDomain(forName: current)?.isEmpty ?? true else { return }
        for old in previousIdentifiers where old != current {
            if let values = defaults.persistentDomain(forName: old), !values.isEmpty {
                defaults.setPersistentDomain(values, forName: current)
                return
            }
        }
    }
}
