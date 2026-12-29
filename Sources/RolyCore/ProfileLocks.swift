// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Chromium and Electron apps leave a link named `SingletonLock` in their data folder. It ends in the
/// process ID of the app that uses the folder, whatever the folder is called.
public enum ProfileLocks {
    public struct Lock: Equatable, Sendable {
        public let process: pid_t
        let made: Date

        /// An app that crashed leaves its lock behind, and after a restart another app can have its process ID.
        /// That app was launched after the lock was made.
        public func isHeld(byLaunchOf launched: Date?) -> Bool { launched.map { $0 <= made } ?? true }
    }

    /// The lock of each folder that has one, named from Application Support: `ZaloData` or `Google/Chrome`.
    public static func holders(
        in support: URL = .homeDirectory.appending(path: "Library/Application Support")
    ) -> [String: Lock] {
        func names(_ folder: String) -> [String] {
            (try? FileManager.default.contentsOfDirectory(atPath: support.path + "/" + folder)) ?? []
        }
        func lock(_ folder: String) -> Lock? {
            let link = support.path + "/" + folder + "/SingletonLock"
            guard let process = (try? FileManager.default.destinationOfSymbolicLink(atPath: link))?.split(separator: "-").last.flatMap({ pid_t($0) }),
                  let made = (try? FileManager.default.attributesOfItem(atPath: link))?[.creationDate] as? Date else { return nil }
            return Lock(process: process, made: made)
        }
        // Browsers of one maker share a folder.
        let folders = names("") + ["Google", "BraveSoftware"].flatMap { maker in names(maker).map { maker + "/" + $0 } }
        return folders.reduce(into: [:]) { $0[$1] = lock($1) }
    }
}
