// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum ScanStatus: Sendable {
    case complete, partial, unavailable
}

/// What `DiskScanner` found in a folder.
public struct DiskReport: Sendable {
    public struct Entry: Equatable, Sendable, Identifiable {
        public let name: String
        public let path: String
        public let size: Int64
        public let isDir: Bool
        public let scanStatus: ScanStatus
        /// What was at the path when the scan came in. The move is refused when it differs later.
        let stamp: FileStamp
        public var id: String { path }
        public var removal: RemovalRequest { .init(path: path, size: size, purpose: .userFile, stamp: stamp) }

        init(path: String, size: Int64, isDir: Bool = false, scanStatus: ScanStatus = .complete, stamp: FileStamp? = nil) {
            (self.path, self.size, self.isDir, self.scanStatus) = (path, size, isDir, scanStatus)
            name = (path as NSString).lastPathComponent
            self.stamp = stamp ?? FileStamp(path: path)
        }
    }

    public let path: String
    public let entries: [Entry]
    public let largeFiles: [Entry]
    public let totalSize: Int64
    public let scanStatus: ScanStatus

    public var entriesBySize: [Entry] { entries.sorted { $0.size > $1.size } }
    public var largeFilesBySize: [Entry] { largeFiles.sorted { $0.size > $1.size } }
}
