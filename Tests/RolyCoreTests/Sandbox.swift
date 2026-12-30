// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
@testable import RolyCore

/// A throwaway home folder, so tests never touch the real one.
final class Sandbox {
    let root: URL
    let home: URL
    let apps: URL
    let pathGuard: PathGuard

    init() throws {
        root = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)").resolvingSymlinksInPath()
        home = root.appending(path: "home")
        apps = root.appending(path: "Applications")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        pathGuard = PathGuard(home: home.path, applicationFolders: [apps.path], temporaryFolders: [])
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func file(_ path: String, bytes: Int = 10) throws -> URL {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
        return url
    }
}

/// Settings files of the tests, in one temporary folder that goes when the tests end. macOS writes such a file later than
/// it is asked to, also after its settings were removed, and makes the folder again for that. So all are written first.
enum TestSettings {
    private static let folder: URL = {
        let folder = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        atexit {
            for file in TestSettings.files.withLock({ $0 }) { CFPreferencesAppSynchronize(file as CFString) }
            try? FileManager.default.removeItem(at: TestSettings.folder)
        }
        return folder
    }()

    /// A new name for `UserDefaults(suiteName:)`. A plain name would leave a file in the real Preferences folder after each run.
    static func file() -> String {
        let file = folder.appending(path: UUID().uuidString).path
        files.withLock { $0.append(file) }
        return file
    }

    private static let files = OSAllocatedUnfairLock(initialState: [String]())
}

extension UserDefaults {
    /// Empty settings that belong to no app.
    static func throwaway() -> UserDefaults { UserDefaults(suiteName: TestSettings.file())! }
}
