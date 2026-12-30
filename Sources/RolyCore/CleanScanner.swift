// SPDX-License-Identifier: GPL-3.0-or-later
import CoreServices
import Foundation

public struct CleanScanner: Sendable {
    let home: String
    /// The name of the installed app with a bundle ID.
    private let appName: @Sendable (String) -> String?

    public init(home: String = URL.homeDirectory.path) { self.init(home: home) { AppLookup.url(of: $0)?.deletingPathExtension().lastPathComponent } }

    init(home: String, appName: @escaping @Sendable (String) -> String?) {
        self.home = home
        self.appName = appName
    }

    public func caches(from entries: [PreviewEntry]) -> [CleanItem] {
        // Emptying the Trash is permanent, so that stays in Finder.
        let usable = entries.filter { !$0.path.hasPrefix(home + "/.Trash/") }
        let groups = Dictionary(grouping: usable) { entry in
            GroupKey(category: category(entry), location: groupLocation(entry.path))
        }
        return groups.map { key, entries in
            CleanItem(
                category: key.category, title: title(key.location), location: key.location,
                requests: entries.map { .init(path: $0.path, size: $0.size, purpose: .cache) })
        }
        .sorted { $0.size > $1.size }
    }

    public func projects(from entries: [PreviewEntry]) -> [CleanItem] {
        entries.map { entry in
            let parts = entry.path.split(separator: "/")
            return CleanItem(
                category: .project, title: parts.suffix(2).joined(separator: "/"), location: entry.path,
                requests: [.init(path: entry.path, size: entry.size, purpose: .userFile)])
        }
        .sorted { $0.size > $1.size }
    }

    private static let installerTypes: Set<String> = ["dmg", "pkg", "iso", "xip", "mpkg"]

    /// Installer files nobody touched lately, so a fresh download is left alone.
    public func installers(installed: [InstalledApp] = [], unusedFor days: Int = 14, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return ["Downloads", "Desktop"].flatMap { folder in
            files(in: URL(filePath: home).appending(path: folder), depth: 2) { Self.installerTypes.contains($0.pathExtension.lowercased()) }
        }
        .filter { Self.isUnused($0, since: limit) }
        .map { file in
            var item = single(file, category: .installer)
            item.isInstalled = installed.contains { Self.isInstaller(file.lastPathComponent, for: $0.name) }
            return item
        }
        .sorted { $0.size > $1.size }
    }

    /// Compares names without the version and platform: `Keka-1.4-arm64.dmg` installs Keka.
    static func isInstaller(_ file: String, for app: String) -> Bool {
        func words(_ name: String) -> [String] {
            name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let extra = /v?[0-9]+[a-z]?[0-9]*|mac|macos|osx|darwin|arm64|aarch64|x64|x86|intel|apple|silicon|universal|installer|setup|latest/
        let name = words((file as NSString).deletingPathExtension).filter { $0.wholeMatch(of: extra) == nil }.joined()
        return !name.isEmpty && name == words(app).joined()
    }

    /// True when the file was added, changed and last opened before `limit`.
    static func isUnused(_ file: URL, since limit: Date) -> Bool {
        let dates = try? file.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey])
        guard let latest = [dates?.contentModificationDate, dates?.addedToDirectoryDate].compactMap(\.self).max(), latest < limit else { return false }
        // Asked last, because Spotlight takes a hundred times as long as the disk.
        let used = MDItemCreate(nil, file.path as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        return used.map { $0 < limit } ?? true
    }

    private static let largeTypes: Set<String> = [
        "mov", "mp4", "m4v", "mkv", "avi", "webm", "wav", "aiff", "flac", "zip", "rar", "7z", "gz", "tgz", "bz2", "xz",
        "tar", "deb", "ipa", "apk", "ipsw", "gguf", "safetensors", "ckpt", "pt", "psd", "sketch", "vmdk", "ova", "qcow2",
    ]

