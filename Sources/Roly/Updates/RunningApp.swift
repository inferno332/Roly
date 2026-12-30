// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

/// Asks an open app to quit and opens it again. Never forces it.
@MainActor
enum RunningApp {
    /// Those of `apps` that are open.
    static func find(_ apps: [URL]) -> [(url: URL, process: NSRunningApplication)] {
        guard !apps.isEmpty else { return [] }
        let running = NSWorkspace.shared.runningApplications
        return apps.flatMap { url in
            running.filter { InstalledApp.isSame(running: $0.bundleURL?.standardizedFileURL.path ?? "", as: url.standardizedFileURL.path) }.map { (url, $0) }
        }
    }

    /// False when the app is still open after the wait, for example because
    /// it asked about unsaved work.
    static func quit(_ app: NSRunningApplication) async -> Bool {
        await AppQuit.quit([app.processIdentifier], interval: .milliseconds(200),
                           terminate: { _ in app.terminate() }, isOpen: { _ in !app.isTerminated }).isEmpty
    }

    static func reopen(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
