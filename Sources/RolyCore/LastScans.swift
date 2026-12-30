// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// What the last scan of a few folders found, to look at while the next one runs.
public struct LastScans: Codable, Sendable {
    private struct Entry: Codable {
        let path: String, size: Int64
        var isFolder = false, isPartial = false, isUnread = false
    }
    private struct Scan: Codable {
        let path: String, date: Date, total: Int64, isPartial: Bool
        let entries: [Entry], largeFiles: [Entry]
    }

    static let limit = 5
    /// A folder with more items is left out, to keep the file small.
    static let mostEntries = 2_000
    /// The newest first.
    private var scans: [Scan] = []

    public init() {}

    public mutating func record(_ report: DiskReport, date: Date = .now) {
        scans.removeAll { $0.path == report.path }
        guard report.entries.count <= Self.mostEntries else { return }
        func saved(_ entry: DiskReport.Entry) -> Entry {
            Entry(path: entry.path, size: entry.size, isFolder: entry.isDir, isPartial: entry.scanStatus == .partial, isUnread: entry.scanStatus == .unavailable)
        }
        scans.insert(Scan(path: report.path, date: date, total: report.totalSize, isPartial: report.scanStatus != .complete,
                          entries: report.entries.map(saved), largeFiles: report.largeFiles.map(saved)), at: 0)
        scans = Array(scans.prefix(Self.limit))
    }

    /// Only to look at. Its entries carry an empty stamp, so nothing in it can be moved.
    public func report(of path: String) -> (report: DiskReport, date: Date)? {
        guard let scan = scans.first(where: { $0.path == path }) else { return nil }
        func entry(_ saved: Entry) -> DiskReport.Entry {
            .init(path: saved.path, size: saved.size, isDir: saved.isFolder,
                  scanStatus: saved.isUnread ? .unavailable : saved.isPartial ? .partial : .complete, stamp: FileStamp(stat()))
        }
        let report = DiskReport(path: path, entries: scan.entries.map(entry), largeFiles: scan.largeFiles.map(entry), totalSize: scan.total,
                                scanStatus: scan.isPartial ? .partial : .complete)
        return (report, scan.date)
    }
}
