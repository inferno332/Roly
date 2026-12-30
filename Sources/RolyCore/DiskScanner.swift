// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import os

/// Measures everything in a folder for the Disk Usage page, and finds its largest files. Only reads.
/// Several threads share the folders still to read, so one large folder does not hold up the rest.
public struct DiskScanner: Sendable {
    /// What counts as a large file.
    static let largeFileMinimum: Int64 = 1_000_000

    /// More than six wait for the same disk, and two cores stay free for other work.
    private static let threads = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))
    private let home: String
    /// How many files the list of large files holds. The page can show one kind only, so there have to be some of each.
    private let largeFileCount: Int

    public init() { self.init(home: URL.homeDirectory.path) }

    init(home: String, largeFileCount: Int = 200) {
        self.home = home
        self.largeFileCount = largeFileCount
    }

    /// Sizes are the space used on disk. A file with several names counts once, and what exists only online counts as nothing.
    /// Links are not followed, except when `folder` itself is one. Other volumes are left out.
    public func report(of folder: URL) async throws -> DiskReport { try await scan(folder).report }

    /// Nil when `index` does not know enough about the folder.
    func report(of folder: URL, from index: DiskIndex) async -> DiskReport? {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(returning: index.report(of: folder.path, home: home, largeFileCount: largeFileCount))
            }
        }
    }

    func scan(_ folder: URL) async throws -> (report: DiskReport, index: DiskIndex) {
        let walk = DiskWalk(home: home)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async {
                    done.resume(with: Result { try Self.scan(folder.path, walk, largeFileCount: largeFileCount) })
                }
            }
        } onCancel: { walk.stop() }
    }

    private static func scan(_ root: String, _ walk: DiskWalk, largeFileCount: Int) throws -> (report: DiskReport, index: DiskIndex) {
        let base = root == "/" ? "/" : root + "/"
        let reader = FolderReader()
        var items: [FolderReader.Item] = []
        // Links are followed here only: the user chose this folder.
        let device = try reader.read(root, flags: O_DIRECTORY) { items.append($0) }
        // Sorted, so a file with several names is counted in the same folder each time.
        items.sort { $0.name < $1.name }
        let isToolData = walk.isToolData(root)
        walk.start(items, root: root, base: base, volumes: volumes(with: device), isToolData: isToolData)

        let count = items.count, parts = OSAllocatedUnfairLock(initialState: [DiskTally]())
        DispatchQueue.concurrentPerform(iterations: threads) { _ in
            let part = FolderReader.withoutDownloads { work(walk, count: count, largeFileCount: largeFileCount) }
            parts.withLock { $0.append(part) }
        }
        if walk.isStopped { throw CancellationError() }

        var tally = DiskTally(count: count, largeFileCount: largeFileCount)
        for (index, item) in items.enumerated() where !item.isFolder {
            tally.add(item, path: base + item.name, owner: index, isToolData: isToolData)
        }
        tally.close(DiskWalk.root, isItsOwn: true)
        for part in parts.withLock({ $0 }) { tally.merge(part) }
        let index = tally.index(of: walk.nodes)
        tally.countLinkedFiles()
        return (tally.report(of: root, base: base, items: items), index)
    }

    /// The startup disk is two volumes that macOS shows as one: the system, and the data in `/Users`, `/Applications` and so on.
    private static func volumes(with device: dev_t) -> Set<dev_t> {
        var system = stat(), data = stat()
        guard stat("/", &system) == 0, device == system.st_dev, stat(DiskWalk.dataVolume, &data) == 0 else { return [device] }
        return [device, data.st_dev]
    }

    private static func work(_ walk: DiskWalk, count: Int, largeFileCount: Int) -> DiskTally {
        let reader = FolderReader()
        var tally = DiskTally(count: count, largeFileCount: largeFileCount)
        while let folder = walk.next() {
            var inside: [DiskWalk.Folder] = []
            do {
                try reader.read(folder.path, flags: O_DIRECTORY | O_NOFOLLOW, volumes: walk.volumes) { item in
                    if item.isFolder {
                        let path = folder.path + "/" + item.name
                        if walk.enters(path, item) { inside.append(walk.folder(path, item, in: folder)) }
                    } else {
                        tally.add(item, path: folder.path + "/" + item.name, owner: folder.owner, node: folder.node, isToolData: folder.isToolData)
                    }
                }
            } catch let error as POSIXError where error.code == .ENOENT {
                // Gone since its parent was read.
            } catch {
                tally.fail(folder.owner, isTop: folder.isTop)
            }
            tally.close(folder.node, isItsOwn: folder.hasOwnNode)
            walk.finish(adding: inside)
        }
        return tally
    }
}

