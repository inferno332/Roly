// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct CleanModelTests {
    private func model(_ home: TestHome, open: OpenApps = OpenApps(), reinstalled: String? = nil) -> CleanModel {
        CleanModel(
            skipList: home.skipList,
            orphanScanner: OrphanScanner(library: home.home.appending(path: "Library")) { $0 == reinstalled },
            runningApps: { open })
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

    /// Mole's two searches can name the same folder and end in any order.
    @Test(arguments: [true, false])
    func theOrderOfMolesSearchesDoesNotMatter(buildsFirst: Bool) async throws {
        try await TestHome.run { home in
            let shared = try home.file("Code/app/.next/a").deletingLastPathComponent()
            let inside = try home.file("Code/app/.next/node_modules/a").deletingLastPathComponent()
            let own = try home.file("Code/app/dist/a").deletingLastPathComponent(), other = try home.file("Library/Caches/next/a")
            let builds = [shared, inside, own].map { row($0, .project, .userFile) }
            let cache = CleanItem(category: .developer, title: "Next.js", location: shared.path, requests: [shared, other].map {
                .init(path: $0.path, size: 100, purpose: .cache)
            })
            let model = model(home)
            if buildsFirst { await model.show(builds: builds) }
            // What the user can tick before the caches are there.
            model.selection = Set((model.items[.project] ?? []).map(\.id))
            await model.show(caches: [cache], managed: [])
            if !buildsFirst { await model.show(builds: builds) }

            #expect(model.items[.developer]?.first?.requests.count == 2)
            #expect(model.items[.project]?.map(\.location) == [own.path])
            // The cache row holds more than the folder that was ticked.
            #expect(model.selected.map(\.location) == (buildsFirst ? [own.path] : []))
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
}
