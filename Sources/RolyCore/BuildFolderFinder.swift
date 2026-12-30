// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// Finds folders in projects that can be built or installed again, such as `node_modules`. Only reads.
/// It leaves a folder out when in doubt: one that holds someone's own work may exist nowhere else.
public struct BuildFolderFinder: Sendable {
    /// A project with a build folder that changed this lately is in use.
    static let quietDays = 7

    private let home: String
    private let folders: @Sendable () -> [String]
    private let pathGuard: PathGuard
    private let files: TrackedFiles
    private let use: @Sendable ([String]) throws -> FolderUse
    /// Asked at each search: the page keeps one finder for as long as Roly runs.
    private let now: @Sendable () -> Date

    public init() {
        let home = URL.homeDirectory.path
        self.init(home: home, folders: { PurgePaths().read() }, pathGuard: PathGuard()) { try FolderUse.current(in: $0, home: home) }
    }

    init(
        home: String, folders: @escaping @Sendable () -> [String], pathGuard: PathGuard, files: TrackedFiles = TrackedFiles(),
        now: @autoclosure @escaping @Sendable () -> Date = .now, use: @escaping @Sendable ([String]) throws -> FolderUse
    ) {
        // Programs report real paths, without links.
        (self.home, self.folders, self.pathGuard) = (PathGuard.canonical(home) ?? home, folders, pathGuard)
        (self.files, self.use, self.now) = (files, use, now)
    }

    /// The largest first. Fails when it cannot be told what is in use.
    public func search() async throws -> [PreviewEntry] {
        let roots = roots()
        var seen = Set<String>()
        let found = roots.flatMap { candidates(in: $0) }.filter { seen.insert($0.path).inserted }
        return try await sizes(of: found).map { .init(section: "Project", path: $0.key, size: $0.value) }
            .sorted { ($0.size, $1.path) > ($1.size, $0.path) }
    }

    /// Those of `paths` that a search would still list. Asked right before they move, because a build can have started since.
    public func stillListed(_ paths: [String]) async throws -> Set<String> {
        Set(try await sizes(of: paths.compactMap { Candidate(path: $0) }).keys)
    }

    private struct Candidate {
        let path: String
        let name: String
        /// The folder the candidate was made in.
        let project: String

        init?(path: String) {
            let folder = (path as NSString).deletingLastPathComponent
            self.path = path
            name = (path as NSString).lastPathComponent
            guard BuildFolderRules.swiftOutput.contains(name), let build = folder.pathAndFolders.prefix(2).first(where: { $0.hasSuffix("/.build") })
            else {
                guard BuildFolderRules.clear.contains(name) || BuildFolderRules.common.contains(name) else { return nil }
                project = folder
                return
            }
            project = (build as NSString).deletingLastPathComponent
        }

        /// The name whose rules count: what a Swift package built has those of `.build`.
        var kind: String { BuildFolderRules.swiftOutput.contains(name) ? ".build" : name }
    }

    // MARK: Where to look

    /// The folders the user chose, or else those that look like they hold projects. Always inside the home folder, since nothing
    /// outside it can be moved, and never one that is the same on every device.
    func roots() -> [String] {
        let chosen = folders()
        var seen = Set<String>()
        return (chosen.isEmpty ? FolderReader.withoutDownloads(usualRoots) : chosen).compactMap(PathGuard.canonical).filter { path in
            guard path.hasPrefix(home + "/"), Self.isFolder(path) else { return false }
            let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
            return parts[0] != "Library" && !BuildFolderRules.isSyncFolder(parts[0]) && !parts.contains("node_modules")
                && seen.insert(path).inserted
        }
    }

    private func usualRoots() -> [String] {
        let known = BuildFolderRules.usualRoots.map { home + "/" + $0 }
        let others = Self.names(in: home).filter { name in
            !name.hasPrefix(".") && !BuildFolderRules.neverRoots.contains(name.lowercased()) && !BuildFolderRules.isSyncFolder(name)
                && !BuildFolderRules.clear.contains(name) && !BuildFolderRules.common.contains(name)
        }.map { home + "/" + $0 }.filter { folder in
            Self.isFolder(folder) && (Self.isProject(folder) || Self.names(in: folder).contains { name in
                BuildFolderRules.projectMarks.contains(name) || Self.isFolder(folder + "/" + name) && Self.isProject(folder + "/" + name)
            })
        }
        return known + others
    }

