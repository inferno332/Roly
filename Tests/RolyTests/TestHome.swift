// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import Roly
@testable import RolyCore

/// A throwaway home folder with its own history and settings, so no test touches the real ones.
@MainActor
final class TestHome {
    let root: URL
    let home: URL
    let apps: URL
    let support: URL
    let history: HistoryStore
    let skipList: ProtectedPaths

    private init(gate: OperationGate) throws {
        // The full path, as files are listed: `/var` is a link to `/private/var`.
        let temporary = try #require(PathGuard.canonical(URL.temporaryDirectory.path))
        root = URL(filePath: temporary).appending(path: "RolyTests-\(UUID().uuidString)")
        (home, apps, support) = (root.appending(path: "home"), root.appending(path: "Applications"), root.appending(path: "support"))
        for folder in [home, apps, support] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let pathGuard = PathGuard(home: home.path, applicationFolders: [apps.path], temporaryFolders: [])
        let skipList = ProtectedPaths(store: JSONStore(name: "protected.json", folder: support), home: home.path)
        self.skipList = skipList
        history = HistoryStore(folder: support, startup: StartupManager(folders: [], launchctl: { _ in Data() }), gate: gate, home: home.path) {
            Trasher(pathGuard: pathGuard, protected: skipList.load())
        }
    }

    /// Runs the test, then removes the folder and what the test itself put in the Trash.
    /// The pages use the shared gate, where other tests run their operations at the same time.
    static func run(gate: OperationGate = .shared, _ test: (TestHome) async throws -> Void) async throws {
        let home = try TestHome(gate: gate)
        defer {
            for item in home.history.batches.flatMap(\.items) { try? FileManager.default.removeItem(at: item.trashed) }
            try? FileManager.default.removeItem(at: home.root)
        }
        try await test(home)
    }

    @discardableResult
    func file(_ path: String, _ text: String = "first") throws -> URL {
        let url = home.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Installs an app, or puts another one in its place.
    func install(_ name: String, id: String, version: String = "1") throws {
        let contents = apps.appending(path: name + ".app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleVersion": version]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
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

/// Waits for work that a model starts by itself.
@MainActor
func wait(until isDone: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    let end = ContinuousClock.now + .seconds(60)
    while !isDone() {
        guard ContinuousClock.now < end else {
            Issue.record("Timed out", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}
