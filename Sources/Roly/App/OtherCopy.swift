// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

/// Two copies at once would write over each other's history, and what one of them moved could not be put back any more.
@MainActor
enum OtherCopy {
    /// Tells a copy that Roly has just installed that the one before it is about to quit.
    static let takesOver = "--takes-over"

    static var running: NSRunningApplication? {
        SettingsMove.ownIDs(Bundle.main.bundleIdentifier ?? "").lazy
            .flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
            .first { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    /// Call before anything saved is read. Shows the copy that is open already and quits this one.
    static func quitIfOpen() {
        guard !CommandLine.arguments.contains(takesOver), let other = running, !startedLater(other.processIdentifier) else { return }
        // It may be about to quit, such as when Roly is opened again right away.
        for _ in 0..<20 {
            guard isOpen(other) else { return }
            usleep(100_000)
        }
        if let place = other.bundleURL {
            if place.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL {
                let alert = NSAlert()
                alert.messageText = String(localized: "Roly is already open")
                alert.informativeText = String(localized: "Another copy is running from \(place.path). To use this one, quit that copy first.")
                NSApplication.shared.activate()
                alert.runModal()
                // The user did as the text says.
                guard isOpen(other) else { return }
            }
            // Also opens its window again.
            NSWorkspace.shared.open(place)
        }
        exit(0)
    }

    private static func isOpen(_ app: NSRunningApplication) -> Bool { kill(app.processIdentifier, 0) == 0 }

    /// Of two that start together, as at login, only the later one quits.
    private static func startedLater(_ other: pid_t) -> Bool {
        func start(_ pid: pid_t) -> (UInt64, UInt64, pid_t)? {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? (info.pbi_start_tvsec, info.pbi_start_tvusec, pid) : nil
        }
        guard let its = start(other), let own = start(getpid()) else { return false }
        return its > own
    }
}