    private func candidates(in root: String) -> [Candidate] {
        let reader = FolderReader()
        var volumes: Set<dev_t>?, found: [Candidate] = [], waiting = [(path: root, depth: 1)]
        FolderReader.withoutDownloads {
            while let folder = waiting.popLast(), !Task.isCancelled {
                let volume = try? reader.read(folder.path, flags: O_DIRECTORY | O_NOFOLLOW, volumes: volumes) { item in
                    guard item.isFolder, !item.isOnlineOnly, !BuildFolderRules.neverEntered.contains(item.name) else { return }
                    let path = folder.path + "/" + item.name
                    if let candidate = Candidate(path: path) {
                        found.append(candidate)
                    } else if folder.depth < BuildFolderRules.depth, Self.mayEnter(item.name, in: folder.path) {
                        waiting.append((path, folder.depth + 1))
                    }
                }
                if volumes == nil, let volume { volumes = [volume] }
            }
        }
        return found.flatMap(Self.parts)
    }

    /// Of an agent's own folder only its copies of projects count. The rest is its settings, skills and memory.
    private static func mayEnter(_ name: String, in folder: String) -> Bool { !folder.hasSuffix("/.claude") || name == "worktrees" }

    /// `.build` of a Swift package that has downloaded its dependencies holds their source, so only its output counts.
    private static func parts(of candidate: Candidate) -> [Candidate] {
        guard candidate.kind == ".build", ["checkouts", "repositories"].contains(where: { !names(in: candidate.path + "/" + $0).isEmpty })
        else { return [candidate] }
        return BuildFolderRules.swiftOutput.map { candidate.path + "/" + $0 }.filter(isFolder)
            .compactMap(Candidate.init).filter { $0.path != candidate.path }.flatMap(parts)
    }

    // MARK: What may be listed

    private func sizes(of candidates: [Candidate]) async throws -> [String: Int64] {
        let whitelist = MoleWhitelist(home: home)
        let candidates = candidates.filter { !whitelist.covers($0.path) && isOutput($0) && isMovable($0) }
        guard !candidates.isEmpty, !Task.isCancelled else { return [:] }
        let use = try use(candidates.map(\.project))
        let idle = candidates.filter { !isNeeded($0, use) }
        let untracked = await files.untracked(idle.map(\.path))
        return await contents(of: idle.filter { untracked.contains($0.path) })
    }

    private func isMovable(_ candidate: Candidate) -> Bool {
        (try? pathGuard.validate(candidate.path, for: .userFile))?.path == candidate.path
    }

    /// A tool made the folder and can make it again, as far as names tell.
    private func isOutput(_ candidate: Candidate) -> Bool {
        let path = candidate.path, project = candidate.project
        guard Self.isFolder(path), BuildFolderRules.manifests.isDisjoint(with: Self.names(in: path)) else { return false }
        // `~/Workspace/build` belongs to no project when `~/Workspace` only holds other projects.
        if BuildFolderRules.common.contains(candidate.name), !isInProject(project) { return false }
        switch candidate.name {
        case "node_modules": return Self.installRecord(of: candidate) != nil
        case "bin", "obj": return Self.isDotNetProject(project) && (candidate.name == "obj" || ["Debug", "Release"].contains { Self.isFolder(path + "/" + $0) })
        case "vendor": return FileStamp(path: project + "/composer.json").exists
        case "venv", ".venv": return FileStamp(path: path + "/pyvenv.cfg").exists
        default: return true
        }
    }

    private func isInProject(_ folder: String) -> Bool {
        folder.pathAndFolders.contains { $0.hasPrefix(home + "/") && Self.isProject($0) }
    }

    private func isNeeded(_ candidate: Candidate, _ use: FolderUse) -> Bool {
        use.isUsed(candidate.path) || use.isStartedAtLogin(candidate.path)
            || BuildFolderRules.neededByProject.contains(candidate.kind) && use.isWorkedOn(candidate.project)
            || BuildFolderRules.runByAgents.contains(candidate.kind) && use.isStartedAtLogin(candidate.project)
    }

    /// With a lock file, the record of the install that belongs to it.
    private static func installRecord(of candidate: Candidate) -> String? {
        guard isFile(candidate.project + "/package.json") else { return nil }
        return BuildFolderRules.installs.first {
            isFile(candidate.project + "/" + $0.lock) && isFile(candidate.path + "/" + $0.record)
        }.map { candidate.path + "/" + $0.record }
    }

