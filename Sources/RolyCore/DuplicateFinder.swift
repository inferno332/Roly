// SPDX-License-Identifier: GPL-3.0-or-later
import CryptoKit
import Foundation

/// Finds files with exactly the same content. One copy of each is kept and
/// reported apart, so the caller can make sure it is never offered for removal.
/// Copies that share their space on the disk with that one are left out: removing them frees nothing.
public struct DuplicateFinder: Sendable {
    public struct Result: Sendable {
        public var items: [CleanItem] = []
        public var kept: Set<String> = []
    }

    /// `size` is the space used on disk, which is less than the length for a file with holes.
    private struct File { let path: String; let size: Int64; let created: Double; let stamp: FileStamp }
    /// Enough to tell most files apart without reading them whole.
    private static let start = 64 << 10

    private let home: String
    public init(home: String = URL.homeDirectory.path) { self.home = PathGuard.canonical(home) ?? home }

    /// Looks among `paths`, which `PersonalFiles` lists.
    public func scan(_ paths: [String]) async -> Result { await group(paths) }

    func group(_ paths: [String]) async -> Result {
        var bySize: [Int64: [File]] = [:], seen = Set<UInt64>()
        for path in paths {
            var info = stat()
            // The stamp is taken before the content is read, so a later change shows.
            // Hard links are one file. Reading a file that lives only in
            // iCloud would download it.
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0,
                  info.st_flags & UInt32(SF_DATALESS) == 0, seen.insert(info.st_ino).inserted else { continue }
            bySize[info.st_size, default: []].append(
                .init(path: path, size: Int64(info.st_blocks) * 512, created: Double(info.st_birthtimespec.tv_sec), stamp: FileStamp(info)))
        }
        var result = Result()
        let sameSize = bySize.values.filter { $0.count > 1 && !Self.shareSpace($0) }
        // Only files that start the same are read to the end.
        for copies in await Self.alike(Self.alike(sameSize, upTo: Self.start)) {
            let sorted = copies.sorted { ($0.created, $0.path) < ($1.created, $1.path) }
            let clone = Self.cloneID(sorted[0].path)
            let extra = sorted.dropFirst().map { (file: $0, clone: Self.cloneID($0.path)) }.filter { clone == nil || $0.clone != clone }
            guard !extra.isEmpty else { continue }
            // Extra copies can share their space with each other. The first of them counts it for all.
            var counted = Set<UInt64>()
            let original = sorted[0].path, kept = KeptCopy(path: original, stamp: sorted[0].stamp)
            result.kept.insert(original)
            let shown = original.hasPrefix(home) ? "~" + original.dropFirst(home.count) : original
            result.items += extra.map { file, clone in
                let size = clone.map { counted.insert($0).inserted } == false ? 0 : file.size
                return CleanItem(category: .duplicate, title: String(localized: "\((file.path as NSString).lastPathComponent), same as \(shown)"),
                                 location: file.path, requests: [.init(path: file.path, size: size, purpose: .userFile, stamp: file.stamp, kept: [kept])])
            }
        }
        if Task.isCancelled { return Result() }
        result.items.sort { $0.size > $1.size }
        return result
    }

    /// The same for a file and the copies that Finder or `cp -c` made of it on APFS, until one of them changes.
    /// Nil when the disk does not have this, or when macOS does not tell.
    static func cloneID(_ path: String) -> UInt64? {
        var wanted = attrlist()
        wanted.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        wanted.forkattr = attrgroup_t(ATTR_CMNEXT_CLONEID)
        // The length, the set of attributes that follow, and the number.
        let start = MemoryLayout<UInt32>.size + MemoryLayout<attribute_set_t>.size
        var buffer = [UInt8](repeating: 0, count: start + MemoryLayout<UInt64>.size)
        guard getattrlist(path, &wanted, &buffer, buffer.count, UInt32(FSOPT_NOFOLLOW | FSOPT_ATTR_CMN_EXTENDED)) == 0 else { return nil }
        return buffer.withUnsafeBytes { bytes in
            let returned = bytes.loadUnaligned(fromByteOffset: MemoryLayout<UInt32>.size, as: attribute_set_t.self)
            guard returned.forkattr & attrgroup_t(ATTR_CMNEXT_CLONEID) != 0 else { return nil }
            let id = bytes.loadUnaligned(fromByteOffset: start, as: UInt64.self)
            return id == 0 ? nil : id
        }
    }

    /// None of them would be offered, whatever is in them, so they need not be read.
    private static func shareSpace(_ files: [File]) -> Bool {
        guard let clone = cloneID(files[0].path) else { return false }
        return files.dropFirst().allSatisfy { cloneID($0.path) == clone }
    }

    /// Splits each group into files with the same content, up to `limit` bytes. A file without another like it is left out.
    private static func alike(_ groups: [[File]], upTo limit: Int = .max) async -> [[File]] {
        let files = groups.enumerated().flatMap { group, files in files.map { (group: group, file: $0) } }
        let digests = await files.concurrentMap { digest($0.file.path, upTo: limit) }
        var same: [Int: [SHA256.Digest: [File]]] = [:]
        for (found, digest) in zip(files, digests) {
            if let digest { same[found.group, default: [:]][digest, default: []].append(found.file) }
        }
        return same.values.flatMap(\.values).filter { $0.count > 1 }
    }

    /// Nil when the file cannot be read or the search was cancelled.
    private static func digest(_ path: String, upTo limit: Int) -> SHA256.Digest? {
        guard !Task.isCancelled, let file = try? FileHandle(forReadingFrom: URL(filePath: path)) else { return nil }
        defer { try? file.close() }
        var hash = SHA256(), left = limit
        do {
            while try autoreleasepool(invoking: {
                guard left > 0, let part = try file.read(upToCount: min(left, 4 << 20)), !part.isEmpty else { return false }
                hash.update(data: part)
                left -= part.count
                return !Task.isCancelled
            }) {}
        } catch { return nil }
        return Task.isCancelled ? nil : hash.finalize()
    }
}
