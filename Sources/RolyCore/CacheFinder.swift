// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Finds caches by the rules in `CacheRules`. Reports them the way Mole does, so
/// `CleanScanner.caches(from:)` turns both into the same rows. Only reads.
public struct CacheFinder: Sendable {
    private let home: String
    private let applications: String
    private let temporaryCaches: URL
    private let canReadContainers: Bool
    private let runningPrograms: @Sendable () async throws -> [String]

    /// Without Full Disk Access macOS asks before an app looks into containers, so they are left out.
    public init() {
        self.init(
            home: URL.homeDirectory.path,
            temporaryCaches: URL.temporaryDirectory.deletingLastPathComponent().appending(path: "C"),
            canReadContainers: FullDiskAccess().status() == .granted,
            runningPrograms: { try await ProcessList.current().flatMap(\.programs) })
    }

    init(
        home: String, applications: String = "/Applications", temporaryCaches: URL, canReadContainers: Bool,
        runningPrograms: @escaping @Sendable () async throws -> [String]
    ) {
        (self.home, self.applications, self.temporaryCaches) = (home, applications, temporaryCaches)
        (self.canReadContainers, self.runningPrograms) = (canReadContainers, runningPrograms)
    }

    public struct Result: Sendable {
        /// The largest first. Empty folders are left out.
        public var entries: [PreviewEntry] = []
        /// Caches that a running program needs. Empty when it cannot be told what runs.
        public var inUse: [String] = []
    }

    public func search() async -> Result {
        let programs = try? await runningPrograms()
        let whitelist = MoleWhitelist(home: home)
        let candidates = await candidates()
        // Nil for what is never listed. The checks read the disk, so they run side by side and are put together in order.
        let checks = await candidates.concurrentMap { found in
            whitelist.covers(found.path) || holdsLiveData(found.path) ? nil : isIdle(found, programs)
        }
        guard !Task.isCancelled else { return Result() }
        var sections: [String: String] = [:], result = Result()
        for (found, isIdle) in zip(candidates, checks) where sections[found.path] == nil {
            guard let isIdle else { continue }
            if isIdle {
                sections[found.path] = found.section
            } else if programs != nil {
                result.inUse.append(found.path)
            }
        }
        await FileSize.measure(sections.keys.map { URL(filePath: $0) }) { url, size in
            guard size > 0, let section = sections[url.path] else { return }
            result.entries.append(.init(section: section, path: url.path, size: size))
        }
        result.entries = MolePreview.removingNested(result.entries.sorted { ($0.size, $1.path) > ($1.size, $0.path) })
        return result
    }

    /// Which of these a running program needs by now. All of them when it cannot be told what runs.
    public func inUse(_ paths: [String]) async -> Set<String> {
        let programs = try? await runningPrograms()
        let versions = edgeUpdates() + installedUpdates() + oldExtensions(), old = Set(versions.map(\.path))
        let owned = (tools() + oldDeviceFiles() + versions).filter { !$0.programs.isEmpty }
        return Set(paths.filter { path in
            // An app can have put a new version there since the scan.
            if isVersion(path), !old.contains(path) { return true }
            // Mole can list a folder around the one that a rule names.
            let owners = owned.filter { $0.path == path || $0.path.isBelow(path) }.flatMap(\.programs)
            return !isIdle(Candidate(section: "", path: path, programs: Set(owners)), programs)
        })
    }

    /// Whether an app, its updater or an editor keeps one of its versions there. Listed only while that one is old.
    private func isVersion(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent, folder = (path as NSString).deletingLastPathComponent
        typealias Update = CacheRules.InstalledUpdates
        return folder == home + "/" + CacheRules.EdgeUpdates.folder || Self.editors.contains { folder == home + "/" + $0 + "/extensions" }
            || [Update.download, Update.copy].contains(name)
                && Update.folders.contains { home + "/" + $0 == (folder as NSString).deletingLastPathComponent }
    }

    private struct Candidate {
        let section: String, path: String
        /// While one of these runs, the cache is in use.
        var programs: Set<String> = []
    }
    private static let apps = "App caches", browsers = "Browsers", developer = "Developer tools", devices = "Device backups & firmware"

    private func candidates() async -> [Candidate] {
        let profiles = await profiles(), containers = canReadContainers ? await containers() : []
        return appCaches() + profiles + logs() + tools() + oldDeviceFiles() + firmware() + oldExtensions()
            + edgeUpdates() + installedUpdates() + shell() + containers
    }