    private func contents(of candidates: [Candidate]) async -> [String: Int64] {
        let limit = now().addingTimeInterval(-Double(Self.quietDays) * 86_400)
        var sizes: [String: Int64] = [:], waiting = candidates[...]
        await withTaskGroup(of: (String, Int64?).self) { group in
            func start(_ candidate: Candidate) {
                let record = candidate.name == "node_modules" ? Self.installRecord(of: candidate) : nil
                group.addTask {
                    (candidate.path, FolderReader.withoutDownloads { BuildFolderContents.size(of: candidate.path, quietSince: limit, installRecord: record) })
                }
            }
            // More than four wait for the same disk.
            let workers = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))
            waiting.prefix(workers).forEach(start)
            waiting = waiting.dropFirst(workers)
            for await (path, size) in group {
                if let size, size > 0 { sizes[path] = size }
                if let next = waiting.popFirst(), !Task.isCancelled { start(next) }
            }
        }
        return Task.isCancelled ? [:] : sizes
    }

    // MARK: Checks on the disk

    private static func names(in folder: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] }

    private static func isProject(_ folder: String) -> Bool {
        BuildFolderRules.projectMarks.contains { FileStamp(path: folder + "/" + $0).exists } || isDotNetProject(folder)
    }

    private static func isDotNetProject(_ folder: String) -> Bool {
        names(in: folder).contains { name in BuildFolderRules.dotNetProjects.contains(where: name.hasSuffix) }
    }

    /// Not links.
    private static func isFolder(_ path: String) -> Bool { type(of: path) == S_IFDIR }
    private static func isFile(_ path: String) -> Bool { type(of: path) == S_IFREG }

    private static func type(of path: String) -> mode_t? {
        var info = stat()
        return lstat(path, &info) == 0 ? info.st_mode & S_IFMT : nil
    }
}

/// Looks at everything in a folder once.
enum BuildFolderContents {
    /// The space used on disk. Nil when something in the folder is someone's own work or new, or cannot be read.
    /// `installRecord` is what the package manager wrote last: a file that is newer was changed by hand.
    static func size(of folder: String, quietSince limit: Date, installRecord: String?) -> Int64? {
        var installed = stat(), top = stat()
        if let installRecord, lstat(installRecord, &installed) != 0 { return nil }
        guard lstat(folder, &top) == 0, !isNewer(top.st_mtimespec, than: limit) else { return nil }
        return folder.withCString { path in
            var roots = [UnsafeMutablePointer(mutating: path), nil]
            // Without FTS_NOCHDIR the walk would change the working directory.
            guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return nil }
            defer { fts_close(tree) }
            var total: Int64 = 0, isToolCache = false, linked = Set<ino_t>()
            while true {
                errno = 0
                guard let entry = fts_read(tree) else { return errno == 0 ? total : nil }
                guard !Task.isCancelled else { return nil }
                let level = entry.pointee.fts_level, name = name(of: entry), length = Int(entry.pointee.fts_namelen)
                if level > 0, isOwnWork(name, length) { return nil }
                switch Int32(entry.pointee.fts_info) {
                case FTS_D:
                    let info = entry.pointee.fts_statp.pointee
                    // Another disk is connected here, or the files are only online.
                    guard info.st_dev == top.st_dev, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
                    if level == 1 { isToolCache = installRecord != nil && BuildFolderRules.packageCaches.contains(String(cString: name)) }
                case FTS_DP:
                    if level == 1 { isToolCache = false }
                case FTS_F:
                    let info = entry.pointee.fts_statp.pointee
                    // Cargo gives each program it builds two names, which take the space once.
                    if info.st_nlink == 1 || linked.insert(info.st_ino).inserted { total += Int64(info.st_blocks) * 512 }
                    // Finder writes this when the folder is only looked at.
                    if strcmp(name, ".DS_Store") == 0 { continue }
                    if isNewer(info.st_mtimespec, than: limit) { return nil }
                    if installRecord != nil, !isToolCache, isNewer(info.st_mtimespec, than: installed.st_mtimespec) { return nil }
                case FTS_SL, FTS_SLNONE, FTS_DEFAULT: total += Int64(entry.pointee.fts_statp.pointee.st_blocks) * 512
                default: return nil
                }
            }
        }
    }

    /// A repository, the only key to a program on the Solana network, which its tools write into `target`,
    /// or the only record of what Terraform has set up, which Terragrunt keeps in its cache.
    private static func isOwnWork(_ name: UnsafePointer<CChar>, _ length: Int) -> Bool {
        strcmp(name, ".git") == 0 || strcmp(name, "terraform.tfstate") == 0 || length >= 13 && strcmp(name + length - 13, "-keypair.json") == 0
    }

    private static func name(of entry: UnsafeMutablePointer<FTSENT>) -> UnsafePointer<CChar> {
        // The name goes on behind the end of the struct.
        let start = MemoryLayout<FTSENT>.offset(of: \FTSENT.fts_name)!
        return UnsafePointer((UnsafeMutableRawPointer(entry) + start).assumingMemoryBound(to: CChar.self))
    }

    private static func isNewer(_ time: timespec, than limit: Date) -> Bool {
        Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 > limit.timeIntervalSince1970
    }

    private static func isNewer(_ time: timespec, than other: timespec) -> Bool {
        (time.tv_sec, time.tv_nsec) > (other.tv_sec, other.tv_nsec)
    }
}
