// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct RemovedAppsModelTests {
    /// Three apps that each have a cache, and a model that knows them.
    private func watching(_ home: TestHome) async throws -> RemovedAppsModel {
        for name in ["One", "Two", "Stays"] {
            try home.install(name, id: "com.acme." + name)
            try home.file("Library/Caches/com.acme.\(name)/a")
        }
        let catalog = AppCatalog(folders: [home.apps], library: home.home.appending(path: "Library"), homebrew: HomebrewRecord(caskrooms: []))
        let model = RemovedAppsModel(history: home.history, catalog: catalog, home: home.home, patience: .zero)
        model.roster = AppRoster(await catalog.installedApps())
        return model
    }

    private func remove(_ name: String, from home: TestHome) throws -> String {
        let app = home.apps.appending(path: name + ".app")
        try FileManager.default.removeItem(at: app)
        return app.path
    }

    /// The second app goes while Roly still looks for the data of the first one.
    @Test func aSecondRemovalDoesNotCutTheFirstOneShort() async throws {
        try await TestHome.run { home in
            let model = try await watching(home)
            let one = try remove("One", from: home)
            model.foldersChanged()
            await wait { model.roster?.known.count == 2 }
            let two = try remove("Two", from: home)
            model.foldersChanged()

            await wait { model.found.count == 2 }
            for id in [one, two] { #expect((model.found[id]?.leftovers.first?.size ?? 0) > 0, "A search that was cut short finds no size") }
        }
    }

    @Test func anAppThatCameBackIsNoticedWhenItGoesAgain() async throws {
        try await TestHome.run { home in
            let model = try await watching(home)
            let app = home.apps.appending(path: "One.app")
            _ = await home.history.remove([.init(path: app.path, size: 1, purpose: .app)], title: "One")
            #expect(!FileManager.default.fileExists(atPath: app.path))
            model.foldersChanged()
            await wait { model.roster?.known.count == 2 }

            try home.install("One", id: "com.acme.One")
            model.foldersChanged()
            await wait { model.roster?.known.count == 3 }
            #expect(model.found.isEmpty, "Uninstalling with Roly already showed the data")

            let one = try remove("One", from: home)
            model.foldersChanged()
            await wait { model.found.count == 1 }
            #expect(model.found[one] != nil)
        }
    }

    @Test func aSecondNoticeWaitsForTheFirstOne() async throws {
        try await TestHome.run { home in
            let model = try await watching(home)
            let one = try remove("One", from: home), two = try remove("Two", from: home)
            model.foldersChanged()
            await wait { model.found.count == 2 }

            model.review(one)
            model.chosen = ["ticked"]
            model.review(two)
            model.review(two)
            #expect(model.reviewing?.id == one && model.chosen == ["ticked"], "What the user is looking at stays")

            model.reviewing = nil
            model.reviewNext()
            #expect(model.reviewing?.id == two && model.chosen.isEmpty)

            model.reviewing = nil
            model.reviewNext()
            #expect(model.reviewing == nil)
        }
    }
}
