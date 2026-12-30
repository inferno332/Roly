// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct CleanModelTests {
    private func model(_ home: TestHome, open: OpenApps = OpenApps(), reinstalled: String? = nil) -> CleanModel {
        CleanModel(
            skipList: home.skipList,
            orphanScanner: OrphanScanner(library: home.home.appending(path: "Library")) { $0 == reinstalled },
            cachesInUse: { _ in [] }, runningApps: { open })
    }

    private func row(_ file: URL, _ category: CleanCategory, _ purpose: PathGuard.Purpose = .cache, title: String? = nil) -> CleanItem {
        CleanItem(category: category, title: title ?? file.lastPathComponent, location: file.path,
                  requests: [.init(path: file.path, size: 100, purpose: purpose)])
    }

    @Test func movesOnlyWhatWasSelected() async throws {
        try await TestHome.run { home in
            let one = try home.file("Library/Caches/com.acme.one/a"), two = try home.file("Library/Caches/com.acme.two/a")
            let model = model(home), items = [row(one, .appCache), row(two, .appCache)]
            await model.add(items)
            #expect(model.selection.isEmpty && model.readySize == 200)

            model.selection = [items[0].id]
            await model.moveSelected(using: home.history)

            #expect(!home.exists(one) && home.exists(two))
            #expect(model.items[.appCache]?.map(\.id) == [items[1].id])
            #expect(model.selection.isEmpty && model.readySize == 100)
        }
    }

    /// Undo and History put files back while the page still shows the list without them.
    @Test func listsWhatWasPutBackWithoutSelectingIt() async throws {
        try await TestHome.run { home in
            let one = try home.file("Library/Caches/com.acme.one/a"), two = try home.file("Library/Caches/com.acme.two/a")
            let model = model(home), items = [row(one, .appCache), row(two, .appCache)]
            await model.add(items)
            model.selection = Set(items.map(\.id))
            await model.moveSelected(using: home.history)
            #expect(model.items.isEmpty && model.result != nil)

            let batch = try #require(home.history.batches.first)
            await home.history.restore(batch, only: batch.items.first { $0.original.path == one.path })
            model.relist(Set(home.history.restored.map(\.original.path)))
            #expect(model.items[.appCache]?.map(\.id) == [items[0].id], "The other one is still in the Trash")
            #expect(model.selection.isEmpty && model.result == nil && model.readySize == 100)

            model.relist([one.path])
            #expect(model.items[.appCache]?.count == 1, "Not listed twice")
        }
    }

    /// The home folder or one in it can be a link, and a move records the real path.
    @Test func listsAgainWhatIsReachedThroughALink() async throws {
        try await TestHome.run { home in
            let file = try home.file("Media/a.mov"), link = home.home.appending(path: "Movies")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file.deletingLastPathComponent())
            let large = row(link.appending(path: "a.mov"), .largeFile, .userFile), model = model(home)
            await model.add([large])
            model.selection = [large.id]
            await model.moveSelected(using: home.history)
            #expect(model.items.isEmpty)

            let moved = try #require(home.history.batches.first)
            await home.history.restore(moved)
            model.relist(Set(moved.items.map(\.original.path)))
            #expect(model.items.values.joined().map(\.id) == [large.id])
        }
    }

    /// The copy that was kept is an ordinary large file for a scan that ran while the other copy was in the Trash.
    @Test func neverOffersBothCopiesOnceOneWasPutBack() async throws {
        try await TestHome.run { home in
            let first = try home.file("Movies/first.mov"), second = try home.file("Movies/second.mov")
            let kept = KeptCopy(path: first.path, stamp: FileStamp(path: first.path))
            let copy = CleanItem(category: .duplicate, title: "second.mov, same as first.mov", location: second.path,
                                 requests: [.init(path: second.path, size: 100, purpose: .userFile, kept: [kept])])
            let large = row(first, .largeFile, .userFile)
            let model = model(home)
            await model.add([copy])
            model.selection = [copy.id]
            await model.moveSelected(using: home.history)
            // A new scan finds one copy.
            model.clear()
            await model.add([large])
            model.selection = [large.id]

            await home.history.restore(try #require(home.history.batches.first))
            model.relist([second.path])
            await model.add([large])

            #expect(model.items.values.joined().map(\.id) == [copy.id])
            #expect(model.selection.isEmpty)
        }
    }

    private func builds(_ home: TestHome, use: @escaping @Sendable () throws -> FolderUse) -> BuildFolderFinder {
        let folder = home.home.path + "/Projects"
        return BuildFolderFinder(
            home: home.home.path, folders: { [folder] },
            pathGuard: PathGuard(home: home.home.path, applicationFolders: [], temporaryFolders: [])) { _ in try use() }
    }

    /// Two projects that were built a month ago.
    private func buildRows(_ home: TestHome) throws -> [CleanItem] {
        try ["busy", "idle"].map { name in
            try home.file("Projects/\(name)/Makefile")
            let file = try home.file("Projects/\(name)/dist/a"), folder = file.deletingLastPathComponent()
            for url in [file, folder] {
                try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-30 * 86_400)], ofItemAtPath: url.path)
            }
            return row(folder, .project, .userFile)
        }
    }

    @Test func aBuildFolderThatCameIntoUseAfterTheScanStays() async throws {
        try await TestHome.run { home in
            let rows = try buildRows(home), busy = rows[0].location
            let model = CleanModel(skipList: home.skipList, buildFolders: builds(home) { FolderUse(opened: [busy + "/a"]) }, cachesInUse: { _ in [] }) { OpenApps() }
            await model.add(rows)
            model.selection = Set(rows.map(\.id))

            await model.moveSelected(using: home.history)

            #expect(home.exists(URL(filePath: busy)) && !home.exists(URL(filePath: rows[1].location)))
            #expect(model.items[.project] == nil && model.warnings.count == 1)
        }
    }

    /// A tool that runs in Terminal is not an app that is open.
    @Test func aCacheThatAToolUsesSinceTheScanStays() async throws {
        try await TestHome.run { home in
            let crates = try home.file(".cargo/registry/src/a"), other = try home.file(".npm/_cacache/a")
            let rows = [crates, other].map { row($0.deletingLastPathComponent(), .developer) }
            let model = CleanModel(skipList: home.skipList, cachesInUse: { Set($0).intersection([rows[0].location]) }) { OpenApps() }
            await model.add(rows)
            model.selection = Set(rows.map(\.id))

            await model.moveSelected(using: home.history)

            #expect(home.exists(crates) && !home.exists(other))
            #expect(model.items.isEmpty && model.warnings.count == 1)
        }
    }

    /// The move can wait a long time for another operation, such as an update with Homebrew.
    @Test func whatCameIntoUseWhileTheMoveWaitedStays() async throws {
        try await TestHome.run { home in
            let build = row(URL(filePath: try buildRows(home)[1].location), .project, .userFile, title: "Waiting build")
            let data = row(try home.file("Library/Caches/com.acme.gone/a"), .orphan, .leftover, title: "com.acme.gone")
            let hasStarted = OSAllocatedUnfairLock(initialState: false)
            let finder = builds(home) { FolderUse(opened: hasStarted.withLock { $0 } ? [build.location + "/a"] : []) }
            let orphans = OrphanScanner(library: home.home.appending(path: "Library")) { _ in hasStarted.withLock { $0 } }
            let model = CleanModel(skipList: home.skipList, orphanScanner: orphans, buildFolders: finder, cachesInUse: { _ in [] }) { OpenApps() }
            await model.add([build, data])
            model.selection = [build.id, data.id]

            let gate = OperationGate.shared, (hold, release) = AsyncStream.makeStream(of: Void.self)
            var isHeld = false
            let other = Task { _ = await gate.run("Other") { isHeld = true; for await _ in hold {} } }
            await wait { isHeld }
            let queued = Set(gate.waiting.map(\.id))
            let move = Task { await model.moveSelected(using: home.history) }
            await wait { gate.waiting.contains { !queued.contains($0.id) && $0.title.contains("2") } }
            hasStarted.withLock { $0 = true }
            release.finish()
            await other.value
            await move.value

            #expect(home.exists(URL(filePath: build.location)) && home.exists(URL(filePath: data.location)))
            #expect(home.history.batches.isEmpty && model.warnings.count == 2)
        }
    }

    @Test func whatWasUntickedWhileTheMoveWaitedStays() async throws {
        try await TestHome.run { home in
            let rows = try ["one", "two"].map { row(try home.file("Library/Caches/com.acme.\($0)/a"), .appCache) }
            let model = CleanModel(skipList: home.skipList, cachesInUse: { _ in [] }) { OpenApps() }
            await model.add(rows)
            model.selection = Set(rows.map(\.id))

            let gate = OperationGate.shared, (hold, release) = AsyncStream.makeStream(of: Void.self)
            var isHeld = false
            let other = Task { _ = await gate.run("Other") { isHeld = true; for await _ in hold {} } }
            await wait { isHeld }
            let queued = Set(gate.waiting.map(\.id))
            let move = Task { await model.moveSelected(using: home.history) }
            await wait { gate.waiting.contains { !queued.contains($0.id) && $0.title.contains("2") } }
            model.selection.remove(rows[0].id)
            release.finish()
            await other.value
            await move.value

            #expect(home.exists(URL(filePath: rows[0].location)) && !home.exists(URL(filePath: rows[1].location)))
            #expect(model.items[.appCache]?.map(\.id) == [rows[0].id])
        }
    }

    @Test func noBuildFolderMovesWhenItCannotBeToldWhatIsInUse() async throws {
        try await TestHome.run { home in
            let rows = try buildRows(home), cache = row(try home.file("Library/Caches/com.acme.one/a"), .appCache)
            let finder = builds(home) { throw FolderUse.Failure.unreadable("a program") }
            let model = CleanModel(skipList: home.skipList, buildFolders: finder, cachesInUse: { _ in [] }) { OpenApps() }
            await model.add(rows + [cache])
            model.selection = Set((rows + [cache]).map(\.id))

            await model.moveSelected(using: home.history)

            #expect(rows.allSatisfy { home.exists(URL(filePath: $0.location)) } && !home.exists(URL(filePath: cache.location)))
            #expect(model.items[.project]?.count == 2 && model.warnings.count == 1)
        }
    }

    @Test func movesNothingWithoutASelection() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.one/a")
            let model = model(home)
            await model.add([row(file, .appCache)])
            await model.moveSelected(using: home.history)
            #expect(home.exists(file) && model.result == nil)
        }
    }

    @Test func keepsAFileThatChangedAfterTheScan() async throws {
        try await TestHome.run { home in
            let file = try home.file("Downloads/film.mov"), item = row(file, .largeFile, .userFile)
            let model = model(home)
            await model.add([item])
            model.selection = [item.id]
            try home.file("Downloads/film.mov", "a new export")

            await model.moveSelected(using: home.history)

            #expect(home.exists(file))
            #expect(model.result?.failures.map(\.kind) == [.changed])
            #expect(model.items[.largeFile]?.count == 1)
        }
    }

    @Test func neitherSelectsNorMovesFilesOfAnOpenApp() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.demo/a"), item = row(file, .appCache)
            let model = model(home, open: OpenApps([.init(bundleID: "com.acme.demo", name: "Demo", canQuit: true)]))
            await model.add([item])
            // Opened after the selection: the list does not know yet, the move has to notice.
            model.selection = [item.id]
            await model.moveSelected(using: home.history)
            #expect(home.exists(file))
            #expect(model.result?.failures.map(\.kind) == [.inUse])

            model.selection = [item.id]
            model.checkOpenApps()
            await wait { model.selection.isEmpty }
            #expect(model.readySize == 0 && model.inUseSize == 100)
            model.select([.appCache], matching: CleanFilter())
            #expect(model.selection.isEmpty)
        }
    }

    @Test func alwaysSkipHidesTheRowUntilItIsUndone() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.one/a"), item = row(file, .appCache)
            let model = model(home)
            await model.add([item])
            model.selection = [item.id]

            model.protect(item)
            #expect(model.items.isEmpty && model.selection.isEmpty)
            #expect(home.skipList.load() == [file.path])
            await model.add([item])
            #expect(model.items.isEmpty, "A new scan must not bring it back")

            model.undoSkip()
            #expect(model.items[.appCache] == [item])
            #expect(home.skipList.load().isEmpty)
        }
    }

    private func entry(_ file: URL, _ section: String = "Developer tools") -> PreviewEntry { .init(section: section, path: file.path, size: 100) }

    /// Mole's two searches can name the same folder and end in any order.
    @Test(arguments: [true, false])
    func aFolderFoundTwiceIsListedOnce(buildsFirst: Bool) async throws {
        try await TestHome.run { home in
            let shared = try home.file("Code/app/.next/a").deletingLastPathComponent()
            let inside = try home.file("Code/app/.next/cache/a").deletingLastPathComponent()
            let own = try home.file("Code/app/dist/a").deletingLastPathComponent(), other = try home.file("Code/app/.turbo/a")
            let builds = [shared, own].map { row($0, .project, .userFile) }
            let preview = CleanPreview(entries: [entry(shared), entry(inside), entry(other)], managed: [
                .init(name: "Listed", size: 1, path: other.path), .init(name: "Inside", size: 1, path: inside.path), .init(name: "Simulators", size: 1, path: "/elsewhere"),
            ])
            let model = model(home)
            if buildsFirst { await model.add(builds) }
            // What the user can tick before Mole is done.
            let ticked = Set((model.items[.project] ?? []).map(\.id))
            model.selection = ticked
            model.show(more: preview)
            if !buildsFirst { await model.add(builds) }

            let paths = model.items.values.joined().flatMap(\.requests).map(\.path)
            #expect(Set(paths).count == paths.count && Set(paths).isSuperset(of: [shared.path, own.path, other.path]))
            #expect(model.selection == ticked, "a tick stays when more is found")
            #expect(model.moving.flatMap(\.requests).count == (buildsFirst ? 2 : 0))
            #expect(model.managed.map(\.name) == ["Simulators"])
            // Roly may have listed the same folder.
            model.show(more: preview)
            #expect(model.managed.count == 1 && model.hasSearchedDeeper)
        }
    }

    @Test func moleAddsOnlyWhatIsMissing() async throws {
        try await TestHome.run { home in
            let folder = "Library/Application Support/Demo/"
            let known = try home.file(folder + "Cache/a").deletingLastPathComponent(), more = try home.file(folder + "Old/a").deletingLastPathComponent()
            let used = try home.file("Library/Caches/pnpm/a").deletingLastPathComponent(), new = try home.file("Library/Caches/com.acme.new/a")
            let model = model(home)
            model.show(caches: .init(entries: [entry(known)], inUse: [used.path]))
            #expect(model.totalSize == 100)
            // Filed under another heading, with parts of what is known, folders around it, and one that is gone.
            model.show(more: .init(entries: [
                entry(known, "App caches"), entry(known.appending(path: "a"), "App caches"), entry(more, "App caches"),
                entry(home.home.appending(path: folder), "App caches"), entry(used), entry(used.appending(path: "a")), entry(new),
                entry(home.home.appending(path: "Library/Caches/com.acme.gone")),
            ], managed: []))
            let rows = (model.items[.developer] ?? []).map { $0.requests.map(\.path) }
            #expect(rows.count == 2 && rows.contains([known.path, more.path]) && rows.contains([new.path]))
            #expect(model.items[.appCache] == nil && model.totalSize == 300)
        }
    }

    @Test func aTickedRowDoesNotGrow() async throws {
        try await TestHome.run { home in
            let folder = "Library/Application Support/Demo/"
            let known = try home.file(folder + "Cache/a").deletingLastPathComponent()
            let more = try home.file(folder + "Old/a").deletingLastPathComponent()
            let model = model(home)
            model.show(caches: .init(entries: [entry(known)]))
            model.selection = Set(model.items.values.joined().map(\.id))
            model.show(more: .init(entries: [entry(more)], managed: []))
            #expect(model.moving.flatMap(\.requests).map(\.path) == [known.path])

            await model.moveSelected(using: home.history)
            #expect(!home.exists(known) && home.exists(more))
        }
    }

    /// Mole measured the cache before it moved, and the app has made it again since.
    @Test func whatMovedDoesNotComeBackInTheSameScan() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.one/a"), folder = file.deletingLastPathComponent()
            let model = model(home)
            model.show(caches: .init(entries: [entry(folder)]))
            model.selection = Set(model.items.values.joined().map(\.id))
            await model.moveSelected(using: home.history)
            try home.file("Library/Caches/com.acme.one/a", "again")
            model.show(more: .init(entries: [entry(folder), entry(file)], managed: []))
            #expect(model.items.isEmpty)
        }
    }

    @Test func undoingASkipIsNotLostWhenTheNewRowIsTicked() async throws {
        try await TestHome.run { home in
            let folder = "Library/Application Support/Demo/"
            let known = try home.file(folder + "Cache/a").deletingLastPathComponent()
            let more = try home.file(folder + "Old/a").deletingLastPathComponent()
            let model = model(home)
            model.show(caches: .init(entries: [entry(known)]))
            model.protect(try #require(model.items[.developer]?.first))
            model.show(more: .init(entries: [entry(more, "App caches")], managed: []))
            model.selection = Set(model.items.values.joined().map(\.id))
            model.undoSkip()
            #expect(Set(model.items.values.joined().flatMap(\.requests).map(\.path)) == [known.path, more.path])
            #expect(model.selection.isEmpty, "the row holds more than what was ticked")
        }
    }

    @Test func aFailedSearchIsOverAsWell() async throws {
        try await TestHome.run { home in
            let model = model(home)
            model.begin(ScanProgress(steps: [.builds, .moreCaches]))
            #expect(!model.canMove)
            model.fail(.builds, CocoaError(.fileReadUnknown))
            #expect(model.canMove && model.warnings.count == 1)
        }
    }

    @Test func undoingASkipKeepsOneRow() async throws {
        try await TestHome.run { home in
            let folder = "Library/Application Support/Demo/"
            let known = try home.file(folder + "Cache/a").deletingLastPathComponent()
            let more = try home.file(folder + "Old/a").deletingLastPathComponent()
            let model = model(home)
            model.show(caches: .init(entries: [entry(known)]))
            model.protect(try #require(model.items[.developer]?.first))
            model.show(more: .init(entries: [entry(more)], managed: []))
            model.undoSkip()
            let rows = model.items[.developer] ?? []
            #expect(rows.count == 1)
            #expect(Set(rows.flatMap(\.requests).map(\.path)) == [known.path, more.path])
        }
    }

    @Test func listsAPathUnderOneHeadingOnly() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.one/a")
            let model = model(home)
            await model.add([row(file, .orphan, .leftover)])
            await model.add([row(file, .appCache)])
            #expect(Array(model.items.keys) == [.orphan])
        }
    }

    @Test func keepsDataOfAnAppThatWasInstalledAgain() async throws {
        try await TestHome.run { home in
            let file = try home.file("Library/Caches/com.acme.gone/a")
            let item = row(file, .orphan, .leftover, title: "com.acme.gone")
            let model = model(home, reinstalled: "com.acme.gone")
            await model.add([item])
            model.selection = [item.id]

            await model.moveSelected(using: home.history)

            #expect(home.exists(file))
            #expect(model.items.isEmpty && model.warnings.count == 1)
        }
    }

    @Test func aRowInsideAMovedFolderGoesToo() async throws {
        try await TestHome.run { home in
            let inner = try home.file("Library/Caches/com.acme.one/deep/a")
            let outer = home.home.appending(path: "Library/Caches/com.acme.one")
            let model = model(home), folder = row(outer, .developer)
            await model.add([row(inner, .appCache)])
            await model.add([folder])
            model.selection = [folder.id]

            await model.moveSelected(using: home.history)

            #expect(!home.exists(outer) && model.items.isEmpty)
        }
    }

    /// What came out of an archive is the reason to offer the archive, so only one of the two is on the page.
    @Test func listsAnArchiveOrItsFilesButNeverBoth() async throws {
        try await TestHome.run { home in
            let archive = try home.file("Downloads/Papers.zip"), inside = try home.file("Downloads/Papers/film.mov"), other = try home.file("Downloads/b.mov")
            let kept = KeptCopy(path: inside.path, stamp: FileStamp(path: inside.path))
            let packed = CleanItem(category: .downloadRemains, title: "Papers.zip", location: archive.path,
                                   requests: [.init(path: archive.path, size: 100, purpose: .userFile, kept: [kept])])
            let model = model(home)
            await model.add([packed])
            // The archive as a large file, a file from it, the folder around that file, and one that has nothing to do with it.
            await model.add([row(archive, .largeFile, .userFile), row(inside, .largeFile, .userFile), row(other, .largeFile, .userFile)])
            await model.add([row(inside.deletingLastPathComponent(), .project, .userFile)])
            #expect(model.items.mapValues { $0.map(\.title) } == [.downloadRemains: ["Papers.zip"], .largeFile: ["b.mov"]])
            #expect(model.totalSize == 200 && model.reviewSize == 200 && model.readySize == 0 && model.selection.isEmpty)

            let second = self.model(home)
            await second.add([row(inside, .duplicate, .userFile)])
            await second.add([packed])
            #expect(second.items.keys.map(\.self) == [.duplicate])
        }
    }

    /// The archive can come back after what came out of it went to the Trash. Then it is all that is left.
    @Test func anArchiveThatCameBackIsNotOfferedWithoutItsFiles() async throws {
        try await TestHome.run { home in
            let archive = try home.file("Downloads/film.zip"), film = try home.file("Downloads/film.mov")
            let kept = KeptCopy(path: film.path, stamp: FileStamp(path: film.path))
            let packed = CleanItem(category: .downloadRemains, title: "Already unpacked: film.zip", location: archive.path,
                                   requests: [.init(path: archive.path, size: 100, purpose: .userFile, kept: [kept])])
            let model = model(home), large = row(film, .largeFile, .userFile)
            await model.add([packed])
            model.selection = [packed.id]
            await model.moveSelected(using: home.history)
            // The next scan finds only the film.
            model.clear()
            await model.add([large])
            model.selection = [large.id]
            await model.moveSelected(using: home.history)

            await home.history.restore(try #require(home.history.batches.last))
            model.relist([archive.path])
            #expect(home.exists(archive) && !home.exists(film))
            #expect(model.items.isEmpty)
        }
    }

    /// Safari keeps a download in a folder, which looks the same from outside when the download goes on.
    @Test func aDownloadThatWentOnAfterTheScanStays() async throws {
        try await TestHome.run { home in
            let day = 86_400.0, later = Date.now.addingTimeInterval(8 * day), scanner = CleanScanner(home: home.home.path)
            let files = try ["a", "b"].map { name in
                try home.file("Downloads/\(name).download/Info.plist")
                return try home.file("Downloads/\(name).download/\(name).iso")
            }
            let rows = await scanner.unfinishedDownloads(now: later)
            let model = CleanModel(
                skipList: home.skipList, idleDownloads: { await scanner.idleDownloads($0, now: later) }, cachesInUse: { _ in [] },
                runningApps: { OpenApps() })
            await model.add(rows)
            model.selection = Set(rows.map(\.id))
            try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: files[0].path)

            await model.moveSelected(using: home.history)

            #expect(rows.count == 2 && home.exists(files[0]) && !home.exists(files[1]))
            #expect(model.warnings.count == 1 && model.items.isEmpty)
        }
    }

    @Test func aStoppedScanEndsNoStepOfTheNextOne() async throws {
        try await TestHome.run { home in
            let model = model(home)
            model.begin(ScanProgress(steps: [.largeFiles, .installers]))
            let stopped = Task {
                try? await Task.sleep(for: .seconds(60))
                await model.add([], ending: .largeFiles)
            }
            stopped.cancel()
            await stopped.value
            #expect(model.progress.finished.isEmpty)

            await model.add([], ending: .largeFiles)
            #expect(model.progress.finished == [.largeFiles])
        }
    }
}
