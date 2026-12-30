// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// The larger files of the user's own, read from the folders themselves. Spotlight answers sooner, but it does not know
/// folders that were taken out of it, and nothing at all when it is off.
public struct PersonalFiles: Sendable {
    private let home: String
    public init(home: String = URL.homeDirectory.path) { self.home = home }

    /// Files that take up `minimum` bytes or more on the disk. Without hidden folders, packages, the Library and other volumes.
    public func paths(over minimum: Int64 = 20_000_000) async -> [String] {
        let reader = FolderReader()
        var volumes: Set<dev_t>?, found: [String] = [], waiting = [home]
        FolderReader.withoutDownloads {
            while let folder = waiting.popLast(), !Task.isCancelled {
                // The home folder itself can be reached through a link.
                let flags = folder == home ? O_DIRECTORY : O_DIRECTORY | O_NOFOLLOW
                let volume = try? reader.read(folder, flags: flags, volumes: volumes) { item in
                    if item.isFolder {
                        if !item.isOnlineOnly, isEntered(item.name, in: folder) { waiting.append(folder + "/" + item.name) }
                    } else if item.size >= minimum, Self.isShown(item.name) {
                        found.append(folder + "/" + item.name)
                    }
                }
                if volumes == nil, let volume { volumes = [volume] }
            }
        }
        return Task.isCancelled ? [] : found
    }

    private func isEntered(_ name: String, in folder: String) -> Bool {
        // A folder with an extension is a package, such as a photo library.
        guard !name.hasPrefix("."), (name as NSString).pathExtension.isEmpty else { return false }
        let name = name.lowercased()
        return name != "node_modules" && (folder != home || name != "library")
    }

    /// A file without an extension belongs to a tool more often than not.
    private static func isShown(_ name: String) -> Bool { !name.hasPrefix(".") && !(name as NSString).pathExtension.isEmpty }
}
