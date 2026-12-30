// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

extension AppsModel {
    func running(_ app: InstalledApp) -> [NSRunningApplication] {
        // The app in the folder can be a link to the one that runs.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID), real = running.isEmpty ? nil : PathGuard.canonical(app.url.path)
        return running.filter { !$0.isTerminated && ($0.bundleURL?.path == real || InstalledApp.isSame(running: $0.bundleURL?.path ?? "", as: app.url.path)) }
    }

    /// Asks the open apps among `apps` to quit and waits up to 10 seconds.
    /// Returns those still open. Roly never quits itself.
    func quit(_ apps: [InstalledApp]) async -> [InstalledApp] {
        let byID = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let open = await AppQuit.quit(
            apps.map(\.id),
            terminate: { id in byID[id].map { running($0).filter { $0 != .current }.forEach { $0.terminate() } } },
            isOpen: { id in byID[id].map { !running($0).isEmpty } ?? false })
        checkRunning()
        return open.compactMap { byID[$0] }
    }
}
