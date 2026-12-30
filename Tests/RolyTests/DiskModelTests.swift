// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

/// Lists a folder the way the real scan does, by the path it was given. Each item has a size of 100.
@Sendable private func list(_ folder: URL) throws -> DiskReport {
    let entries = try FileManager.default.contentsOfDirectory(atPath: folder.path).map { name in
        let file = folder.appending(path: name)
        let isFolder = (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        return DiskReport.Entry(path: folder.path + "/" + name, size: 100, isDir: isFolder)
    }
    return DiskReport(path: folder.path, entries: entries, largeFiles: [], totalSize: Int64(100 * entries.count), scanStatus: .complete)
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

    @Test func scansAgainOnceSomethingInTheFolderWasPutBack() async throws {
        try await TestHome.run { home in
            let old = try home.file("Documents/old.mov")
            try home.file("Documents/other.mov")
            let model = await scanned(home)
            await model.trash([try entry("old.mov", in: model)], using: home.history)
            #expect(model.entries.map(\.name) == ["other.mov"])

            model.relist([home.home.path + "/Documents 2/a"])
            #expect(!model.isScanning && model.result != nil, "Another folder")

            await home.history.restore(try #require(home.history.batches.first))
            model.relist([old.path])
            await wait { !model.isScanning }
            #expect(Set(model.entries.map(\.name)) == ["old.mov", "other.mov"])
            #expect(model.result == nil)
        }
    }

    /// Swift joins such a mark with the slash before it to one character.
    @Test(arguments: ["\u{FE0F}film", "\u{301}film"]) func aNameThatStartsWithAMarkComesAndGoes(_ name: String) async throws {
        try await TestHome.run { home in
            try home.file("Documents/other.mov")
            let film = home.home.path + "/Documents/" + name
            #expect(FileManager.default.createFile(atPath: film, contents: Data("first".utf8)))
            let model = await scanned(home)
            await model.trash(model.entries.filter { $0.name != "other.mov" }, using: home.history)
            #expect(model.entries.map(\.name) == ["other.mov"])

            await home.history.restore(try #require(home.history.batches.first))
            model.relist(Set(home.history.restored.map(\.original.path)))
            await wait { !model.isScanning }
            #expect(model.entries.count == 2)
        }
    }

    /// A move can wait for a restore that was started in History just before.
    @Test func showsWhatWasPutBackWhileAMoveWaited() async throws {
        // The gate of the history is its own here, so the restore can end while the move waits.
        try await TestHome.run(gate: OperationGate()) { home in
            let old = try home.file("Documents/old.mov"), next = try home.file("Documents/next.mov")
            let model = await scanned(home)
            await model.trash([try entry("old.mov", in: model)], using: home.history)
            let batch = try #require(home.history.batches.first), other = try entry("next.mov", in: model)

            let (hold, release) = AsyncStream.makeStream(of: Void.self)
            var isHeld = false
            let first = Task { _ = await OperationGate.shared.run("Other") { isHeld = true; for await _ in hold {} } }
            await wait { isHeld }
            let move = Task { await model.trash([other], using: home.history) }
            await wait { model.isMoving }
            await home.history.restore(batch)
            model.relist([old.path])
            release.finish()
            await first.value
            await move.value
            await wait { !model.isScanning }

            #expect(home.exists(old) && !home.exists(next))
            #expect(model.entries.map(\.name) == ["old.mov"])
            #expect(model.result?.moved.map(\.original.path) == [next.path], "What it says is still true")
        }
    }

    @Test func aFolderScannedThroughALinkLosesWhatMoved() async throws {
        try await TestHome.run { home in
            let old = try home.file("Real/old.mov")
            try home.file("Real/other.mov")
            let link = home.home.appending(path: "Linked")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: home.home.appending(path: "Real"))
            let model = DiskModel(folder: home.support) { try list($0) }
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

    /// Asking about thousands of files takes a moment, so a later click must not ask about all of them again.
    @Test func asksOnlyAboutNewPicks() async throws {
        try await TestHome.run { home in
            for name in ["a", "b", "c", "keep"] { try home.file("Documents/" + name) }
            var asked: [[String]] = []
            func names(_ paths: some Sequence<String>) -> [String] { paths.map { URL(filePath: $0).lastPathComponent }.sorted() }
            let model = DiskModel(folder: home.support, analyze: { try list($0) }) { paths in
                asked.append(names(paths))
                return Set(paths.filter { !$0.hasSuffix("/keep") })
            }
            model.start(at: home.home.appending(path: "Documents"))
            await wait { !model.isScanning }
            let all = model.entries, paths = Set(all.map(\.path))
            @MainActor func pick(_ picked: Set<String>) { model.select(picked, among: all) }
            let a = try entry("a", in: model).path

            pick(paths)
            #expect(names(model.selection.paths) == ["a", "b", "c"])
            pick(model.selection.paths.subtracting([a]))
            #expect(names(model.selection.paths) == ["b", "c"])
            pick(paths)
            #expect(names(model.selection.paths) == ["a", "b", "c"], "The protected one stays out each time")
            #expect(asked.filter { !$0.isEmpty } == [["a", "b", "c", "keep"], ["a", "keep"]])
        }
    }

    /// Clean Up can empty a cache while the Disk page still shows the folder around it.
    @Test func measuresAgainWhatAnotherPageMoved() async throws {
        try await TestHome.run { home in
            let gone = try home.file("Documents/sub/deep/gone.mov")
            try home.file("Documents/sub/deep/left.mov")
            let model = DiskModel(folder: home.support)
            model.start(at: URL(filePath: try #require(PathGuard.canonical(home.home.path)) + "/Documents"))
            await wait { !model.isScanning }
            let before = try entry("sub", in: model).size

            try FileManager.default.removeItem(at: gone)
            model.forgetSizes(around: [gone.path])
            model.open(try entry("sub", in: model))
            await wait { !model.isScanning }
            #expect(try entry("deep", in: model).size < before)
            // The list of the folder around it is from before the move. That stays so when its scan is cancelled.
            model.back()
            model.cancel()
            _ = try entry("deep", in: model)
            model.back()
            await wait { !model.isScanning }
            #expect(try entry("sub", in: model).size < before)
        }
    }

    /// What the last scan found is there at once, but only to look at.
    @Test func showsTheLastResultWhileItScansAgain() async throws {
        try await TestHome.run { home in
            let film = try home.file("Documents/film.mov")
            _ = await scanned(home)

            let (hold, release) = AsyncStream.makeStream(of: Void.self)
            let model = DiskModel(folder: home.support) { folder in
                for await _ in hold {}
                return try list(folder)
            }
            try home.file("Documents/new.mov")
            model.start(at: home.home.appending(path: "Documents"))
            #expect(model.isScanning && model.shownFrom != nil)
            #expect(model.entries.map(\.name) == ["film.mov"] && model.report?.totalSize == 100)
            await model.trash(model.entries, using: home.history)
            #expect(home.exists(film), "An old result proves nothing about the file")

            release.finish()
            await wait { !model.isScanning }
            #expect(model.shownFrom == nil && model.entries.count == 2)
        }
    }

    @Test func stoppingLeavesNoOldResultBehind() async throws {
        try await TestHome.run { home in
            try home.file("Documents/film.mov")
            _ = await scanned(home)
            let model = DiskModel(folder: home.support) { _ in
                try await Task.sleep(for: .seconds(60))
                throw CancellationError()
            }
            model.start(at: home.home.appending(path: "Documents"))
            #expect(model.report != nil)
            model.cancel()
            #expect(model.report == nil && model.entries.isEmpty && model.shownFrom == nil && !model.isScanning)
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

    @Test func aNewScanForgetsPicksThatAreGone() async throws {
        try await TestHome.run { home in
            let gone = try home.file("Documents/gone.mov")
            try home.file("Documents/left.mov")
            let deep = try home.file("Documents/sub/deep.mov")
            let link = home.home.appending(path: "Documents/link")
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nowhere")
            let model = await scanned(home)
            for name in ["gone.mov", "left.mov", "link"] { model.toggle(try entry(name, in: model)) }
            model.toggle(.init(path: deep.path, size: 100))

            try FileManager.default.removeItem(at: gone)
            model.rescan()
            await wait { !model.isScanning }

            #expect(Set(model.selection.toMove.map(\.name)) == ["left.mov", "link", "deep.mov"])
        }
    }

    /// `com.acme.notes` says little. Nothing on this Mac is read or asked about here.
    @Test func containersAreNamedAfterTheirApps() async throws {
        let library = URL.homeDirectory.path + "/Library", containers = library + "/Containers"
        let known = containers + "/com.acme.notes", unknown = containers + "/com.gone.app"
        let folder = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = DiskModel(
            folder: folder,
            analyze: { folder in
                let paths = folder.path == containers ? [known, unknown] : [containers]
                let entries = paths.map { DiskReport.Entry(path: $0, size: 100, isDir: true) }
                return DiskReport(path: folder.path, entries: entries, largeFiles: [], totalSize: 200, scanStatus: .partial)
            },
            appNames: { paths in
                #expect(paths.allSatisfy { ContainerOwners.isContainer($0) }, "Only containers are asked about")
                return paths.contains(known) ? [known: "Acme Notes"] : [:]
            })
        model.start(at: URL(filePath: library))
        await wait { !model.isScanning }
        #expect(model.note(for: containers) != nil && model.note(for: known) == nil)

        model.open(try entry("Containers", in: model))
        await wait { !model.isScanning && model.note(for: known) != nil }
        #expect(model.note(for: known)?.purpose.contains("Acme Notes") == true)
        #expect(model.note(for: unknown) == nil)
    }
}
