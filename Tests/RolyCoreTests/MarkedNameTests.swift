// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
@testable import RolyCore

/// A name can start with a mark that Swift joins with the slash before it to one character.
struct MarkedNameTests {
    static let names = ["\u{FE0F}film", "\u{301}film", "\u{200D}"]

    @Test(arguments: names) func leavesTheDiskMapOnceItMoved(_ name: String) {
        let entries = ["/a/folder", "/a/other"].map { DiskReport.Entry(path: $0, size: 100, isDir: true) }
        let large = [DiskReport.Entry(path: "/a/folder/" + name, size: 60)]
        let report = DiskReport(path: "/a", entries: entries, largeFiles: large, totalSize: 200, scanStatus: .complete)

        let left = report.removing([("/a/folder/" + name, 60)])
        #expect(left?.largeFiles.isEmpty == true && left?.totalSize == 140)
        #expect(left?.entries.map(\.size) == [40, 100])
        #expect(report.removing([("/a/" + name, 60)])?.totalSize == 140)
    }

    @Test(arguments: names) func leavesTheSelectionWithItsFolder(_ name: String) {
        var selection = DiskSelection()
        selection.toggle(.init(path: "/a/folder/" + name, size: 1))
        selection.toggle(.init(path: "/a/folder 2", size: 1))
        selection.remove(under: ["/a/folder"])
        #expect(selection.paths == ["/a/folder 2"])
    }

    @Test(arguments: names) func belongsToTheOpenAppAroundIt(_ name: String) {
        let apps = OpenApps([.init(bundleID: "com.acme.app", name: "Acme", canQuit: true)])
        let request = RemovalRequest(path: "/u/Library/Caches/com.acme.app/" + name, size: 1, purpose: .cache)
        #expect(apps.owner(of: request)?.name == "Acme")
    }
}