/// The folders still to read, shared by all threads of a scan.
final class DiskWalk: @unchecked Sendable {
    struct Folder {
        let path: String
        /// The item of the scanned folder that this one lies in.
        let owner: Int
        let isTop: Bool
        let isToolData: Bool
        /// Its place in `nodes`, or that of the folder around it when it has none of its own.
        var node: Int32
        var hasOwnNode: Bool
    }

    /// A folder that `DiskIndex` can remember. Those inside of tool data have none.
    struct Node {
        let parent: Int32
        let key: UInt64
    }
    static let root: Int32 = 0

    /// Holds the same files as `/Users`, `/Applications` and so on, so a scan of the whole disk would count them twice.
    static let dataVolume = "/System/Volumes/Data"

    private(set) var volumes: Set<dev_t> = []
    /// A folder comes after the one that it lies in. Complete when all threads are done.
    private(set) var nodes: [Node] = []
    private let home: String
    private let changed = NSCondition()
    private var waiting: [Folder] = []
    private var reading = 0
    private var stopped = false

    init(home: String) { self.home = home }

    /// Called before the threads start.
    func start(_ items: [FolderReader.Item], root: String, base: String, volumes: Set<dev_t>, isToolData: Bool) {
        self.volumes = volumes
        nodes = [Node(parent: Self.root, key: DiskIndex.key(root))]
        waiting = items.enumerated().compactMap { index, item in
            let path = base + item.name
            guard item.isFolder, enters(path, item) else { return nil }
            return Folder(path: path, owner: index, isTop: true, isToolData: isToolData || isManaged(item.name, path: path),
                          node: Self.root, hasOwnNode: !isToolData)
        }
        for index in waiting.indices where waiting[index].hasOwnNode { addNode(to: &waiting[index]) }
    }

    private func addNode(to folder: inout Folder) {
        nodes.append(Node(parent: folder.node, key: DiskIndex.key(folder.path)))
        folder.node = Int32(nodes.count - 1)
    }

    func folder(_ path: String, _ item: FolderReader.Item, in parent: Folder) -> Folder {
        Folder(path: path, owner: parent.owner, isTop: false, isToolData: parent.isToolData || isManaged(item.name, path: path),
               node: parent.node, hasOwnNode: !parent.isToolData)
    }

    /// Files in here belong together, and moving one breaks the rest: a Git repository, installed packages, build output.
    /// They count, but are not offered as large files. Hidden folders directly in the home folder are the user's to look at,
    /// except the Trash.
    private func isManaged(_ name: String, path: String) -> Bool {
        if name == "node_modules" || name == ".git" { return true }
        return name.hasPrefix(".") && (name == ".Trash" || path.dropLast(name.count) != home + "/")
    }

    /// Whether `path` is such a folder, or lies in one.
    func isToolData(_ path: String) -> Bool {
        var folder = ""
        return path.split(separator: "/").contains { name in
            folder += "/" + name
            return isManaged(String(name), path: folder)
        }
    }

    func enters(_ path: String, _ item: FolderReader.Item) -> Bool { !item.isOnlineOnly && path != Self.dataVolume }

    /// Waits while other threads may still find folders. Nil when all are read.
    func next() -> Folder? {
        changed.withLock {
            while waiting.isEmpty, reading > 0, !stopped { changed.wait() }
            guard !stopped, let folder = waiting.popLast() else { return nil }
            reading += 1
            return folder
        }
    }

    /// Every folder from `next` ends here.
    func finish(adding inside: [Folder]) {
        changed.withLock {
            reading -= 1
            // By name, so that the first of two folders is the same one as in `scan`.
            for var folder in inside.count > 1 ? inside.sorted(by: { $0.path < $1.path }) : inside {
                if folder.hasOwnNode { addNode(to: &folder) }
                waiting.append(folder)
            }
            if inside.count > 1 || reading == 0 { changed.broadcast() } else if inside.count == 1 { changed.signal() }
        }
    }

