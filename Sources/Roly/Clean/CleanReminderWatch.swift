// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

/// Looks once a week for something to clean while the setting is on. One look takes about three seconds, in the background.
@MainActor
final class CleanReminderWatch {
    static let enabledKey = "remindsToClean"
    private static let lastLookKey = "cleanLastLook"
    private var task: Task<Void, Never>?

    /// Also called after a scan, because who has just looked needs no reminder.
    static func saveLook() { UserDefaults.standard.set(Date.now, forKey: lastLookKey) }

    func applySetting() {
        let isOn = UserDefaults.standard.bool(forKey: Self.enabledKey)
        guard isOn != (task != nil) else { return }
        task?.cancel()
        task = isOn ? Task { [weak self] in
            // Login is busy enough without this.
            try? await Task.sleep(for: .seconds(60))
            while !Task.isCancelled {
                await self?.look()
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(300))
            }
        } : nil
    }

    private func look() async {
        let last = UserDefaults.standard.object(forKey: Self.lastLookKey) as? Date
        guard CleanReminder.isDue(lastLook: last), !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        let apps = OpenApps.running()
        let size = await Task.detached(priority: .background) { await CleanReminder().size(whileOpen: apps) }.value
        guard !Task.isCancelled else { return }
        Self.saveLook()
        guard let size else { return }
        Notifier.shared.post(.cleanReminder, title: String(localized: "\(bytes(size)) is safe to clean"),
                             body: String(localized: "Caches and logs that apps make again. Nothing moves until you choose it."))
    }
}