    private func appCaches() -> [Candidate] {
        let root = home + "/Library/Caches"
        // A folder with a rule of its own is not listed twice.
        let tools = Set(CacheRules.tools.map { home + "/" + $0.folder })
        let known = CacheRules.appleCaches.flatMap { contents(of: root + "/" + $0) }.map { Candidate(section: Self.apps, path: $0) }
        return known + folders(in: root).flatMap { name -> [Candidate] in
            let path = root + "/" + name
            guard !CacheRules.keeps(name), !CacheRules.managedCaches.contains(name), !tools.contains(path),
                  !Self.names(in: path).contains(where: CacheRules.updateMarks.contains) else { return [] }
            let paths = CacheRules.sharedCaches.contains(name) ? profileCaches(in: path, depth: 4, needsMarks: false) : [path]
            return paths.map { Candidate(section: section(of: name), path: $0) }
        }
    }

    /// Caches inside the profiles of Chromium browsers and Electron apps.
    private func profiles() async -> [Candidate] {
        let root = home + "/Library/Application Support"
        return await folders(in: root).filter { !CacheRules.keeps($0) }.concurrentMap { name in
            profileCaches(in: root + "/" + name, depth: 4, needsMarks: true).map { Candidate(section: section(of: name), path: $0) }
        }.flatMap(\.self)
    }

    private func profileCaches(in folder: String, depth: Int, needsMarks: Bool) -> [String] {
        let names = Self.names(in: folder)
        let isProfile = !needsMarks || names.contains(where: CacheRules.profileMarks.contains)
        return names.flatMap { name -> [String] in
            let path = folder + "/" + name
            if CacheRules.profileCaches.contains(name) { return isProfile && isRealFolder(path) ? [path] : [] }
            if name.hasSuffix(CacheRules.unindexed), CacheRules.profileCaches.contains(String(name.dropLast(CacheRules.unindexed.count))) {
                // The folder stays. Without it the link would lead nowhere, and the app could not write its cache.
                return isProfile ? contents(of: path) : []
            }
            guard depth > 0, !CacheRules.profileData.contains(name), !CacheRules.keeps(name), isRealFolder(path) else { return [] }
            return profileCaches(in: path, depth: depth - 1, needsMarks: needsMarks)
        }
    }

    private func section(of app: String) -> String {
        CacheRules.browsers.contains(app) ? Self.browsers : CacheRules.developerApps.contains(app) ? Self.developer : Self.apps
    }

    private func containers() async -> [Candidate] {
        let library = home + "/Library"
        let sandboxed = folders(in: library + "/Containers").filter { !CacheRules.keeps($0) }
            .map { library + "/Containers/\($0)/Data/Library" }
        let own = sandboxed.map { $0 + "/Caches" }
        // Chromium and Electron apps from the App Store keep their profile in here.
        let profiles = await sandboxed.map { $0 + "/Application Support" }.filter(isRealFolder)
            .concurrentMap { profileCaches(in: $0, depth: 5, needsMarks: true) }.flatMap(\.self)
        let shared = folders(in: library + "/Group Containers").filter { !CacheRules.keeps($0) }
            .map { library + "/Group Containers/\($0)/Library/Caches" }
        let maps = ["Library/Caches", "tmp"].map { library + "/Containers/\(CacheRules.mapsContainer)/Data/" + $0 }
        // macOS makes the folder itself, so only what is in it goes.
        return await ((own + shared + maps).concurrentMap(contents).flatMap(\.self) + profiles).map { Candidate(section: Self.apps, path: $0) }
    }

    private func logs() -> [Candidate] {
        let root = home + "/Library/Logs"
        // `mo history` reads Mole's log.
        return folders(in: root).filter { !CacheRules.keeps($0) && $0 != "mole" }
            .flatMap { contents(of: root + "/" + $0) }.map { Candidate(section: Self.apps, path: $0) }
    }

    private func tools() -> [Candidate] {
        let clang = Candidate(
            section: Self.developer, path: temporaryCaches.appending(path: "clang").path, programs: CacheRules.compilers)
        return (isRealFolder(clang.path) ? [clang] : []) + CacheRules.tools.flatMap { tool in
            let path = home + "/" + tool.folder
            return (tool.keepsFolder ? contents(of: path) : isRealFolder(path) ? [path] : [])
                .map { Candidate(section: Self.developer, path: $0, programs: tool.programs) }
        }
    }