    var isStopped: Bool { changed.withLock { stopped } }

    func stop() {
        changed.withLock {
            stopped = true
            changed.broadcast()
        }
    }
}

/// What one thread has counted.
struct DiskTally {
    struct File {
        let path: String
        let size: Int64
        /// See `DiskWalk.isManaged`.
        let isToolData: Bool

        static func isLarger(_ a: File, _ b: File) -> Bool { (a.size, b.path) > (b.size, a.path) }
    }

    /// A file with more than one name.
    private struct Linked {
        var owner: Int
        var file: File
        /// Each folder it has a name in, once.
        var nodes: [Int32]
        /// All names of a large one.
        var files: [File]
    }
    private struct FileID: Hashable {
        let volume: dev_t
        let number: UInt64
    }

    var sizes: [Int64]
    var status: [ScanStatus]
    private let largeFileCount: Int
    private var files: [File] = []
    /// Not cut to the largest, for `DiskIndex`.
    private var allLarge: [File] = []
    private var linked: [FileID: Linked] = [:]
    /// What the files of each folder take, except those with several names.
    private var own: [(node: Int32, size: Int64, isUnread: Bool, isPartial: Bool)] = []
    private var open: Int64 = 0, hasFailed = false

    init(count: Int, largeFileCount: Int) {
        self.largeFileCount = largeFileCount
        sizes = Array(repeating: 0, count: count)
        status = Array(repeating: .complete, count: count)
    }

    var largest: [File] { Array(files.sorted(by: File.isLarger).prefix(largeFileCount)) }

    /// `path` is only put together for the few files that need it.
    mutating func add(_ item: FolderReader.Item, path: @autoclosure () -> String, owner: Int, node: Int32 = DiskWalk.root, isToolData: Bool) {
        guard item.size > 0 else { return }
        if item.names > 1 {
            let file = File(path: path(), size: item.size, isToolData: isToolData)
            return keep(Linked(owner: owner, file: file, nodes: [node], files: file.size >= DiskScanner.largeFileMinimum ? [file] : []), for: FileID(volume: item.volume, number: item.number))
        }
        sizes[owner] += item.size
        open += item.size
        guard !isToolData, item.size >= DiskScanner.largeFileMinimum else { return }
        let file = File(path: path(), size: item.size, isToolData: false)
        allLarge.append(file)
        keep(file)
    }

    /// `isTop`: the item itself could not be read, not only something in it.
    mutating func fail(_ owner: Int, isTop: Bool) {
        status[owner] = isTop ? .unavailable : .partial
        hasFailed = true
    }

    /// Ends the folder that was read. `isItsOwn`: the node stands for this folder, not for one around it.
    mutating func close(_ node: Int32, isItsOwn: Bool) {
        if open != 0 || hasFailed { own.append((node, open, hasFailed && isItsOwn, hasFailed && !isItsOwn)) }
        (open, hasFailed) = (0, false)
    }

    /// A folder whose size is known from before.
    mutating func set(_ known: DiskIndex.Known, at owner: Int) { (sizes[owner], status[owner]) = (known.size - known.shownElsewhere, known.status) }

    mutating func keep(path: String, size: Int64) { keep(File(path: path, size: size, isToolData: false)) }

    func report(of root: String, base: String, items: [FolderReader.Item], checksLargeFiles: Bool = false) -> DiskReport {
        let entries = items.enumerated().map { index, item in
            DiskReport.Entry(path: base + item.name, size: sizes[index], isDir: item.isFolder, scanStatus: status[index])
        }
        let large = largest.compactMap { file -> DiskReport.Entry? in
            var info = stat()
            guard checksLargeFiles else { return DiskReport.Entry(path: file.path, size: file.size) }
            guard lstat(file.path, &info) == 0 else { return nil }
            return DiskReport.Entry(path: file.path, size: Int64(info.st_blocks) * 512)
        }
        return DiskReport(path: root, entries: entries, largeFiles: large, totalSize: sizes.reduce(0, +),
                          scanStatus: status.allSatisfy { $0 == .complete } ? .complete : .partial)
    }

