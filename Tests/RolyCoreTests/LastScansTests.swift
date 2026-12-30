// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct LastScansTests {
    private func report(_ path: String, count: Int = 1) -> DiskReport {
        let entries = (0..<count).map { DiskReport.Entry(path: "\(path)/\($0)", size: Int64($0), isDir: true, scanStatus: .partial) }
        return DiskReport(path: path, entries: entries, largeFiles: [.init(path: path + "/a/film.mov", size: 7)], totalSize: 9, scanStatus: .partial)
    }

    @Test func comesBackAsItWasButCannotMove() throws {
        let file = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)")
        try Data("a".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let folder = file.deletingLastPathComponent().path, date = Date(timeIntervalSince1970: 1_000)
        var scans = LastScans()
        scans.record(DiskReport(path: folder, entries: [.init(path: file.path, size: 5)], largeFiles: [], totalSize: 5, scanStatus: .complete), date: date)
        scans.record(report("/b"), date: date)

        let read = try JSONDecoder().decode(LastScans.self, from: JSONEncoder().encode(scans))
        let known = try #require(read.report(of: folder))
        #expect(known.date == date && known.report.totalSize == 5 && known.report.entries.map(\.path) == [file.path])
        #expect(!known.report.entries[0].stamp.matches(file.path))
        let other = try #require(read.report(of: "/b")).report
        #expect(other.entries.map(\.scanStatus) == [.partial] && other.entries[0].isDir && other.largeFiles.map(\.size) == [7])
        #expect(read.report(of: "/c") == nil)
    }

    @Test func keepsAFewSmallOnes() {
        var scans = LastScans()
        for index in 0...LastScans.limit { scans.record(report("/\(index)")) }
        #expect(scans.report(of: "/0") == nil && scans.report(of: "/1") != nil)
        scans.record(report("/1", count: LastScans.mostEntries + 1))
        #expect(scans.report(of: "/1") == nil, "The older one would be shown as the last")
    }
}
