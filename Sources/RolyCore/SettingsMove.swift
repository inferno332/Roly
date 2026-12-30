// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// macOS keeps settings under the bundle ID. Released copies use a placeholder ID, so when Roly gets its own,
/// the settings are copied over once. What Roly saves in Application Support does not depend on the ID.
public enum SettingsMove {
    public static let placeholder = "dev.local.roly"
    private static let doneKey = "copiedOldSettings"

    /// The bundle IDs a copy of Roly can have, seen from the one with `id`. A copy made for a test knows only its own.
    public static func ownIDs(_ id: String) -> Set<String> { id.hasPrefix("dev.local.") ? [id] : [id, placeholder] }

    /// Call before anything reads a setting.
    public static func runIfNeeded(id: String? = Bundle.main.bundleIdentifier, from old: String = placeholder, to defaults: UserDefaults = .standard) {
        // Copies made for a test start with settings of their own.
        guard let id, !id.hasPrefix("dev.local."), !defaults.bool(forKey: doneKey) else { return }
        // Values for the whole Mac also show up in `defaults`, such as the language. They do not count as set here.
        let shared = defaults.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]
        for (key, value) in defaults.persistentDomain(forName: old) ?? [:] {
            let current = defaults.object(forKey: key) as? NSObject
            if current == nil || current == shared[key] as? NSObject { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }
}