    /// Before `countLinkedFiles`, as each folder counts a file with several names by its own.
    func index(of nodes: [DiskWalk.Node]) -> DiskIndex {
        var known = nodes.map { _ in DiskIndex.Known(size: 0, status: .complete) }
        for part in own {
            let node = Int(part.node)
            known[node].size += part.size
            if part.isUnread { known[node].status = .unavailable } else if part.isPartial { known[node].status = .partial }
        }
        for node in known.indices.dropFirst().reversed() {
            let parent = Int(nodes[node].parent)
            known[parent].size += known[node].size
            if known[node].status != .complete, known[parent].status == .complete { known[parent].status = .partial }
        }
        for link in linked.values { count(link, in: &known, nodes) }
        let single = linked.values.filter { $0.nodes.count == 1 }.map(\.file)
        let large = (allLarge + single).filter { !$0.isToolData && $0.size >= DiskScanner.largeFileMinimum }.map { ($0.path, $0.size) }
        let shared = linked.values.filter { $0.nodes.count > 1 && $0.files.contains { !$0.isToolData } }.map(\.files)
        return DiskIndex(folders: Dictionary(zip(nodes, known).map { ($0.key, $1) }) { first, _ in first }, largeFiles: large, sharedFiles: shared)
    }

    /// Each folder counts the file once, whichever of its names lie in there. Where names from several folders meet,
    /// the first of these folders shows it, like in a scan that starts there.
    private func count(_ link: Linked, in known: inout [DiskIndex.Known], _ nodes: [DiskWalk.Node]) {
        guard link.nodes.count > 1 else {
            var node = link.nodes[0]
            known[Int(node)].size += link.file.size
            while node != DiskWalk.root {
                node = nodes[Int(node)].parent
                known[Int(node)].size += link.file.size
            }
            return
        }
        var inside: [Int32: [Int32]] = [:]
        for node in link.nodes {
            var node = node
            if inside[node] == nil { inside[node] = [] } else { continue }
            while node != DiskWalk.root {
                let parent = nodes[Int(node)].parent, isKnown = inside[parent] != nil
                inside[parent, default: []].append(node)
                if isKnown { break }
                node = parent
            }
        }
        for (node, folders) in inside {
            known[Int(node)].size += link.file.size
            if !folders.isEmpty, link.nodes.contains(node) { known[Int(node)].needsScan = true }
            guard folders.count > 1, let first = folders.min() else { continue }
            for folder in folders where folder != first { known[Int(folder)].shownElsewhere += link.file.size }
        }
    }

    mutating func merge(_ other: DiskTally) {
        for index in sizes.indices {
            sizes[index] += other.sizes[index]
            if other.status[index] != .complete { status[index] = other.status[index] }
        }
        other.files.forEach { keep($0) }
        for (id, link) in other.linked { keep(link, for: id) }
        own += other.own
        allLarge += other.allLarge
    }

    /// Adds each file with several names once, to the first of the folders that hold it.
    mutating func countLinkedFiles() {
        for link in linked.values {
            sizes[link.owner] += link.file.size
            keep(link.file)
        }
        linked = [:]
    }

    private mutating func keep(_ link: Linked, for id: FileID) {
        guard var known = linked[id] else { return linked[id] = link }
        for node in link.nodes where !known.nodes.contains(node) { known.nodes.append(node) }
        known.files += link.files
        if (link.owner, link.file.path) < (known.owner, known.file.path) { (known.owner, known.file) = (link.owner, link.file) }
        linked[id] = known
    }

    /// Sorting only now and then is cheaper than keeping the list in order.
    private mutating func keep(_ file: File) {
        guard file.size >= DiskScanner.largeFileMinimum, !file.isToolData else { return }
        files.append(file)
        if files.count >= 1000 { files = largest }
    }
}

/// Lists a folder with the sizes of its files in one call per few hundred items, without asking for each file.
final class FolderReader {
    struct Item: Equatable {
        var name = ""
        var isFolder = false
        var isOnlineOnly = false
        /// Space used on disk.
        var size: Int64 = 0
        var volume: dev_t = 0
        var number: UInt64 = 0
        /// How many hard links the file has.
        var names: UInt32 = 1
    }

