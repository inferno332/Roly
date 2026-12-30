// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct UpdateCoverageTests {
    private func app(_ name: String, store: Bool = false, brewed: Bool = false, electron: Bool = false) -> InstalledApp {
        var app = InstalledApp(url: URL(filePath: "/Applications/\(name).app"), name: name, bundleID: "x.\(name)", version: "1.0", build: "1",
                               feedURL: nil, isAppStore: store, lastUsed: nil)
        if brewed { app.cask = name.lowercased() }
        if electron { app.electronFeed = ElectronFeed.parse("provider: github\nowner: a\nrepo: b") }
        return app
    }

    @Test func findsTheAppThroughTheCaskroomLink() throws {
        let sandbox = try Sandbox()
        let version = sandbox.home.appending(path: "ghostty/1.0")
        try FileManager.default.createDirectory(at: version, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: version.appending(path: "Ghostty.app").path, withDestinationPath: "/Applications/Ghostty.app")
        #expect(UpdateChecker.apps(ofCask: "ghostty", in: [sandbox.home]) == [URL(filePath: "/Applications/Ghostty.app")])
        #expect(UpdateChecker.apps(ofCask: "missing", in: [sandbox.home]).isEmpty)
        // Homebrew replaces all apps of a cask at once.
        try FileManager.default.createSymbolicLink(atPath: version.appending(path: "Boo.app").path, withDestinationPath: "/Applications/Boo.app")
        #expect(UpdateChecker.apps(ofCask: "ghostty", in: [sandbox.home]).map(\.lastPathComponent) == ["Boo.app", "Ghostty.app"])
    }

    /// macOS starts an app that still lies where it was downloaded from a copy with a made-up place.
    @Test func anAppThatRunsFromAMadeUpPlaceIsKnown() {
        let copy = "/private/var/folders/ab/c/T/AppTranslocation/0A1B2C3D-0000-0000-0000-000000000000/d/Acme.app"
        #expect(InstalledApp.isSame(running: copy, as: "/Users/x/Downloads/Acme.app"))
        #expect(!InstalledApp.isSame(running: copy, as: "/Users/x/Downloads/Other.app"))
        #expect(InstalledApp.isSame(running: "/Applications/Acme.app", as: "/Applications/Acme.app"))
        #expect(!InstalledApp.isSame(running: "/Applications/Acme.app", as: "/Users/x/Downloads/Acme.app"))
    }

    @Test func sortsAppsIntoUpToDateAndNoSource() {
        let store = app("Store", store: true), brewed = app("Brewed", brewed: true), electron = app("Chat", electron: true)
        let bare = app("Bare"), outdated = app("Old", store: true), broken = app("Down", store: true)
        let apps = [store, brewed, electron, bare, outdated, broken]
        var check = UpdateCheck()
        check.updates = [AppUpdate(name: "Old", current: "1", latest: "2", source: .appStore(page: URL(string: "https://apps.apple.com/x")!), app: outdated.url)]
        check.failed = ["Down"]
        #expect(UpdateCoverage.upToDate(apps: apps, check: check, homebrewAnswered: true).map(\.name) == ["Store", "Brewed", "Chat"])
        #expect(UpdateCoverage.upToDate(apps: apps, check: check, homebrewAnswered: false).map(\.name) == ["Store", "Chat"])
        #expect(UpdateCoverage.withoutSource(apps: apps).map(\.name) == ["Bare"])
    }

    /// Installs an app the way Homebrew does, and Homebrew itself. Returns the folder with the casks.
    private func brew(_ name: String, _ version: String, in prefix: String, of sandbox: Sandbox) throws -> URL {
        let files = FileManager.default, prefix = sandbox.root.appending(path: prefix), room = prefix.appending(path: "Caskroom")
        let contents = sandbox.apps.appending(path: name + ".app/Contents"), folder = room.appending(path: "\(name.lowercased())/\(version)")
        for folder in [contents, folder, prefix.appending(path: "bin")] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.acme.\(name)"], format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        try files.createSymbolicLink(atPath: folder.path + "/\(name).app", withDestinationPath: sandbox.apps.path + "/\(name).app")
        files.createFile(atPath: prefix.path + "/bin/brew", contents: Data(), attributes: [.posixPermissions: 0o755])
        return room
    }

    private func installed(_ rooms: [URL], in sandbox: Sandbox) async -> [InstalledApp] {
        await AppCatalog(folders: [sandbox.apps], library: sandbox.home, homebrew: HomebrewRecord(caskrooms: rooms)).installedApps()
    }

    /// Homebrew never lists a cask without a version as outdated, so its silence says nothing.
    @Test func aCaskWithoutAVersionIsNotUpToDate() async throws {
        let sandbox = try Sandbox(), room = try brew("Nightly", "latest", in: "brew", of: sandbox)
        _ = try brew("Stable", "1.0", in: "brew", of: sandbox)
        let apps = await installed([room], in: sandbox)
        #expect(apps.map(\.isHomebrew) == [true, true])
        #expect(UpdateCoverage.upToDate(apps: apps, check: UpdateCheck(), homebrewAnswered: true).map(\.name) == ["Stable"])
        #expect(UpdateCoverage.withoutSource(apps: apps).map(\.name) == ["Nightly"])
    }

    /// A Mac with an Apple chip can still have the Homebrew of its Intel days. Only the first one is asked.
    @Test func aCaskOfASecondHomebrewIsNotUpToDate() async throws {
        let sandbox = try Sandbox()
        let first = try brew("Stable", "1.0", in: "opt", of: sandbox), second = try brew("Old", "1.0", in: "usr", of: sandbox)
        let apps = await installed([first, second], in: sandbox)
        #expect(apps.map(\.isHomebrew) == [true, true])
        #expect(UpdateCoverage.upToDate(apps: apps, check: UpdateCheck(), homebrewAnswered: true).map(\.name) == ["Stable"])
        #expect(UpdateCoverage.withoutSource(apps: apps).map(\.name) == ["Old"])
        // On its own it is the one that is asked.
        try FileManager.default.removeItem(at: first.deletingLastPathComponent().appending(path: "bin/brew"))
        #expect(UpdateCoverage.withoutSource(apps: await installed([first, second], in: sandbox)).map(\.name) == ["Stable"])
    }

    @Test func asksForTheFileOfThisChipWhenThereIsNoneForAll() async throws {
        var chat = app("Chat")
        chat.electronFeed = ElectronFeed.parse("provider: generic\nurl: https://updates.acme.com/mac")
        let chip = try #require(chat.electronFeed?.chipURL)
        func check(missing: URLError.Code) async -> UpdateCheck {
            await UpdateChecker { url in
                guard url == chip else { throw URLError(missing) }
                return Data("version: 1.1\n".utf8)
            }.online(for: [chat])
        }
        #expect(await check(missing: .badServerResponse).updates.map(\.latest) == ["1.1"])
        // Without a connection the second address is not worth a try.
        #expect(await check(missing: .notConnectedToInternet).failed == ["Chat"])
    }

    @Test func readsElectronFeeds() throws {
        let github = try #require(ElectronFeed.parse("provider: github\nowner: acme\nrepo: chat\nupdaterCacheDirName: chat-updater\n"))
        #expect(github.latestURL.absoluteString == "https://api.github.com/repos/acme/chat/releases/latest")
        let json = #"{"tag_name":"v2.1.0","html_url":"https://github.com/acme/chat/releases/tag/v2.1.0"}"#
        let latest = try #require(github.latest(in: Data(json.utf8)))
        #expect(latest.version == "2.1.0")
        #expect(latest.notes?.host() == "github.com")

        let generic = try #require(ElectronFeed.parse("provider: generic\nurl: 'https://updates.acme.com/mac'\n"))
        #expect(generic.latestURL.absoluteString == "https://updates.acme.com/mac/latest-mac.yml")
        #expect(generic.latest(in: Data("version: 3.0.1\nfiles:\n  - url: a.zip\n".utf8))?.version == "3.0.1")

        #expect(ElectronFeed.parse("provider: generic\nurl: http://insecure.example") == nil)
        #expect(ElectronFeed.parse("provider: github\nowner: a/../b\nrepo: c") == nil)
        #expect(ElectronFeed.parse("provider: github\nowner: a\nrepo: b\nchannel: beta") == nil)
    }
}
