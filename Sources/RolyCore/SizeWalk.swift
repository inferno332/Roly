// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// Measures several files and folders with a few threads that share all folders still to read,
/// so one large cache does not keep a single thread busy while the others have nothing to do.
final class SizeWalk: @unchecked Sendable {
    private struct Root {
        let path: String
        var volume: dev_t = 0
        var size: Int64 = 0
        /// Folders that are waiting or being read.
        var open = 0
        /// A file with several names takes its space once.
        var linked: Set<UInt64> = []
    }
    private struct Folder { let path: String, root: Int }

    private let changed = NSCondition()
    private var roots: [Root]
    private var waiting: [Folder] = []
    private var reading = 0
    private var stopped = false

    init(_ paths: [String]) { roots = paths.map { Root(path: $0) } }

    /// Calls `report` from any of the threads as soon as an item is measured, and returns when all are.
    /// After `stop` it reports nothing more, so no size is counted halfway.
    func run(threads: Int, report: @escaping @Sendable (_ index: Int, _ size: Int64) -> Void) {
        // The first ones last, because the newest folder is read first.
        for index in roots.indices.reversed() {
            var info = stat()
            guard lstat(roots[index].path, &info) == 0 else { report(index, 0); continue }
            guard info.st_mode & S_IFMT == S_IFDIR else { report(index, Int64(info.st_blocks) * 512); continue }
            (roots[index].volume, roots[index].open) = (info.st_dev, 1)
            waiting.append(Folder(path: roots[index].path, root: index))
        }
        DispatchQueue.concurrentPerform(iterations: threads) { _ in
            FolderReader.withoutDownloads { work(report) }
        }
    }

    func stop() {
        changed.withLock {
            stopped = true
            changed.broadcast()
        }
    }

    private func work(_ report: (Int, Int64) -> Void) {
        let reader = FolderReader()
        while let (folder, volume) = next() {
            var inside: [Folder] = [], size: Int64 = 0, linked: [(number: UInt64, size: Int64)] = []
            // What cannot be read counts as nothing.
            _ = try? reader.read(folder.path, flags: O_DIRECTORY | O_NOFOLLOW, volumes: [volume]) { item in
                if item.isFolder {
                    if !item.isOnlineOnly { inside.append(Folder(path: folder.path + "/" + item.name, root: folder.root)) }
                } else if item.names > 1 {
                    linked.append((item.number, item.size))
                } else {
                    size += item.size
                }
            }
            if let total = finish(folder, size: size, linked: linked, inside: inside) { report(folder.root, total) }
        }
    }

    /// Waits while other threads may still find folders. Nil when all are read.
    private func next() -> (Folder, dev_t)? {
        changed.withLock {
            while waiting.isEmpty, reading > 0, !stopped { changed.wait() }
            guard !stopped, let folder = waiting.popLast() else { return nil }
            reading += 1
            return (folder, roots[folder.root].volume)
        }
    }

    /// The size of the whole item when this was its last folder.
    private func finish(_ folder: Folder, size: Int64, linked: [(number: UInt64, size: Int64)], inside: [Folder]) -> Int64? {
        changed.withLock {
            reading -= 1
            waiting += inside
            roots[folder.root].size += size
            for file in linked where roots[folder.root].linked.insert(file.number).inserted { roots[folder.root].size += file.size }
            roots[folder.root].open += inside.count - 1
            if inside.count > 1 || reading == 0 { changed.broadcast() } else if inside.count == 1 { changed.signal() }
            guard roots[folder.root].open == 0, !stopped else { return nil }
            roots[folder.root].linked = []
            return roots[folder.root].size
        }
    }
}
