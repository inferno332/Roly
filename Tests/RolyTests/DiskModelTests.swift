// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

/// Lists a folder the way Mole does.
@Sendable private func list(_ folder: URL) throws -> DiskReport {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
    let entries = files.map { file -> [String: Any] in
        let isFolder = (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        return ["name": file.lastPathComponent, "path": file.path, "size": 100, "is_dir": isFolder]
    }
    let report: [String: Any] = ["path": folder.path, "entries": entries, "total_size": 100 * files.count, "scan_status": "complete"]
    return try MoleJSON.decode(DiskReport.self, from: JSONSerialization.data(withJSONObject: report))
}

@MainActor
struct DiskModelTests {
    private func scanned(_ home: TestHome, _ folder: String = "Documents") async -> DiskModel {
        let model = DiskModel(folder: home.support) { try list($0) }
        model.start(at: home.home.appending(path: folder))
        await wait { !model.isScanning }
        return model
    }

    private func entry(_ name: String, in model: DiskModel) throws -> DiskReport.Entry {
        try #require(model.entries.first { $0.name == name })
    }

    @Test func movesOnlyWhatWasPicked() async throws {
        try await TestHome.run { home in
            let old = try home.file("Documents/old.mov"), other = try home.file("Documents/other.mov")
            let model = await scanned(home)
            #expect(model.selection.isEmpty)

            model.toggle(try entry("old.mov", in: model))
            await model.trash(model.selection.toMove, using: home.history)

            #expect(!home.exists(old) && home.exists(other))
            #expect(model.result?.moved.count == 1)
            #expect(model.selection.isEmpty)
            #expect(model.entries.map(\.name) == ["other.mov"])
            #expect(model.report?.totalSize == 100)
        }
    }

    @Test func aFolderScannedThroughALinkLosesWhatMoved() async throws {
        try await TestHome.run { home in
            let old = try home.file("Real/old.mov")
            try home.file("Real/other.mov")
            let link = home.home.appending(path: "Linked")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.home.appending(path: "Real"))
            // Mole lists a folder by the path it was given.
            let model = DiskModel(folder: home.support) { folder in
                let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                let entries = names.map { ["name": $0, "path": folder.path + "/" + $0, "size": 100, "is_dir": false] as [String: Any] }
                let report: [String: Any] = ["path": folder.path, "entries": entries, "total_size": 100 * names.count, "scan_status": "complete"]
                return try MoleJSON.decode(DiskReport.self, from: JSONSerialization.data(withJSONObject: report))
            }
            model.start(at: link)
            await wait { !model.isScanning }

            model.toggle(try entry("old.mov", in: model))
            await model.trash(model.selection.toMove, using: home.history)

            #expect(!home.exists(old))
            #expect(model.entries.map(\.name) == ["other.mov"])
            #expect(model.report?.totalSize == 100)
        }
    }

    @Test func keepsAFileThatChangedAfterTheScan() async throws {
        try await TestHome.run { home in
            let file = try home.file("Documents/film.mov")
            let model = await scanned(home)
            model.toggle(try entry("film.mov", in: model))
            try home.file("Documents/film.mov", "a new export")

            await model.trash(model.selection.toMove, using: home.history)

            #expect(home.exists(file))
            #expect(model.result?.failures.map(\.kind) == [.changed])
            #expect(home.history.batches.isEmpty)
            // Still on the list and picked, so the user sees which one it was.
            #expect(model.selection.paths == [file.path])
        }
    }

    @Test func movesAChangedFileAfterANewScan() async throws {
        try await TestHome.run { home in
            let file = try home.file("Documents/film.mov")
            let model = await scanned(home)
            try home.file("Documents/film.mov", "a new export")
            model.rescan()
            await wait { !model.isScanning }

            model.toggle(try entry("film.mov", in: model))
            await model.trash(model.selection.toMove, using: home.history)

            #expect(!home.exists(file))
        }
    }

    @Test func keepsAFolderThatWasReplacedButMovesOneThatWasWrittenTo() async throws {
        try await TestHome.run { home in
            try home.file("Documents/replaced/a")
            try home.file("Documents/written/a")
            let model = await scanned(home)
            for name in ["replaced", "written"] { model.toggle(try entry(name, in: model)) }
            // Keeps the old folder, so its number cannot be given out again.
            let folder = home.home.appending(path: "Documents/replaced")
            try FileManager.default.moveItem(at: folder, to: home.root.appending(path: "aside"))
            try home.file("Documents/replaced/b")
            try home.file("Documents/written/b")

            await model.trash(model.selection.toMove, using: home.history)

            #expect(home.exists(folder))
            #expect(!home.exists(home.home.appending(path: "Documents/written")))
            #expect(model.result?.failures.map(\.path) == [folder.path])
        }
    }

    /// The list is not scanned again after a move, so what is left must still know what the scan found.
    @Test func stillNoticesChangesAfterAnEarlierMove() async throws {
        try await TestHome.run { home in
            try home.file("Documents/one.mov")
            let two = try home.file("Documents/two.mov")
            let model = await scanned(home)
            model.toggle(try entry("one.mov", in: model))
            try home.file("Documents/two.mov", "a new export")
            await model.trash(model.selection.toMove, using: home.history)

            model.toggle(try entry("two.mov", in: model))
            await model.trash(model.selection.toMove, using: home.history)

            #expect(home.exists(two))
            #expect(model.result?.failures.map(\.kind) == [.changed])
        }
    }

    @Test func keepsPicksWhileWalkingThroughFolders() async throws {
        try await TestHome.run { home in
            try home.file("Documents/top.mov")
            try home.file("Documents/sub/deep.mov")
            let model = await scanned(home)
            model.toggle(try entry("top.mov", in: model))
            model.open(try entry("sub", in: model))
            await wait { !model.isScanning }
            model.toggle(try entry("deep.mov", in: model))
            model.back()

            #expect(!model.isScanning, "A known folder is not scanned again")
            #expect(Set(model.selection.toMove.map(\.name)) == ["top.mov", "deep.mov"])
        }
    }

    @Test func refusesToPickProtectedItems() async throws {
        try await TestHome.run { home in
            try home.file("Documents/a.mov")
            let model = await scanned(home)
            // The sandbox lies outside the real home folder, where nothing may move.
            model.select(Set(model.entries.map(\.path)), among: model.entries)
            #expect(model.selection.isEmpty)
        }
    }

    @Test func showsTheLastFolderAgainWhenAScanFails() async throws {
        struct Failed: Error {}
        try await TestHome.run { home in
            try home.file("Documents/sub/deep.mov")
            let model = DiskModel(folder: home.support) { folder in
                if folder.lastPathComponent == "sub" { throw Failed() }
                return try list(folder)
            }
            model.start(at: home.home.appending(path: "Documents"))
            await wait { !model.isScanning }
            model.open(try entry("sub", in: model))
            await wait { !model.isScanning }

            #expect(model.error != nil)
            #expect(model.trail.last?.lastPathComponent == "Documents")
            #expect(model.entries.map(\.name) == ["sub"])
        }
    }
}
