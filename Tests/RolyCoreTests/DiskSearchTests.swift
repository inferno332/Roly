// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
@testable import RolyCore

struct DiskSearchTests {
    private func report(_ folder: String, _ paths: [String]) -> DiskReport {
        let entries = paths.map { DiskReport.Entry(path: $0, size: 1) }
        return DiskReport(path: folder, entries: entries, largeFiles: entries, totalSize: 1, scanStatus: .complete)
    }

    private func found(_ query: String, in report: DiskReport) -> [String] { report.matching(query, in: report.entries).map(\.name) }

    @Test func ignoresCaseAndAccents() {
        let report = report("/a", ["/a/Báo cáo.pdf", "/a/Movies", "/a/note.txt"])
        #expect(found("bao CAO", in: report) == ["Báo cáo.pdf"])
        #expect(found("mov", in: report) == ["Movies"])
        #expect(found("zip", in: report).isEmpty)
    }

    @Test func listsEverythingWithoutText() {
        let report = report("/a", ["/a/one", "/a/two"])
        #expect(found("", in: report).count == 2)
        #expect(found("  ", in: report).count == 2)
    }

    /// A large file can lie many folders down.
    @Test func findsTheFoldersBetween() {
        let report = report("/a/movies", ["/a/movies/trip/clip.mov", "/a/movies/other/film.mov"])
        #expect(found("trip", in: report) == ["clip.mov"])
        #expect(found("trip/cl", in: report) == ["clip.mov"])
        #expect(found("movies", in: report).isEmpty)
    }

    @Test func knowsTheWholeDisk() {
        #expect(found("app", in: report("/", ["/Applications", "/Users"])) == ["Applications"])
    }
}
