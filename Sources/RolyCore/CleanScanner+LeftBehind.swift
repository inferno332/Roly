// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What everyday use of a Mac leaves in Downloads and Desktop: pictures of the screen, downloads that stopped, unpacked archives.
extension CleanScanner {
    // MARK: Screenshots

    /// Pictures and videos of the screen that were not opened or changed for a long time. Only the folders themselves:
    /// what was sorted into a folder below was sorted to be kept.
    public func screenshots(savedIn folder: String? = Self.screenshotFolder, unusedFor days: Int = 90, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return FolderReader.withoutDownloads {
            screenshotFolders(savedIn: folder)
                .flatMap { files(in: URL(filePath: $0), depth: 1) { Self.isScreenshot($0.path) } }
                .filter { Self.isOnThisMac($0) && Self.isUnused($0, since: limit) && isMovable($0) }
                .map { single($0, category: .screenshot) }
                .sorted { $0.size > $1.size }
        }
    }

    /// Where macOS saves them, when the user chose a folder.
    public static var screenshotFolder: String? {
        let domain = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue("location" as CFString, domain) as? String).map { ($0 as NSString).standardizingPath }
    }

    /// Each folder once. The chosen one can be on another disk or in iCloud Drive, and nothing is moved from there.
    private func screenshotFolders(savedIn chosen: String?) -> [String] {
        let home = PathGuard.canonical(home) ?? home, usual = ["Desktop", "Downloads", "Pictures/Screenshots"].map { home + "/" + $0 }
        var seen = Set<String>()
        // Without links, which are not followed when a folder is listed.
        return (usual + [chosen].compactMap(\.self)).compactMap(PathGuard.canonical).filter { folder in
            (folder == home || folder.isBelow(home)) && !folder.isBelow(home + "/Library") && seen.insert(folder).inserted
        }
    }

    /// The names differ from language to language, but macOS marks what it made. Videos have a mark of their own.
    static func isScreenshot(_ path: String) -> Bool {
        ["IsScreenCapture", "IsScreenRecording"].contains {
            getxattr(path, "com.apple.metadata:kMDItem" + $0, nil, 0, 0, XATTR_NOFOLLOW) > 0
        }
    }

    // MARK: Unfinished downloads

    /// What is left of downloads that stopped: nothing was written for a week, and no program has it open.
    public func unfinishedDownloads(idleFor days: Int = 7, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        let found = FolderReader.withoutDownloads {
            downloadFiles { Self.downloader(of: $0) != nil }.filter {
                Self.isOnThisMac($0) && Self.isUnused($0, since: limit)
            }
        }
        let idle = await idleDownloads(found.map(\.path), idleFor: days, now: now)
        return found.filter { idle.contains($0.path) }
            .map { file in
                single(file, category: .downloadRemains,
                       title: String(localized: "Unfinished download (\(Self.downloader(of: file) ?? "")): \(file.lastPathComponent)"))
            }
            .sorted { $0.size > $1.size }
    }

    /// Which of these downloads have still stopped. A move asks again, because one can go on after the scan.
    public func idleDownloads(_ paths: [String], idleFor days: Int = 7, now: Date = .now) async -> Set<String> {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        // Safari's is a folder, whose own date does not show what is written inside.
        let idle = FolderReader.withoutDownloads {
            paths.filter { FileSize.allocatedAndChanged(at: URL(filePath: $0)).changed.map { $0 < limit } ?? false }
        }
        // Takes most of a second, so only when there is something to ask about. Not `proc_listpidspath`, which passes over a
        // program that closes any file at that moment.
        guard !idle.isEmpty, let use = try? FolderUse.current(in: idle.map(PathGuard.place), home: home) else { return [] }
        return Set(idle.filter { !use.isUsed(PathGuard.place(of: $0)) })
    }

    /// The program that adds this ending to a name until the download is complete.
    static func downloader(of file: URL) -> String? {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder)
        if isFolder.boolValue {
            let isSafari = file.pathExtension.lowercased() == "download" && FileStamp(path: file.path + "/Info.plist").exists
            return isSafari ? "Safari" : nil
        }
        return switch file.pathExtension.lowercased() {
        case "crdownload": String(localized: "Chrome, Edge or similar")
        // Transmission and other tools use it too.
        case "part": String(localized: "Firefox or another app")
        case "opdownload": "Opera"
        case "duckload": "DuckDuckGo"
        case "fdmdownload": "Free Download Manager"
        case "!qb": "qBittorrent"
        case "!ut": "µTorrent"
        case "!bt": "BitTorrent"
        default: nil
        }
    }

    // MARK: Unpacked archives

    /// Archives whose files all lie beside them already. The files that prove it stay, and are checked again before an archive moves.
    public func unpackedArchives(minimum: Int64 = 1_000_000) async -> [CleanItem] {
        let found = FolderReader.withoutDownloads {
            downloadFiles { $0.pathExtension.lowercased() == "zip" }.compactMap { archive -> CleanItem? in
                // Taken before the archive is read, so a later change shows.
                let stamp = FileStamp(path: archive.path), size = FileSize.allocated(at: archive)
                guard size >= minimum, Self.isOnThisMac(archive),
                      let copies = ZipList(archive)?.copies(beside: archive) else { return nil }
                return CleanItem(
                    category: .downloadRemains, title: String(localized: "Already unpacked: \(archive.lastPathComponent)"), location: archive.path,
                    requests: [.init(path: archive.path, size: size, purpose: .userFile, stamp: stamp, kept: copies)])
            }
        }
        // An archive that came out of another one is needed to show that the other one is unpacked.
        let kept = Set(found.flatMap(\.requests).flatMap(\.keptPaths))
        return found.filter { !kept.contains($0.location) }.sorted { $0.size > $1.size }
    }

    // MARK: Shared rules

    /// Files that may move. The folders themselves can be links, which are not followed when a folder is listed, and two of them
    /// can lead to the same files.
    func downloadFiles(in folders: [String] = ["Downloads", "Desktop"], depth: Int = 2, where matches: (URL) -> Bool) -> [URL] {
        var seen = Set<String>()
        return folders.compactMap { PathGuard.canonical(home + "/" + $0) }
            .flatMap { files(in: URL(filePath: $0), depth: depth, where: matches) }
            .filter { seen.insert($0.path).inserted && isMovable($0) }
    }

    /// False for a file that is only in iCloud. Its content would have to be downloaded to look at it, and moving it frees nothing.
    private static func isOnThisMac(_ file: URL) -> Bool {
        var info = stat()
        return lstat(file.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) == 0
    }

    /// The question the move asks, so a file is not offered and then refused. The Always Skip list is applied where all rows meet.
    private func isMovable(_ file: URL) -> Bool {
        (try? PathGuard(home: home, applicationFolders: [], temporaryFolders: []).check(file.path, for: .userFile, protected: [])) != nil
    }
}