    private func oldDeviceFiles() -> [Candidate] {
        typealias Rule = CacheRules.DeviceFiles
        let root = home + "/" + Rule.folder, limit = Date.now.addingTimeInterval(-Rule.age)
        return folders(in: root).filter { $0.hasSuffix(Rule.suffix) }.flatMap { system -> [Candidate] in
            let versions = folders(in: root + "/" + system).compactMap { name -> (path: String, copied: Date)? in
                let path = root + "/" + system + "/" + name
                return Self.info(path).map { (path, Date(timeIntervalSince1970: Double($0.st_mtimespec.tv_sec))) }
            }
            return versions.sorted { ($0.copied, $0.path) > ($1.copied, $1.path) }.dropFirst(Rule.kept)
                .filter { $0.copied < limit }.map { Candidate(section: Self.developer, path: $0.path, programs: Rule.programs) }
        }
    }

    private func firmware() -> [Candidate] {
        typealias Rule = CacheRules.Firmware
        let root = home + "/" + Rule.folder, limit = Date.now.addingTimeInterval(-Rule.age)
        return folders(in: root).filter { $0.hasSuffix(Rule.suffix) }.flatMap { contents(of: root + "/" + $0) }
            .filter { $0.lowercased().hasSuffix(".ipsw") && (FileStamp(path: $0).modified.map { $0 < limit } ?? false) }
            .map { Candidate(section: Self.devices, path: $0) }
    }

    private static let editors = [".vscode", ".vscode-insiders", ".cursor"]

    private func oldExtensions() -> [Candidate] {
        Self.editors.flatMap { editor -> [Candidate] in
            let root = home + "/" + editor + "/extensions"
            let old = Self.replacedExtensions(in: root)
            return folders(in: root).filter(old.contains).map { Candidate(section: Self.developer, path: root + "/" + $0) }
        }
    }

