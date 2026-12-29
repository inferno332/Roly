// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The subset of `mo status --json` the app uses. Collectors can fail
/// independently, so every section is optional.
public struct SystemStatus: Decodable, Sendable {
    public struct Process: Decodable, Sendable, Identifiable {
        public let pid: Int
        public let name: String
        public let cpu: Double
        public let memoryBytes: Int64?
        public var id: Int { pid }
    }

    public struct Thermal: Decodable, Sendable {
        public let cpuTemp: Double?
        public let gpuTemp: Double?
        public let fanSpeed: Int?
        public let fanCount: Int?
        public let systemPower: Double?
    }
    public struct Battery: Decodable, Sendable {
        public let health: String?
        public let cycleCount: Int?
        public let capacity: Int?
    }
    public struct Device: Decodable, Sendable {
        public let name: String
        public let connected: Bool
        public let battery: String?
    }

    public let uptime: String?
    public let healthScore: Int?
    public let healthScoreMsg: String?
    public let topProcesses: [Process]?
    public let thermal: Thermal?
    public let batteries: [Battery]?
    public let bluetooth: [Device]?
}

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

public enum MoleJSON {
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}
