// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension UpdateChecker {
    /// The apps a cask installed: Homebrew keeps a link to each in the cask's folder.
    public static func apps(ofCask name: String, in caskrooms: [URL] = [URL(filePath: "/opt/homebrew/Caskroom"), URL(filePath: "/usr/local/Caskroom")]) -> [URL] {
        let files = FileManager.default
        for room in caskrooms {
            let cask = room.appending(path: name)
            for version in ((try? files.contentsOfDirectory(atPath: cask.path)) ?? []).sorted(by: >) where !version.hasPrefix(".") {
                let folder = cask.appending(path: version)
                let links = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".app") }.sorted()
                let apps = links.compactMap { try? files.destinationOfSymbolicLink(atPath: folder.appending(path: $0).path) }
                if !apps.isEmpty { return apps.map { URL(filePath: $0) } }
            }
        }
        return []
    }

    /// Names casks after the app they installed, found through the Caskroom link, and drops those the app's
    /// own feed already reports: Homebrew's record is stale once an app updates itself.
    public static func merge(
        online: [AppUpdate], homebrew: [AppUpdate], apps: [InstalledApp],
        caskApps: (String) -> [URL] = { apps(ofCask: $0) }
    ) -> [AppUpdate] {
        let reported = Set(online.compactMap(\.app?.path))
        return online + homebrew.compactMap { update in
            guard case let .homebrew(name, true) = update.source else { return update }
            let urls = caskApps(name)
            guard let url = urls.first else { return update }
            // By path: one URL may end in a slash where the other does not.
            guard !reported.contains(url.path) else { return nil }
            let installed = apps.first { $0.url.path == url.path }
            return .init(name: installed?.name ?? url.deletingPathExtension().lastPathComponent, current: update.current,
                         latest: update.latest, source: update.source, app: url, otherApps: Array(urls.dropFirst()))
        }
    }
}
