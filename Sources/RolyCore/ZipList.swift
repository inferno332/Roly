// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import zlib

/// The files a zip archive holds, read from the list at its end. Nothing is unpacked.
struct ZipList: Sendable {
    struct Entry: Equatable, Sendable {
        let path: String
        let size: UInt64
        /// CRC-32 of the content.
        let checksum: UInt64
        /// Finder writes only the lower half of a size from 4 GB on.
        var isCut = false

        func hasSize(_ length: off_t) -> Bool {
            let length = UInt64(max(length, 0))
            return length == size || (isCut && length & 0xFFFF_FFFF == size)
        }
    }

    /// Without folders, and without what macOS adds and does not unpack as a file.
    let files: [Entry]

    /// An archive with a longer list is left out, because each file would have to be looked at.
    private static let mostFiles = 10_000
    private static let longestList: UInt64 = 4 << 20

    /// Nil when the file is no archive that can be read, or holds no files.
    init?(_ archive: URL) {
        guard let file = try? FileHandle(forReadingFrom: archive) else { return nil }
        defer { try? file.close() }
        guard let list = try? Self.list(in: file), let files = Self.files(in: list), !files.isEmpty else { return nil }
        self.files = files
    }

    /// The list ends where the end record starts. The place that is written in the record is wrong in Finder's large archives.
    private static func list(in file: FileHandle) throws -> [UInt8]? {
        let record: UInt64 = 22, longestComment: UInt64 = 0xFFFF
        let length = try file.seekToEnd()
        guard length >= record else { return nil }
        let start = length - min(length, record + longestComment)
        let tail = try bytes(in: file, at: start, count: length - start)
        guard let end = (0...tail.count - Int(record)).reversed().first(where: {
            tail.number(at: $0, 4) == 0x0605_4B50 && tail.number(at: $0 + 20, 2) == UInt64(tail.count - $0) - record
        }), var size = tail.number(at: end + 12, 4) else { return nil }
        var listEnd = start + UInt64(end)
        // Large archives have a second record, and before this one the place where it starts.
        if tail.number(at: end - 20, 4) == 0x0706_4B50, let place = tail.number(at: end - 12, 8), place < listEnd {
            let long = try bytes(in: file, at: place, count: min(56, listEnd - place))
            guard long.number(at: 0, 4) == 0x0606_4B50, let longSize = long.number(at: 40, 8) else { return nil }
            (size, listEnd) = (longSize, place)
        }
        guard size <= longestList, size <= listEnd else { return nil }
        return try bytes(in: file, at: listEnd - size, count: size)
    }

    private static func bytes(in file: FileHandle, at offset: UInt64, count: UInt64) throws -> [UInt8] {
        try file.seek(toOffset: offset)
        return [UInt8](try file.read(upToCount: Int(count)) ?? Data())
    }

    /// Nil when any part is not as expected: half a list proves nothing.
    private static func files(in list: [UInt8]) -> [Entry]? {
        var files: [Entry] = [], at = 0
        while at < list.count {
            guard list.number(at: at, 4) == 0x0201_4B50, let checksum = list.number(at: at + 16, 4), let size = list.number(at: at + 24, 4),
                  let nameLength = list.number(at: at + 28, 2), let extraLength = list.number(at: at + 30, 2),
                  let commentLength = list.number(at: at + 32, 2) else { return nil }
            let name = at + 46, extra = name + Int(nameLength), comment = extra + Int(extraLength)
            at = comment + Int(commentLength)
            guard at <= list.count, let path = String(bytes: list[name..<extra], encoding: .utf8), !path.contains("\0") else { return nil }
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            // Such a name leads out of the folder.
            guard parts.first != "", !parts.contains("..") else { return nil }
            if parts.last == "" || parts[0] == "__MACOSX" || parts.last == ".DS_Store" || parts.last?.hasPrefix("._") == true { continue }
            guard files.count < mostFiles else { return nil }
            let long = size == 0xFFFF_FFFF ? longSize(in: list[extra..<comment]) : nil
            files.append(.init(path: path, size: long ?? size, checksum: checksum, isCut: long == nil))
        }
        return files
    }

    /// The size of a file from 4 GB on, which other tools than Finder write among the extra fields.
    private static func longSize(in extra: ArraySlice<UInt8>) -> UInt64? {
        let extra = Array(extra)
        var at = 0
        while let kind = extra.number(at: at, 2), let length = extra.number(at: at + 2, 2) {
            if kind == 1, length >= 8 { return extra.number(at: at + 4, 8) }
            at += 4 + Int(length)
        }
        return nil
    }
}

extension ZipList {
    /// The files that came out of `archive`, when every one of them is still beside it with the content it has in the archive.
    /// Finder unpacks a single item beside the archive, and several into a folder with the archive's name.
    func copies(beside archive: URL) -> [KeptCopy]? {
        let folder = archive.deletingLastPathComponent().path
        return copies(in: folder) ?? copies(in: folder + "/" + archive.deletingPathExtension().lastPathComponent)
    }

    private func copies(in folder: String) -> [KeptCopy]? {
        var copies: [KeptCopy] = []
        for file in files {
            let path = folder + "/" + file.path
            var info = stat()
            guard lstat(path, &info) == 0, [S_IFREG, S_IFLNK].contains(info.st_mode & S_IFMT), info.st_flags & UInt32(SF_DATALESS) == 0,
                  file.hasSize(info.st_size) else { return nil }
            // As the other searches name it: the archive can write it in other letters, and the folder can be a link.
            guard let place = info.st_mode & S_IFMT == S_IFLNK ? PathGuard.place(of: path) : PathGuard.canonical(path) else { return nil }
            copies.append(.init(path: place, stamp: FileStamp(info)))
        }
        // Read only when all the names and sizes fit. Another version of a file can have the same of both.
        return zip(files, copies).allSatisfy { $0.checksum == Self.checksum(of: $1.path) } ? copies : nil
    }

    /// Nil when it cannot be read or the search was cancelled. Of a link, an archive holds the path it leads to.
    private static func checksum(of path: String) -> UInt64? {
        if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) { return UInt64(add(Data(target.utf8), to: 0)) }
        guard let file = try? FileHandle(forReadingFrom: URL(filePath: path)) else { return nil }
        defer { try? file.close() }
        var sum: UInt = 0
        do {
            while try autoreleasepool(invoking: {
                guard !Task.isCancelled, let part = try file.read(upToCount: 4 << 20), !part.isEmpty else { return false }
                sum = add(part, to: sum)
                return true
            }) {}
        } catch { return nil }
        return Task.isCancelled ? nil : UInt64(sum)
    }

    private static func add(_ part: Data, to sum: UInt) -> UInt {
        part.withUnsafeBytes { crc32(sum, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count)) }
    }
}

private extension [UInt8] {
    /// A number of `length` bytes, the lowest first. Nil when it is not all there.
    func number(at offset: Int, _ length: Int) -> UInt64? {
        guard offset >= 0, offset + length <= count else { return nil }
        return self[offset..<offset + length].reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }
}
