// SPDX-License-Identifier: GPL-3.0-or-later
import CoreServices
import Foundation

/// Asks macOS for the installed app with a bundle ID.
enum AppLookup {
    /// The bundle IDs an app may have when something of it is called `name`: the name itself, then its beginnings,
    /// as the helper of `com.acme.app` is often `com.acme.app.helper`. Shared folders start with `group.` or the team.
    static func possibleIDs(in name: String) -> [String] {
        let name = name.replacing(/^(group|[A-Z0-9]{10})\./, with: "")
        let parts = name.split(separator: ".")
        return parts.count < 3 ? [name] : (3...parts.count).reversed().map { parts.prefix($0).joined(separator: ".") }
    }

    /// Nil as well when only a copy in the Trash is left.
    static func url(of id: String) -> URL? {
        let copies = LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL] ?? []
        return copies.first { !$0.pathComponents.contains(".Trash") }
    }
}
