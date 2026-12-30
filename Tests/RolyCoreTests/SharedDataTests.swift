// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

/// What an app shares with others is never taken for its own when it is uninstalled.
struct SharedDataTests {
    private let sandbox: Sandbox
    private let library: URL
    init() throws {
        sandbox = try Sandbox()
        library = sandbox.home.appending(path: "Library")
    }

    private func app(_ name: String, _ id: String) -> InstalledApp {
        .init(url: sandbox.apps.appending(path: name + ".app"), name: name, bundleID: id, version: "1", build: "1",
              feedURL: nil, isAppStore: false, lastUsed: nil)
    }

    private func found(_ app: InstalledApp, beside others: [InstalledApp] = []) async -> [String: Leftover.Reason] {
        let items = await AppCatalog(folders: [], library: library).leftovers(of: app, installed: [app] + others).items
        return Dictionary(uniqueKeysWithValues: items.map { (String($0.path.dropFirst(library.path.count + 1)), $0.reason) })
    }

    /// A website that Chrome made an app of is called what its page is called. This folder holds every profile of Chrome.
    @Test(arguments: ["Google", "Microsoft", "Adobe"]) func aWebAppIsNotItsMaker(name: String) async throws {
        try sandbox.file("Library/Application Support/\(name)/Chrome/Default/Bookmarks")
        #expect(await found(app(name, "com.google.Chrome.app.abcdef")).isEmpty)
    }

    /// The disk does not tell capital letters apart.
    @Test func anotherAppMayWriteItsNameInOtherLetters() async throws {
        try sandbox.file("Library/Application Support/Zoom/data")
        #expect(await found(app("Zoom", "com.acme.zoom")) == ["Application Support/Zoom": .name])
        #expect(await found(app("Zoom", "com.acme.zoom"), beside: [app("zoom", "us.other.zoom")]).isEmpty)
    }

    /// The job is named after one app and starts another, such as the one that followed it.
    @Test func aJobThatStartsAnotherAppStays() async throws {
        let next = app("Demo 5", "com.acme.demo5"), demo = app("Demo", "com.acme.demo")
        try job(starting: next.url.path + "/Contents/MacOS/agent")
        #expect(await found(demo, beside: [next]).isEmpty)
        // A helper outside the app is still its own.
        try job(starting: library.path + "/Application Support/Acme/Helper.app/Contents/MacOS/Helper")
        #expect(await found(demo, beside: [next]).keys.sorted() == ["LaunchAgents/com.acme.demo.plist"])
    }

    private func job(starting program: String) throws {
        let job = ["Label": "com.acme.demo", "Program": program]
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
            .write(to: try sandbox.file("Library/LaunchAgents/com.acme.demo.plist"))
    }

    /// The Applications folder in the home folder can lead to another disk.
    @Test func findsAppsBehindALink() async throws {
        let disk = sandbox.root.appending(path: "disk"), contents = disk.appending(path: "Demo.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.acme.demo"], format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        let link = sandbox.home.appending(path: "Applications")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: disk)
        let catalog = AppCatalog(folders: [link], library: library, homebrew: HomebrewRecord(caskrooms: []))
        let apps = await catalog.installedApps()
        #expect(apps.map(\.bundleID) == ["com.acme.demo"])
        let both = AppCatalog(folders: [try #require(PathGuard.canonical(disk.path).map { URL(filePath: $0) }), link], library: library, homebrew: HomebrewRecord(caskrooms: []))
        #expect(await both.installedApps().count == 1, "One folder is a link to the other")
    }

    /// The data belongs to the app on the other disk as well, so nothing is picked by itself.
    @Test func keepsTheDataOfAnAppThatStaysElsewhere() async throws {
        let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "com.acme.demo"], format: .xml, options: 0)
        for place in ["Applications/Demo.app", "disk/Demo.app", ".Trash/Demo.app", "Library/Updater/Demo.app"] { try info.write(to: try sandbox.file(place + "/Contents/Info.plist")) }
        try FileManager.default.createSymbolicLink(at: sandbox.home.appending(path: "Applications/Link.app"),
                                                   withDestinationURL: sandbox.home.appending(path: "disk/Demo.app"))
        try sandbox.file("Library/Preferences/com.acme.demo.plist")
        var catalog = AppCatalog(folders: [sandbox.home.appending(path: "Applications")], library: library, homebrew: HomebrewRecord(caskrooms: []))
        func isPicked(_ name: String, known: [String]) async throws -> Bool {
            let places = known.map { sandbox.home.appending(path: $0) }
            catalog.knownPlaces = { _ in places }
            let app = try #require(await catalog.installedApps().first { $0.name == name })
            return try #require(await catalog.leftovers(of: app, installed: [app]).items.first).startsTicked
        }
        #expect(try await isPicked("Demo", known: ["Applications/Demo.app", ".Trash/Demo.app", "Library/Updater/Demo.app", "gone/Demo.app"]))
        #expect(try await !isPicked("Demo", known: ["Applications/Demo.app", "disk/Demo.app"]))
        #expect(try await !isPicked("Link", known: []))
        let link = sandbox.home.appending(path: "Applications/Link.app").path
        #expect(InstalledApp.isSame(running: try #require(PathGuard.canonical(link)), as: link))
    }
}
