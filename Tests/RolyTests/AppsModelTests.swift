// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct AppsModelTests {
    /// The list with `names` selected and their data looked up, as on the page.
    private func loaded(_ home: TestHome, selecting names: String...) async -> AppsModel {
        let catalog = AppCatalog(folders: [home.apps], library: home.home.appending(path: "Library"), homebrew: HomebrewRecord(caskrooms: []))
        let model = AppsModel(catalog: catalog, home: home.home, folder: home.support)
        await model.load()
        model.selectedIDs = Set(model.apps.filter { names.contains($0.name) }.map(\.id))
        await model.findLeftovers()
        return model
    }

    private func appURL(_ name: String, _ home: TestHome) -> URL { home.apps.appending(path: name + ".app") }

    @Test func movesTheAppWithItsCertainDataOnly() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a").deletingLastPathComponent()
            let guess = try home.file("Library/Application Support/Demo/a")
            let model = await loaded(home, selecting: "Demo")
            #expect(model.leftovers.count == 2)
            #expect(model.chosenLeftovers == [cache.path], "A guess waits for the user's own tick")

            await model.uninstall(using: home.history)

            #expect(!home.exists(appURL("Demo", home)) && !home.exists(cache))
            #expect(home.exists(guess))
            #expect(model.apps.isEmpty && model.selectedIDs.isEmpty)
        }
    }

    @Test func listsAnAppAndItsDataAgainOnceTheyArePutBack() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a").deletingLastPathComponent()
            let model = await loaded(home, selecting: "Demo")
            await model.uninstall(using: home.history)
            #expect(model.apps.isEmpty && home.history.lastMove?.count == 2, "The app and its data are one move")

            for batch in home.history.batches { await home.history.restore(batch) }
            model.relist([appURL("Demo", home).path])
            await model.load()
            #expect(model.apps.map(\.name) == ["Demo"] && model.selectedIDs.isEmpty && model.result == nil)

            // Only the data this time, so the app stays in the list and selected.
            model.selectDataOnly(try #require(model.apps.first))
            await model.findLeftovers()
            await model.uninstall(using: home.history)
            #expect(model.leftovers.isEmpty)
            await home.history.restore(try #require(home.history.batches.first))
            model.relist([cache.path])
            await model.load()
            #expect(model.leftovers.map(\.path) == [cache.path])
        }
    }

    @Test func selectsAppsDroppedOnRoly() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            try home.install("Other", id: "com.acme.other")
            let model = await loaded(home, selecting: "Other")
            // Both ways Finder writes the address of an app.
            model.review([URL(filePath: appURL("Demo", home).path + "/", directoryHint: .isDirectory)])
            #expect(model.selected?.name == "Demo" && model.message == nil)

            // Installed since the list was read.
            try home.install("New", id: "com.acme.new")
            model.review([appURL("New", home)])
            #expect(model.selected?.name == "Demo")
            await model.load()
            #expect(model.selected?.name == "New" && model.message == nil)

            model.review([appURL("Demo", home), URL(filePath: "/System/Applications/Chess.app")])
            await model.load()
            await model.findLeftovers()
            #expect(model.selected?.name == "Demo")
            #expect(model.message?.contains("Chess") == true)
            #expect(home.exists(appURL("Demo", home)), "Nothing moves by itself")
        }
    }

    /// An app writes its settings once more when it quits, and an update may be installed then too.
    @Test func movesAnAppThatWasUpdatedAndWroteItsSettings() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let settings = try home.file("Library/Preferences/com.acme.demo.plist")
            let model = await loaded(home, selecting: "Demo")
            try FileManager.default.moveItem(at: appURL("Demo", home), to: home.root.appending(path: "old"))
            try home.install("Demo", id: "com.acme.demo", version: "2")
            try home.file("Library/Preferences/com.acme.demo.plist", "written while quitting")

            await model.uninstall(using: home.history)

            #expect(model.result?.failures.isEmpty == true)
            #expect(!home.exists(appURL("Demo", home)) && !home.exists(settings))
        }
    }

    @Test func keepsAnotherAppThatTookThePlace() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            try home.install("Demo", id: "org.other.demo")

            await model.uninstall(using: home.history)

            #expect(home.exists(appURL("Demo", home)))
            #expect(home.exists(cache), "Data stays when its app did not move")
            #expect(model.result?.failures.map(\.kind) == [.changed])
            #expect(home.history.batches.isEmpty)
        }
    }

    @Test func keepsDataThatASecondCopyNowUses() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            try home.install("Demo Beta", id: "com.acme.demo")

            await model.uninstall(using: home.history)

            #expect(!home.exists(appURL("Demo", home)))
            #expect(home.exists(cache))
            #expect(model.result?.failures.map(\.kind) == [.changed])
        }
    }

    @Test func batchKeepsTheAppThatWasReplacedWithItsData() async throws {
        try await TestHome.run { home in
            try home.install("One", id: "com.acme.one")
            try home.install("Two", id: "com.acme.two")
            let one = try home.file("Library/Caches/com.acme.one/a"), two = try home.file("Library/Caches/com.acme.two/a")
            let model = await loaded(home, selecting: "One", "Two")
            #expect(model.isBatch)
            let plan = model.plan
            try home.install("Two", id: "org.other.two")

            await model.uninstall(plan, using: home.history)

            #expect(!home.exists(appURL("One", home)) && !home.exists(one))
            #expect(home.exists(appURL("Two", home)) && home.exists(two))
            #expect(model.selectedApps.map(\.name) == ["Two"])
        }
    }

    @Test func dataOnlyLeavesTheApp() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            model.keepsApp = true

            await model.uninstall(using: home.history)

            #expect(home.exists(appURL("Demo", home)) && !home.exists(cache))
            #expect(!model.keepsApp, "The next click must not mean the same by accident")
        }
    }

    @Test func anotherSelectionForgetsTheChoices() async throws {
        try await TestHome.run { home in
            try home.install("One", id: "com.acme.one")
            try home.install("Two", id: "com.acme.two")
            try home.file("Library/Caches/com.acme.one/a")
            let model = await loaded(home, selecting: "One")
            model.keepsApp = true
            #expect(!model.chosenLeftovers.isEmpty)

            model.selectedIDs = Set(model.apps.filter { $0.name == "Two" }.map(\.id))
            await model.findLeftovers()

            #expect(model.chosenLeftovers.isEmpty && !model.keepsApp)
        }
    }

    @Test func aSuccessfulMoveClearsAnOlderMessage() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            model.review([appURL("Demo", home), appURL("Missing", home)])
            await model.load()
            #expect(model.message != nil)
            // The app stays selected, so no new selection clears the message.
            model.keepsApp = true

            await model.uninstall(using: home.history)

            #expect(!home.exists(cache) && model.result?.failures.isEmpty == true)
            #expect(model.message == nil)
        }
    }

    @Test func keepsTheDataOnScreenWhileTheListLoadsAgain() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            #expect(model.leftovers.count == 1)

            let loading = Task { await model.load(refresh: true) }
            while !model.isLoading { await Task.yield() }
            #expect(model.leftovers.count == 1 || model.isFindingLeftovers, "The page would say that there is no data")
            await loading.value

            #expect(model.leftovers.count == 1)
        }
    }

    /// The data stays on screen while the list loads, so a tick can be taken off then.
    @Test(arguments: ["1", "2"])
    func loadingTheListAgainDoesNotTickWhatTheUserLeftOut(version: String) async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a").deletingLastPathComponent()
            let settings = try home.file("Library/Preferences/com.acme.demo.plist")
            let model = await loaded(home, selecting: "Demo")
            #expect(model.chosenLeftovers == [cache.path, settings.path])
            model.chosenLeftovers.remove(settings.path)
            try home.install("Demo", id: "com.acme.demo", version: version)

            await model.load(refresh: true)

            #expect(model.chosenLeftovers == [cache.path])
            await model.uninstall(using: home.history)
            #expect(home.exists(settings) && !home.exists(cache))
        }
    }

    @Test func findsTheDataOfASelectedAppThatWasUpdated() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let cache = try home.file("Library/Caches/com.acme.demo/a")
            let model = await loaded(home, selecting: "Demo")
            try home.install("Demo", id: "com.acme.demo", version: "2")

            // As on coming back to the page: the selection is still the same.
            await model.load()

            #expect(model.selected?.version == "2")
            #expect(model.leftovers.map(\.path) == [cache.deletingLastPathComponent().path])
            #expect(model.removalCount == 2)
        }
    }
}
