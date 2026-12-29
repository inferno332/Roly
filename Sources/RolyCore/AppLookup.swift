// SPDX-License-Identifier: GPL-3.0-or-later
import CoreServices
import Foundation

/// Asks macOS for the installed app with a bundle ID.
enum AppLookup {
    /// Nil as well when only a copy in the Trash is left.
    static func url(of id: String) -> URL? {
        let copies = LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL] ?? []
        return copies.first { !$0.pathComponents.contains(".Trash") }
    }
}
