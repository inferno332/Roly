// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os

/// The size of every folder that a scan came through, so that one of them opens without another scan.
/// Folders are kept by a hash of their path: a home folder can hold 200,000, and their names would take many times the space.
struct DiskIndex: Sendable {
    struct Known: Sendable {
        var size: Int64
        var status: ScanStatus
        /// Files that the folder around it shows in another of its folders, as they have a name there too.
        var shownElsewhere: Int64 = 0
        /// A file in it has another name further inside. Rare, so not worked out.
        var needsScan = false
    }

    private(set) var folders: [UInt64: Known] = [:]
    /// Not only the largest: each folder has some of its own.
    private var largeFiles: [(path: String, size: Int64)] = []
    /// Large files with names in several folders. Which name is shown depends on where the scan starts.
    private var sharedFiles: [[DiskTally.File]] = []

    init(folders: [UInt64: Known] = [:], largeFiles: [(path: String, size: Int64)] = [], sharedFiles: [[DiskTally.File]] = []) {
        (self.folders, self.largeFiles, self.sharedFiles) = (folders, largeFiles, sharedFiles)
    }

    static func key(_ path: String) -> UInt64 {
        // The same for both ways to write an accent, as the file system sees one name in them.
        UInt64(bitPattern: Int64(path.hashValue))
    }

    /// Nil when the folder has to be scanned. Its own list and files are read now; only the sizes of the folders in it are remembered.
    func report(of root: String, home: String, largeFileCount: Int) -> DiskReport? {
        guard let known = folders[Self.key(root)], !known.needsScan else { return nil }
        let walk = DiskWalk(home: home)
        guard !walk.isToolData(root) else { return nil }
        let base = root == "/" ? "/" : root + "/"
        var items: [FolderReader.Item] = []
        guard (try? FolderReader.withoutDownloads({ Result { try FolderReader().read(root, flags: O_DIRECTORY | O_NOFOLLOW) { items.append($0) } } }).get()) != nil
        else { return nil }
        items.sort { $0.name < $1.name }

        var tally = DiskTally(count: items.count, largeFileCount: largeFileCount)
        for (index, item) in items.enumerated() {
            let path = base + item.name
            if !item.isFolder {
                tally.add(item, path: path, owner: index, isToolData: false)
            } else if walk.enters(path, item) {
                // One that is new since the scan.
                guard let inside = folders[Self.key(path)] else { return nil }
                tally.set(inside, at: index)
            }
        }
        for file in largeFiles where file.path.isBelow(root) && file.path.dropFirst(base.count).contains("/") {
            tally.keep(path: file.path, size: file.size)
        }
        for names in sharedFiles {
            let inside = names.filter { $0.path.isBelow(root) }.map { (owner: $0.path.dropFirst(base.count).prefix { $0 != "/" }, file: $0) }
            // One directly in the folder was counted above.
            if inside.contains(where: { $0.owner.count == $0.file.path.count - base.count }) { continue }
            guard let first = inside.min(by: { ($0.owner, $0.file.path) < ($1.owner, $1.file.path) }) else { continue }
            if !first.file.isToolData { tally.keep(path: first.file.path, size: first.file.size) }
        }
        tally.countLinkedFiles()
        // The large ones are looked at once more: one can be gone or have another size.
        return tally.report(of: root, base: base, items: items, checksLargeFiles: true)
    }

    /// Takes in a later scan, which knows better.
    mutating func add(_ other: DiskIndex, root: String) {
        let key = Self.key(root), shownElsewhere = folders[key]?.shownElsewhere
        folders.merge(other.folders) { $1 }
        if let shownElsewhere { folders[key]?.shownElsewhere = shownElsewhere }
        largeFiles.removeAll { $0.path.isBelow(root) }
        largeFiles += other.largeFiles
        sharedFiles = sharedFiles.compactMap { names in
            let outside = names.filter { !$0.path.isBelow(root) }
            return outside.isEmpty ? nil : outside
        } + other.sharedFiles
    }

    /// What was moved, and every folder around it, is scanned when it is asked for the next time.
    mutating func forget(_ paths: [String]) {
        guard !folders.isEmpty else { return }
        let paths = Set(paths)
        for folder in Set(paths.flatMap(\.pathAndFolders)).union(["/"]) { folders[Self.key(folder)] = nil }
        // Asked once for each file, as one clean-up can move thousands of folders.
        func isGone(_ path: String) -> Bool { path.pathAndFolders.contains(where: paths.contains) }
        largeFiles.removeAll { isGone($0.path) }
        sharedFiles = sharedFiles.map { $0.filter { !isGone($0.path) } }.filter { !$0.isEmpty }
    }
}

/// Scans folders, and remembers what a scan came through until it is told to start afresh.
public final class DiskMemory: Sendable {
    private struct State {
        var index = DiskIndex()
        /// Goes up when something is forgotten, as a scan that runs meanwhile may have seen the old state.
        var changes = 0
        var since = ContinuousClock.now
    }

    /// Other programs write files too, so sizes are not kept for longer.
    static let lifetime = Duration.seconds(600)

    private let scanner: DiskScanner
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(scanner: DiskScanner = DiskScanner()) { self.scanner = scanner }

    public func report(of folder: URL) async throws -> DiskReport {
        let start = ContinuousClock.now
        let (index, changes) = state.withLock { state in
            if start - state.since > Self.lifetime { state.index = DiskIndex() }
            return (state.index, state.changes)
        }
        if let known = await scanner.report(of: folder, from: index) { return known }
        let scan = try await scanner.scan(folder)
        state.withLock { state in
            guard state.changes == changes else { return }
            // The oldest part decides how long all of it is kept.
            if state.index.folders.isEmpty { state.since = start }
            state.index.add(scan.index, root: folder.path)
        }
        return scan.report
    }

    public func forget(_ paths: [String]) {
        state.withLock { state in
            state.changes += 1
            state.index.forget(paths)
        }
    }

    public func forgetAll() {
        state.withLock { state in
            state.changes += 1
            state.index = DiskIndex()
        }
    }
}