    /// Big stand-alone files nobody opened lately. Spotlight answers this, so
    /// no folder is walked. Databases and files inside packages are left out.
    public func largeFiles(minimum: Int64 = 200_000_000, unusedFor days: Int = 90, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return await Spotlight.paths("kMDItemFSSize > \(minimum)", in: home)
            .filter { Self.isLargeFile($0, home: home) }
            .map { URL(filePath: $0) }
            .filter { Self.isUnused($0, since: limit) }
            .map { single($0, category: .largeFile) }
            .sorted { $0.size > $1.size }
    }

    /// Files that lie in Downloads and were not touched for a long time. Installers and unfinished downloads have groups of
    /// their own. Folders and apps are left out, because the use of what is inside them does not show on the outside.
    public func oldDownloads(minimum: Int64 = 5_000_000, unusedFor days: Int = 90, now: Date = .now) async -> [CleanItem] {
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        let files = try? FileManager.default.contentsOfDirectory(
            at: URL(filePath: home).appending(path: "Downloads"), includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
        return (files ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .filter { !Self.installerTypes.contains($0.pathExtension.lowercased()) && Self.downloader(of: $0) == nil }
            .filter { Self.isUnused($0, since: limit) }
            .map { single($0, category: .download) }
            .filter { $0.size >= minimum }
            .sorted { $0.size > $1.size }
    }

    static func isLargeFile(_ path: String, home: String) -> Bool {
        largeTypes.contains((path.lowercased() as NSString).pathExtension) && isPersonalFile(path, home: home)
    }

    /// True for a file of the user's own, not one that belongs to an app,
    /// a package or a hidden folder.
    static func isPersonalFile(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map { $0.lowercased() }
        guard let name = parts.last, !(name as NSString).pathExtension.isEmpty else { return false }
        // A folder with an extension is a package, such as a photo library.
        return parts[0] != "library" && !parts.contains { $0.hasPrefix(".") }
            && !parts.dropLast().contains { !($0 as NSString).pathExtension.isEmpty || $0 == "node_modules" }
    }

    private struct GroupKey: Hashable { let category: CleanCategory; let location: String }

    private func category(_ entry: PreviewEntry) -> CleanCategory {
        switch entry.section {
        case "User essentials", "App caches", "Application Support", "Apps & utilities", "Cloud & Office": .appCache
        case "Browsers": .browser
        case "Developer tools", "Virtualization": .developer
        case "App leftovers": .orphan
        case "System", "Apple Silicon updates", "Device backups & firmware": .system
        default: .other
        }
    }

    /// `~/Library/Caches/Foo/a` and `~/Library/Caches/Foo/b` share one row.
    private func groupLocation(_ path: String) -> String {
        guard path.hasPrefix(home + "/") else {
            // A row of its own, so its name can say what it is.
            return Self.isCompilerCache(path) ? path : (path as NSString).deletingLastPathComponent
        }
        let edge = home + "/" + CacheRules.EdgeUpdates.folder
        if path.hasPrefix(edge + "/") { return edge }
        // The folder around it holds settings and chats.
        if path == home + "/" + CacheRules.zedServers { return path }
        if let update = installedUpdate(path) { return update }
        let parts = path.dropFirst(home.count + 1).split(separator: "/")
        let isDeviceFile = path.hasPrefix(home + "/" + CacheRules.DeviceFiles.folder + "/")
            && parts.count > 4 && parts[3].hasSuffix(CacheRules.DeviceFiles.suffix)
        let depth = isDeviceFile ? 4 : parts.first == "Library" ? 3 : 2
        return home + "/" + parts.prefix(depth).joined(separator: "/")
    }

    /// The download of an update and the copy of it share one row, which is named after the download.
    private func installedUpdate(_ path: String) -> String? {
        typealias Rule = CacheRules.InstalledUpdates
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        guard name == Rule.download || name == Rule.copy,
              Rule.folders.contains(where: { home + "/" + $0 == (folder as NSString).deletingLastPathComponent }) else { return nil }
        return folder + "/" + Rule.download
    }

    /// `/var/folders/…/C/clang`, which Clang and Swift share.
    private static func isCompilerCache(_ path: String) -> Bool { path.hasSuffix("/C/clang") }

    /// What the user knows the folder by. Names such as `install` or `_cacache` say nothing without the tool they belong to.
    func title(_ location: String) -> String {
        let name = (location as NSString).lastPathComponent
        let parts = location.hasPrefix(home + "/") ? location.dropFirst(home.count + 1).split(separator: "/") : []
        if parts.count == 2, parts[0].hasPrefix("."), parts[0] != ".cache" {
            let editors = [".vscode": "VS Code", ".vscode-insiders": "VS Code Insiders", ".cursor": "Cursor"]
            if name == "extensions", let editor = editors[String(parts[0])] {
                return String(localized: "Old extension versions of \(editor)")
            }
            let tool = String(parts[0].dropFirst())
            // Where these tools keep what they download, under a name only they use.
            return ["npm/_cacache", "bun/install"].contains(tool + "/" + name) ? tool : "\(tool) · \(name)"
        }
        if location.hasPrefix(home + "/" + CacheRules.DeviceFiles.folder + "/"), name.hasSuffix(CacheRules.DeviceFiles.suffix) {
            return String(localized: "Xcode files for old \(String(name.dropLast(CacheRules.DeviceFiles.suffix.count))) versions")
        }
        if location == home + "/" + CacheRules.EdgeUpdates.folder { return String(localized: "Old updates of Microsoft Edge") }
        if location == home + "/" + CacheRules.zedServers { return String(localized: "Language servers of Zed") }
        if installedUpdate(location) == location {
            let app = ((location as NSString).deletingLastPathComponent as NSString).lastPathComponent
            let name = app.hasSuffix("-updater") ? String(app.dropLast(8)) : appName(app) ?? app
            return String(localized: "Update that is installed (\(name))")
        }
        if !location.hasPrefix(home), Self.isCompilerCache(location) { return String(localized: "Compiler cache of Swift and Clang") }
        guard location.hasPrefix(home) else { return String(localized: "System temporary files (\(name))") }
        if parts.count == 1, name.hasPrefix(".zcompdump") { return String(localized: "Zsh completions") }
        guard parts.first == "Library" else { return name }
        if let service = Self.serviceName(name) { return service }
        // `com.tinyspeck.slackmacgap` says little, and so does `ZaloData`. The path below the title still shows it.
        if let app = Self.folderApps[name] { return appName(app) ?? name }
        return name.contains(".") ? AppLookup.possibleIDs(in: name).lazy.compactMap(appName).first ?? name : name
    }

    /// Folders that carry another name than their app.
    private static let folderApps = OpenApps.appFolders.merging(
        ["Code": "com.microsoft.VSCode", "Code - Insiders": "com.microsoft.VSCodeInsiders"]) { known, _ in known }

    /// Parts of macOS and Xcode that have no app of that ID.
    private static func serviceName(_ id: String) -> String? {
        switch id {
        case "com.apple.geod", "GeoServices": String(localized: "Maps")
        case "com.apple.AppleMediaServices": String(localized: "App Store, Music and TV")
        case "DiagnosticReports", "CrashReporter": String(localized: "Crash reports")
        case "com.apple.helpd": String(localized: "Help pages")
        case "com.apple.parsecd": String(localized: "Siri and Spotlight suggestions")
        case "org.swift.swiftpm": String(localized: "Swift Package Manager")
        default: nil
        }
    }

    func single(_ url: URL, category: CleanCategory, title: String? = nil) -> CleanItem {
        CleanItem(
            category: category, title: title ?? url.lastPathComponent, location: url.path,
            requests: [.init(path: url.path, size: FileSize.allocated(at: url), purpose: .userFile)])
    }

    func files(in root: URL, depth: Int, where matches: (URL) -> Bool) -> [URL] {
        let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsPackageDescendants, .skipsHiddenFiles])
        var found: [URL] = []
        while let file = walker?.nextObject() as? URL {
            if Task.isCancelled { break }
            if let level = walker?.level, level >= depth { walker?.skipDescendants() }
            if matches(file) { found.append(file) }
        }
        return found
    }
}