    /// Reading a folder that exists only online would download it, except in here.
    static func withoutDownloads<Value>(_ read: () -> Value) -> Value {
        // The thread is used for other work later.
        let before = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, max(before, 0)) }
        return read()
    }

    private static let bufferSize = 128 << 10
    private let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
    deinit { buffer.deallocate() }

    /// Returns the volume of the folder. One on a volume that is not in `volumes` is left out.
    @discardableResult
    func read(_ path: String, flags: Int32, volumes: Set<dev_t>? = nil, item: (Item) -> Void) throws -> dev_t {
        let folder = open(path, O_RDONLY | O_CLOEXEC | flags)
        guard folder >= 0 else { throw Self.failure(path) }
        defer { close(folder) }
        var info = stat()
        guard fstat(folder, &info) == 0 else { throw Self.failure(path) }
        if let volumes, !volumes.contains(info.st_dev) { return info.st_dev }

        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = Self.returned | Self.error | Self.name | Self.device | Self.kind | Self.flags | Self.number
        wanted.fileattr = Self.links | Self.space
        var hasUnknown = false
        while true {
            let count = getattrlistbulk(folder, &wanted, buffer, Self.bufferSize, 0)
            if count == 0 {
                // The rest is counted, and the folder is marked as read in part.
                if hasUnknown { throw POSIXError(.EIO, userInfo: [NSFilePathErrorKey: path]) }
                return info.st_dev
            }
            guard count > 0 else {
                if errno == EINTR { continue }
                throw Self.failure(path)
            }
            var next = UnsafeRawPointer(buffer)
            for _ in 0..<count {
                if let found = Self.parse(next, in: folder) { item(found) } else { hasUnknown = true }
                next += Int(next.loadUnaligned(as: UInt32.self))
            }
        }
    }

    private static func failure(_ path: String) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO, userInfo: [NSFilePathErrorKey: path])
    }

    private static let returned = attrgroup_t(ATTR_CMN_RETURNED_ATTRS), error = attrgroup_t(ATTR_CMN_ERROR)
    private static let name = attrgroup_t(ATTR_CMN_NAME), device = attrgroup_t(ATTR_CMN_DEVID), kind = attrgroup_t(ATTR_CMN_OBJTYPE)
    private static let flags = attrgroup_t(ATTR_CMN_FLAGS), number = attrgroup_t(ATTR_CMN_FILEID)
    private static let links = attrgroup_t(ATTR_FILE_LINKCOUNT), space = attrgroup_t(ATTR_FILE_ALLOCSIZE)

    /// The values follow each other in the order of `getattrlist(2)`. Those a file system does not know are missing,
    /// and then the item is asked for on its own. Nil when that fails too.
    private static func parse(_ record: UnsafeRawPointer, in folder: Int32) -> Item? {
        var place = record + MemoryLayout<UInt32>.size
        func take<Value: BitwiseCopyable>(_: Value.Type) -> Value {
            defer { place += MemoryLayout<Value>.size }
            return place.loadUnaligned(as: Value.self)
        }
        let has = take(attribute_set_t.self)
        let failed = has.commonattr & error != 0 && take(UInt32.self) != 0
        guard has.commonattr & name != 0 else { return nil }

        var item = Item()
        let start = place
        let reference = take(attrreference_t.self)
        item.name = String(cString: (start + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
        let isWhole = has.commonattr & (device | kind | number) == device | kind | number
        if failed || !isWhole { return ask(item.name, in: folder) }
        item.volume = take(dev_t.self)
        item.isFolder = take(fsobj_type_t.self) == VDIR.rawValue
        if has.commonattr & flags != 0 { item.isOnlineOnly = take(UInt32.self) & UInt32(SF_DATALESS) != 0 }
        item.number = take(UInt64.self)
        if item.isFolder { return item }
        guard has.fileattr & (links | space) == links | space else { return ask(item.name, in: folder) }
        item.names = take(UInt32.self)
        item.size = take(off_t.self)
        return item
    }

    static func ask(_ name: String, in folder: Int32) -> Item? {
        var info = stat()
        guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        return Item(name: name, isFolder: info.st_mode & S_IFMT == S_IFDIR, isOnlineOnly: info.st_flags & UInt32(SF_DATALESS) != 0,
                    size: Int64(info.st_blocks) * 512, volume: info.st_dev, number: info.st_ino, names: UInt32(info.st_nlink))
    }
}
