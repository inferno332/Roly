// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct RecheckTests {
    let sandbox: Sandbox
    let catalog: AppCatalog
    let demo: InstalledApp

    init() throws {
        sandbox = try Sandbox()
        catalog = AppCatalog(folders: [sandbox.apps], library: sandbox.home.appending(path: "Library"), homebrew: HomebrewRecord(caskrooms: []))
        demo = Self.app("Demo", "com.acme.demo", in: sandbox)
    }

    private static func app(_ name: String, _ id: String, in sandbox: Sandbox) -> InstalledApp {
        .init(url: sandbox.apps.appending(path: name + ".app"), name: name, bundleID: id, version: "1",
              build: "1", feedURL: nil, isAppStore: false, lastUsed: nil)
    }

    private func job(_ name: String, starts program: String) throws {
        let file = try sandbox.file("Library/LaunchAgents/\(name).plist")
        try PropertyListSerialization.data(fromPropertyList: ["Label": name, "Program": program], format: .xml, options: 0).write(to: file)
    }

    @Test(arguments: ["com.acme.demo", "com.acme.updater"])
    func refusesAJobThatNowStartsAnotherProgram(_ name: String) async throws {
        try job(name, starts: demo.url.path + "/Contents/MacOS/helper")
        let data = await catalog.leftovers(of: demo, installed: [demo]).items
        #expect(data.map(\.reason) == [.backgroundJob])
        #expect(catalog.recheck(data, of: demo, installed: [demo]).items == data)

        try job(name, starts: "/usr/local/bin/other")
        let (items, failures) = catalog.recheck(data, of: demo, installed: [demo])
        #expect(items.isEmpty)
        #expect(failures.map(\.kind) == [.changed])
    }

    @Test func refusesAFolderThatANewAppOfTheSameNameUses() async throws {
        try sandbox.file("Library/Application Support/Demo/a")
        let data = await catalog.leftovers(of: demo, installed: [demo]).items
        #expect(data.map(\.reason) == [.name])
        let other = InstalledApp(url: sandbox.home.appending(path: "Demo.app"), name: "Demo", bundleID: "org.other.demo", version: "1",
                                 build: "1", feedURL: nil, isAppStore: false, lastUsed: nil)
        #expect(catalog.recheck(data, of: demo, installed: [demo, other]).failures.count == 1)
    }

    @Test func acceptsDataWhoseOtherCopyIsGone() async throws {
        try sandbox.file("Library/Caches/com.acme.demo/a")
        let copy = Self.app("Demo 2", "com.acme.demo", in: sandbox)
        let data = await catalog.leftovers(of: demo, installed: [demo, copy]).items
        #expect(data.map(\.reason) == [.otherCopy])
        #expect(catalog.recheck(data, of: demo, installed: [demo]).items == data)
    }

    @Test func leavesMissingDataToTheMove() async throws {
        try sandbox.file("Library/Caches/com.acme.demo/a")
        try job("com.acme.updater", starts: demo.url.path + "/helper")
        let data = await catalog.leftovers(of: demo, installed: [demo]).items
        try FileManager.default.removeItem(at: sandbox.home.appending(path: "Library"))
        #expect(catalog.recheck(data, of: demo, installed: [demo]).failures.isEmpty)
    }
}
