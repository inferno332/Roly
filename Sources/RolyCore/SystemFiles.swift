// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Finds files an app left in `/Library`, only to show them. They need an
/// administrator, so the result is a list of paths and never a removal request.
public struct SystemFiles: Sendable {
    private let library: URL
    public init(library: URL = URL(filePath: "/Library")) { self.library = library }

    /// Matches the app's identifier, and those of the helpers it declares, exactly. Also finds
    /// background jobs that start a program inside the app or say that they belong to it, whatever their name.
    public func paths(of app: InstalledApp) -> [String] {
        let named = ([app.bundleID] + helpers(of: app)).filter(Self.isSearched).flatMap { id in
            ["Application Support/\(id)", "LaunchAgents/\(id).plist", "LaunchDaemons/\(id).plist",
             "PrivilegedHelperTools/\(id)", "Preferences/\(id).plist"]
        }
        .map { library.appending(path: $0).path }
        .filter(FileManager.default.fileExists)
        var seen = Set(named)
        // Two jobs can start the same tool.
        return named + jobs(of: app).filter { seen.insert($0).inserted }
    }

    private func jobs(of app: InstalledApp) -> [String] {
        let tools = library.appending(path: "PrivilegedHelperTools").path + "/"
        return ["LaunchAgents", "LaunchDaemons"].flatMap { folder in
            let files = (try? FileManager.default.contentsOfDirectory(atPath: library.appending(path: folder).path)) ?? []
            return files.filter { $0.hasSuffix(".plist") }.sorted().map { library.appending(path: "\(folder)/\($0)") }
        }
        .flatMap { file -> [String] in
            guard let job = StartupManager.read(file, scope: .system, overrides: [:]) else { return [] }
            if job.program.hasPrefix(app.url.path + "/") { return [file.path] }
            guard Self.isSearched(app.bundleID), job.ownerIDs == [app.bundleID] else { return [] }
            let hasTool = job.program.hasPrefix(tools) && FileManager.default.fileExists(atPath: job.program)
            return [file.path] + (hasTool ? [job.program] : [])
        }
    }

    private static func isSearched(_ id: String) -> Bool {
        InstalledApp.isIdentifier(id) && !id.lowercased().hasPrefix("com.apple.")
    }

    private func helpers(of app: InstalledApp) -> [String] {
        guard let data = try? Data(contentsOf: app.url.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [] }
        return (info["SMPrivilegedExecutables"] as? [String: Any] ?? [:]).keys.filter { $0 != app.bundleID }.sorted()
    }
}
