// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct DiskScannerTests {
    private let sandbox: Sandbox
    private let folder: URL

    init() throws {
        sandbox = try Sandbox()
        folder = sandbox.home.appending(path: "Projects")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func scan(_ folder: URL? = nil) async throws -> DiskReport {
        try await DiskScanner(home: sandbox.home.path).report(of: folder ?? self.folder)
    }

    private func sizes(_ report: DiskReport) -> [String: Int64] {
        Dictionary(uniqueKeysWithValues: report.entries.map { ($0.name, $0.size) })
    }

    @Test func measuresEverythingInside() async throws {
        let deep = try sandbox.file("Projects/Tên có dấu/.hidden/a/b/deep.bin", bytes: 300_000)
        // More than one read of the folder can list at once.
        for index in 0..<3_000 { try sandbox.file("Projects/many/file with a rather long name \(index)", bytes: 1) }
        let plain = try sandbox.file("Projects/plain.bin", bytes: 20_000)
        try sandbox.file("Projects/empty", bytes: 0)

        let report = try await scan()

        #expect(report.path == folder.path)
        #expect(report.scanStatus == .complete)
        #expect(sizes(report) == [
            "Tên có dấu": FileSize.allocated(at: deep), "many": FileSize.allocated(at: folder.appending(path: "many")),
            "plain.bin": FileSize.allocated(at: plain), "empty": 0,
        ])
        #expect(report.totalSize == FileSize.allocated(at: folder))
        #expect(Set(report.entries.filter(\.isDir).map(\.name)) == ["Tên có dấu", "many"])
        #expect(report.entries.allSatisfy { $0.path == folder.path + "/" + $0.name && $0.stamp.matches($0.path) })
    }

    @Test func countsAFileWithTwoNamesOnceAndInTheSameFolderEachTime() async throws {
        let file = try sandbox.file("Projects/b/file", bytes: 2_000_000)
        for name in ["a", "c"] {
            let other = folder.appending(path: name)
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
            try FileManager.default.linkItem(at: file, to: other.appending(path: "file"))
        }
        let size = FileSize.allocated(at: file)
        for _ in 0..<5 {
            let report = try await scan()
            #expect(sizes(report) == ["a": size, "b": 0, "c": 0])
            #expect(report.totalSize == size)
            #expect(report.largeFiles.map(\.path) == [folder.path + "/a/file"])
        }
    }

    @Test func followsOnlyALinkThatWasChosen() async throws {
        try sandbox.file("Elsewhere/big.bin", bytes: 300_000)
        let elsewhere = sandbox.home.appending(path: "Elsewhere"), link = folder.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)

        let around = try await scan()
        #expect(around.entries.map(\.isDir) == [false])
        #expect(around.totalSize < 300_000)

        let through = try await scan(link)
        #expect(through.path == link.path)
        #expect(through.entries.map(\.path) == [link.path + "/big.bin"])
        #expect(through.totalSize >= 300_000)
    }

    @Test func saysWhatCouldNotBeRead() async throws {
        try sandbox.file("Projects/closed/a", bytes: 5_000)
        try sandbox.file("Projects/half/open", bytes: 5_000)
        try sandbox.file("Projects/half/closed/a", bytes: 5_000)
        try sandbox.file("Projects/fine/a", bytes: 5_000)
        let closed = ["closed", "half/closed"].map { folder.appending(path: $0).path }
        for path in closed { try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path) }
        defer { for path in closed { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) } }

        let report = try await scan()

        let status = Dictionary(uniqueKeysWithValues: report.entries.map { ($0.name, $0.scanStatus) })
        #expect(status == ["closed": .unavailable, "half": .partial, "fine": .complete])
        #expect(try #require(sizes(report)["half"]) >= 5_000)
        #expect(report.scanStatus == .partial)
        await #expect(throws: (any Error).self) { try await scan(folder.appending(path: "closed")) }
        await #expect(throws: (any Error).self) { try await scan(folder.appending(path: "missing")) }
    }

    /// The user can move a large file to the Trash, so files that only work together are not on the list.
    @Test func leavesFilesOfToolsOutOfTheLargeOnes() async throws {
        for path in ["app/.git/objects/pack/a.pack", "app/node_modules/tool/tool.node", "app/.venv/lib/torch.dylib", "app/film.mov", "top.iso"] {
            try sandbox.file("Projects/" + path, bytes: 2_000_000)
        }
        try sandbox.file("Projects/small.txt", bytes: 5_000)
        try sandbox.file(".Trash/old.iso", bytes: 2_000_000)
        try sandbox.file(".models/model.gguf", bytes: 2_000_000)
        try sandbox.file(".git/objects/pack/dotfiles.pack", bytes: 2_000_000)

        #expect(Set(try await scan().largeFiles.map(\.name)) == ["film.mov", "top.iso"])
        #expect(Set(try await scan(sandbox.home).largeFiles.map(\.name)) == ["film.mov", "top.iso", "model.gguf"])
        #expect(try await scan(folder.appending(path: "app/.git")).largeFiles.isEmpty)
        #expect(try await scan(folder.appending(path: "app/.git")).totalSize >= 2_000_000)
    }

    /// Some file systems leave sizes out of a listing. Asking for one item has to give the same.
    @Test func anItemAskedForOnItsOwnIsTheSameAsInTheListing() throws {
        let file = try sandbox.file("Projects/a.bin", bytes: 300_000)
        try FileManager.default.linkItem(at: file, to: folder.appending(path: "b.bin"))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: file)
        try sandbox.file("Projects/inside/c", bytes: 1)
        let opened = open(folder.path, O_RDONLY)
        defer { close(opened) }
        var count = 0
        try FolderReader().read(folder.path, flags: 0) { item in
            #expect(FolderReader.ask(item.name, in: opened).map { $0.isFolder ? .init(name: $0.name, isFolder: true, volume: $0.volume, number: $0.number) : $0 } == item)
            count += 1
        }
        #expect(count == 4)
        #expect(FolderReader.ask("missing", in: opened) == nil)
    }

    @Test func listsTheLargestFilesOnly() async throws {
        for index in 0..<25 { try sandbox.file("Projects/\(index % 3)/\(index)", bytes: 2_000_000 + index * 100_000) }
        let files = try await DiskScanner(home: sandbox.home.path, largeFileCount: 20).report(of: folder).largeFilesBySize
        let names = (5..<25).reversed().map { "\($0)" }
        #expect(files.map(\.name) == names)
    }

    @Test func aCancelledScanGivesNothing() async throws {
        try sandbox.file("Projects/a/b", bytes: 5_000)
        let task = Task { [folder] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await DiskScanner().report(of: folder)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
