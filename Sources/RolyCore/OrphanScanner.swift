// SPDX-License-Identifier: GPL-3.0-or-later
import CoreServices
import Foundation

/// Finds data of apps that are no longer installed. It prefers to miss some:
/// anything from a developer who still has an app or a plug-in here is skipped.
public struct OrphanScanner: Sendable {
    private let library: URL
    /// The library of all users, where most plug-ins are.
    private let shared: URL?
    /// Without Full Disk Access macOS would ask about each container. Asked at each scan, as it can be allowed while Roly runs.
    private let canReadContainers: @Sendable () -> Bool
    private let isKnown: @Sendable (String) -> Bool

    public init() {
        self.init(
            library: .libraryDirectory, shared: URL(filePath: "/Library"), canReadContainers: FullDiskAccess().status() == .granted
        ) { id in
            // Launch Services also knows apps outside the usual folders.
            (LSCopyApplicationURLsForBundleIdentifier(id as CFString, nil)?.takeRetainedValue() as? [URL])?.isEmpty == false
        }
    }

    init(library: URL, shared: URL? = nil, canReadContainers: @autoclosure @escaping @Sendable () -> Bool = true, isKnown: @escaping @Sendable (String) -> Bool) {
        (self.library, self.shared, self.canReadContainers, self.isKnown) = (library, shared, canReadContainers, isKnown)
    }

    private static let containers = "Containers"
    private static let folders = [
        ("Application Support", ""), ("Caches", ""), ("HTTPStorages", ""), ("WebKit", ""), ("Logs", ""),
        ("Preferences", ".plist"), ("Saved Application State", ".savedState"), (containers, ""),
    ]
    /// Command-line tools and shared services that never appear as an app.
    private static let ignoredVendors: Set<String> = ["com.apple", "org.swift", "com.github", "io.github", "org.python", "org.nodejs"]

    public func scan(installed: [InstalledApp], unusedFor days: Int = 30, now: Date = .now) async -> [CleanItem] {
        let vendors = Set((installed.map(\.bundleID) + plugIns(in: installed) + backgroundPrograms()).map(Self.vendor))
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        var groups: [String: [URL]] = [:], recent = Set<String>()
        let canReadContainers = canReadContainers()
        for (folder, suffix) in Self.folders where canReadContainers || folder != Self.containers {
            let root = library.appending(path: folder)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where name.hasSuffix(suffix) {
                let id = String(name.dropLast(suffix.count))
                guard id.wholeMatch(of: /[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z0-9_-]+){2,}/) != nil else { continue }
                let vendor = Self.vendor(id)
                guard !vendors.contains(vendor), !Self.ignoredVendors.contains(vendor) else { continue }
                let url = root.appending(path: name)
                // Documents that an app kept in its container are the user's own.
                if folder == Self.containers, !Self.isEmpty(url.appending(path: "Data/Documents")) { continue }
                let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                // One fresh file means something still uses this identifier.
                if changed.map({ $0 > limit }) ?? true { recent.insert(id) }
                groups[id, default: []].append(url)
            }
        }
        // An app outside the usual folders is known only by its own identifier. It keeps the rest of its developer here as well.
        let known = Set(groups.keys.filter(isInstalled).map(Self.vendor))
        return groups.filter { !recent.contains($0.key) && !known.contains(Self.vendor($0.key)) }.compactMap { id, urls in
            var requests: [CleanItem.RequestInfo] = []
            for url in urls {
                let (size, changed) = FileSize.allocatedAndChanged(at: url)
                guard let changed, changed <= limit, !Task.isCancelled else { return nil }
                requests.append(.init(path: url.path, size: size, purpose: .leftover))
            }
            return CleanItem(category: .orphan, title: id, location: urls[0].path, requests: requests)
        }
        .sorted { $0.size > $1.size }
    }

    /// Identifiers of what runs inside other apps. Launch Services does not know most of it, and its data can hold a license.
    private func plugIns(in installed: [InstalledApp]) -> [String] {
        func identifiers(in folder: URL, depth: Int) -> [String] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.filter { !$0.hasPrefix(".") }.flatMap { name -> [String] in
                let item = folder.appending(path: name)
                if let info = NSDictionary(contentsOf: item.appending(path: "Contents/Info.plist")) {
                    return [info["CFBundleIdentifier"] as? String].compactMap(\.self)
                }
                return depth > 1 ? identifiers(in: item, depth: depth - 1) : []
            }
        }
        // A widget or a helper can have an identifier unlike that of its app.
        let embedded = installed.flatMap { app in
            ["PlugIns", "Extensions", "Library/LoginItems"].flatMap { identifiers(in: app.url.appending(path: "Contents/" + $0), depth: 1) }
        }
        return embedded + [library, shared].compactMap(\.self).flatMap { library in
            // Audio plug-ins are sorted by kind, and some makers add a folder of their own.
            ["Audio/Plug-Ins", "Input Methods", "PreferencePanes", "QuickLook", "Screen Savers", "Services"].flatMap {
                identifiers(in: library.appending(path: $0), depth: 3)
            }
        }
    }

    /// Drivers and tools that run without an app. One whose program is gone, as after an uninstall, does not count.
    private func backgroundPrograms() -> [String] {
        let folders = [library.appending(path: "LaunchAgents")] + ["LaunchAgents", "LaunchDaemons"].compactMap { shared?.appending(path: $0) }
        return folders.flatMap { folder -> [String] in
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "plist" }.flatMap { file -> [String] in
                // Some can be read only by an administrator. Their name is what they call themselves.
                guard let job = StartupManager.read(file, scope: .user, overrides: [:]) else { return [file.deletingPathExtension().lastPathComponent] }
                return job.isProgramMissing ? [] : [job.label] + job.ownerIDs
            }
        }
    }

    private static func isEmpty(_ folder: URL) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
            // A folder that cannot be read may hold something.
            return !FileManager.default.fileExists(atPath: folder.path)
        }
        return names.allSatisfy { $0.hasPrefix(".") }
    }

    /// Rows whose app was installed again after the scan. Its data is no longer left over.
    public func backAgain(_ items: [CleanItem]) -> [CleanItem] {
        items.filter { $0.category == .orphan && isInstalled($0.title) }
    }

    /// The data can be that of a helper, named after its app.
    private func isInstalled(_ id: String) -> Bool { AppLookup.possibleIDs(in: id).contains(where: isKnown) }

    private static func vendor(_ id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }
}
