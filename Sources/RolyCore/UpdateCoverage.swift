// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Which installed apps were checked and are current, and which have nothing to check.
public enum UpdateCoverage {
    /// An app that names where its updates come from.
    static func hasOwnSource(_ app: InstalledApp) -> Bool {
        app.isAppStore || app.feedURL != nil || app.electronFeed != nil
    }

    /// Homebrew can tell about the app and would update it. The user pins a cask to keep Homebrew from that.
    private static func isKeptByHomebrew(_ app: InstalledApp, _ check: UpdateCheck) -> Bool {
        app.cask.map { app.hasCaskVersion && !check.pinnedCasks.contains($0) } ?? false
    }

    /// Apps whose source answered and found nothing newer. Homebrew counts only when its own check worked.
    public static func upToDate(apps: [InstalledApp], check: UpdateCheck, homebrewAnswered: Bool) -> [InstalledApp] {
        let reported = Set(check.updates.compactMap(\.app?.path))
        return apps.filter { app in
            (hasOwnSource(app) || (isKeptByHomebrew(app, check) && homebrewAnswered))
                && !check.failed.contains(app.name) && !check.notInStore.contains(app.url.path) && !reported.contains(app.url.path)
        }
    }

    /// Not in the App Store, no update feed and no Homebrew that updates it: only the app itself can tell.
    public static func withoutSource(apps: [InstalledApp], check: UpdateCheck = UpdateCheck()) -> [InstalledApp] {
        apps.filter { check.notInStore.contains($0.url.path) || !hasOwnSource($0) && !isKeptByHomebrew($0, check) }
    }
}
