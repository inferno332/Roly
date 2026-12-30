// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import RolyCore

/// Offers to copy Roly to the Applications folder when it runs right from a download.
@MainActor
enum InstallOffer {
    private static let declinedKey = "declinedInstall"

    /// True when Roly quits, because the installed copy takes over. The welcome sheet has not been shown by then, so that one shows it.
    static func ask() async -> Bool {
        let install = SelfInstall()
        guard !UserDefaults.standard.bool(forKey: declinedKey), OtherCopy.running == nil, install.isUseful else { return false }
        let alert = NSAlert()
        alert.messageText = String(localized: "Copy Roly to the Applications folder?")
        alert.informativeText = String(localized: "Roly was opened right from a download, and macOS does not let it update itself there. The download stays where it is.")
        alert.addButton(withTitle: String(localized: "Copy and Reopen"))
        alert.addButton(withTitle: String(localized: "Not Now")).keyEquivalent = "\u{1b}"
        alert.showsSuppressionButton = true
        NSApp.activate()
        let answer = alert.runModal()
        guard answer == .alertFirstButtonReturn else {
            if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: declinedKey) }
            return false
        }
        do {
            let app = try await Task.detached { try install.install() }.value
            let start = NSWorkspace.OpenConfiguration()
            start.createsNewApplicationInstance = true
            start.arguments = [OtherCopy.takesOver]
            do { _ = try await NSWorkspace.shared.openApplication(at: app, configuration: start) } catch {
                tell(String(localized: "Roly was copied, but did not open"),
                     error.localizedDescription + " " + String(localized: "Open Roly from the Applications folder."))
                return false
            }
            NSApp.terminate(nil)
            return true
        } catch {
            tell(String(localized: "Roly could not be copied"),
                 error.localizedDescription + " " + String(localized: "You can drag Roly to the Applications folder yourself."))
            return false
        }
    }

    private static func tell(_ title: String, _ text: String) {
        let failure = NSAlert()
        failure.messageText = title
        failure.informativeText = text
        failure.runModal()
    }
}