    /// Versions the editor has replaced and will delete itself some day.
    static func replacedExtensions(in folder: String) -> Set<String> {
        struct Installed: Decodable {
            struct Location: Decodable { let path: String }
            let location: Location?
            let relativeLocation: String?
        }
        let root = URL(filePath: folder)
        // Without the list of what is installed, nothing is known to be old.
        guard let old = try? JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: root.appending(path: ".obsolete"))),
              let list = try? JSONDecoder().decode([Installed].self, from: Data(contentsOf: root.appending(path: "extensions.json")))
        else { return [] }
        let installed = Set(list.flatMap { [$0.relativeLocation, $0.location.map { ($0.path as NSString).lastPathComponent }] }.compactMap(\.self))
        return Set(old.filter(\.value).keys).subtracting(installed)
    }

    /// Complete copies of Edge that are older than the Edge in use. A newer one waits to be installed.
    private func edgeUpdates() -> [Candidate] {
        typealias Rule = CacheRules.EdgeUpdates
        let installed = [applications, home + "/Applications"].compactMap { folder -> String? in
            let info = try? Data(contentsOf: URL(filePath: folder).appending(path: "Microsoft Edge.app/Contents/Info.plist"))
            let values = info.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
            return values?["CFBundleShortVersionString"] as? String
        }
        guard !installed.isEmpty else { return [] }
        let root = home + "/" + Rule.folder
        return folders(in: root).filter { version in
            version.wholeMatch(of: /[0-9]+(\.[0-9]+)+/) != nil && installed.allSatisfy { Version.isNewer($0, than: version) }
        }.map { Candidate(section: Self.browsers, path: root + "/" + $0, programs: Rule.programs) }
    }

    /// A download that is older than the app beside it: that update is installed, or a newer one took its place.
    private func installedUpdates() -> [Candidate] {
        typealias Rule = CacheRules.InstalledUpdates
        let apps = [applications, home + "/Applications"].flatMap { folder in
            Self.names(in: folder).filter { $0.hasSuffix(".app") }.map { folder + "/" + $0 + "/Contents" }
        }
        // A beta can share the folder with the stable version, and then the download has to be old for both.
        var owners: [String: (folder: String, installed: Int, programs: Set<String>)] = [:]
        for app in apps {
            guard let feed = try? String(contentsOfFile: app + "/Resources/app-update.yml", encoding: .utf8),
                  let info = NSDictionary(contentsOfFile: app + "/Info.plist"), let id = info["CFBundleIdentifier"] as? String,
                  // The date of the file is that of the build. This one is from when it was put here.
                  let installed = Self.info(app + "/Info.plist")?.st_ctimespec.tv_sec,
                  let name = ElectronFeed.downloadFolder(in: feed, of: id) else { continue }
            let programs = Set([info["CFBundleExecutable"] as? String].compactMap(\.self))
            for folder in Rule.folders.map({ home + "/" + $0 + "/" + name }).filter(isRealFolder) {
                let other = owners[folder.lowercased()]
                owners[folder.lowercased()] = (folder, min(installed, other?.installed ?? installed), programs.union(other?.programs ?? []))
            }
        }
        return owners.values.flatMap { folder, installed, programs -> [Candidate] in
            let download = folder + "/" + Rule.download, inside = contents(of: download)
            let isOwn = inside.contains(download + "/" + Rule.record)
            return [(download, isOwn ? inside : []), (folder + "/" + Rule.copy, [folder + "/" + Rule.copy])].filter { _, files in
                // A file that cannot be looked at counts as new.
                !files.isEmpty && files.allSatisfy { Self.info($0).map { $0.st_mtimespec.tv_sec < installed } ?? false }
            }.map { Candidate(section: Self.apps, path: $0.0, programs: programs) }
        }
    }

    private func shell() -> [Candidate] {
        Self.names(in: home).filter { $0.hasPrefix(".zcompdump") }.map { Candidate(section: Self.apps, path: home + "/" + $0) }
    }

    // MARK: Checks on the disk

    private static func names(in folder: String) -> [String] {
        var names: [String] = []
        entries(in: folder) { name, _ in
            names.append(String(cString: name))
            return true
        }
        return names.filter { $0 != ".DS_Store" }
    }

    /// Reports each name with its kind, until `report` returns false. A browser keeps a hundred thousand files in one
    /// folder, and `readdir` tells the kind of each without a look at the file itself.
    private static func entries(in folder: String, _ report: (UnsafePointer<CChar>, _ kind: Int32) -> Bool) {
        guard let stream = opendir(folder) else { return }
        defer { closedir(stream) }
        let nameOffset = MemoryLayout<dirent>.offset(of: \.d_name)!
        while let entry = readdir(stream) {
            let name = UnsafeRawPointer(entry).advanced(by: nameOffset).assumingMemoryBound(to: CChar.self)
            if strcmp(name, ".") == 0 || strcmp(name, "..") == 0 { continue }
            var kind = Int32(entry.pointee.d_type)
            // Some disks do not tell.
            if kind == DT_UNKNOWN, let info = info(folder + "/" + String(cString: name)) { kind = Int32(info.st_mode & S_IFMT) >> 12 }
            if !report(name, kind) { return }
        }
    }

    private func folders(in root: String) -> [String] {
        guard isRealFolder(root) else { return [] }
        var folders: [String] = []
        Self.entries(in: root) { name, kind in
            if kind == DT_DIR { folders.append(String(cString: name)) }
            return true
        }
        return folders.filter { isRealFolder(root + "/" + $0) }
    }

    private func contents(of folder: String) -> [String] {
        isRealFolder(folder) ? Self.names(in: folder).map { folder + "/" + $0 } : []
    }

    /// Not a link, and not the root of another disk.
    private func isRealFolder(_ path: String) -> Bool {
        guard let info = Self.info(path), info.st_mode & S_IFMT == S_IFDIR else { return false }
        return Self.info((path as NSString).deletingLastPathComponent)?.st_dev == info.st_dev
    }

    private static func info(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    /// False while the owner runs, or any program that sits inside the cache: uv starts tools from there,
    /// and an editor runs helpers of an extension it has replaced. False as well when it cannot be told what runs.
    private func isIdle(_ found: Candidate, _ programs: [String]?) -> Bool {
        programs?.contains { found.programs.contains(($0 as NSString).lastPathComponent) || $0.isBelow(found.path) } == false
    }

    /// Two levels are enough: a socket belongs to a running program, and both sit near the top.
    private func holdsLiveData(_ path: String) -> Bool {
        guard (path as NSString).lastPathComponent != CacheRules.compiledModels, let info = Self.info(path) else { return true }
        switch info.st_mode & S_IFMT {
        case S_IFSOCK, S_IFIFO, S_IFLNK: return true
        case S_IFDIR: return Self.holdsLiveEntry(path, levels: 2)
        default: return false
        }
    }

    private static func holdsLiveEntry(_ folder: String, levels: Int) -> Bool {
        guard levels > 0 else { return false }
        var isLive = false
        entries(in: folder) { name, kind in
            isLive = kind == DT_SOCK || kind == DT_FIFO || strcmp(name, CacheRules.compiledModels) == 0
                || kind == DT_DIR && holdsLiveEntry(folder + "/" + String(cString: name), levels: levels - 1)
            return !isLive
        }
        return isLive
    }
}
