// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Asked right before an app or its data moves, because the review may be old by then.
/// The content of the data is not compared: an app writes its settings once more when it quits.
extension AppCatalog {
    /// Set when another app has taken the place of this one. An update of the same app is fine,
    /// and a missing app is reported by the move itself.
    public func replacement(of app: InstalledApp) -> RemovalFailure? {
        guard FileManager.default.fileExists(atPath: app.url.path) else { return nil }
        let info = (try? Data(contentsOf: app.url.appending(path: "Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        let id = info?["CFBundleIdentifier"] as? String
        return id?.lowercased() == app.bundleID.lowercased() ? nil : RemovalFailure(path: app.url.path, error: PathRejection.changed)
    }

    /// Splits off the data that is no longer the app's own, such as a background job that now starts
    /// another program, or a folder that a newly installed app uses as well.
    public func recheck(
        _ data: [Leftover], of app: InstalledApp, installed: [InstalledApp]
    ) -> (items: [Leftover], failures: [RemovalFailure]) {
        let now = Dictionary(places(of: app, installed: installed).map { ($0.path, $0.reason) }) { first, _ in first }
        let isOwn = { (item: Leftover) in
            // The move itself reports what is gone.
            guard FileManager.default.fileExists(atPath: item.path) else { return true }
            guard let reason = now[item.path] else { return false }
            // Better known than before is fine, unless the job no longer starts this app.
            return reason == item.reason || (reason.isCertain && item.reason != .backgroundJob)
        }
        return (data.filter(isOwn), data.filter { !isOwn($0) }.map { RemovalFailure(path: $0.path, error: PathRejection.changed) })
    }
}
