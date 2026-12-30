// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct UninstallExplainTests {
    let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    private func app(_ name: String, _ id: String) -> InstalledApp {
        .init(url: sandbox.apps.appending(path: name + ".app"), name: name, bundleID: id, version: "1", build: "1",
              feedURL: nil, isAppStore: false, lastUsed: nil)
    }

    private func systemFiles(_ app: InstalledApp) -> [String] {
        let library = sandbox.root.appending(path: "SystemLibrary").path
        return SystemFiles(library: URL(filePath: library)).paths(of: app).map { String($0.dropFirst(library.count + 1)) }
    }

    @Test func findsSystemFilesByExactIdentifier() throws {
        for path in ["LaunchDaemons/com.acme.demo.plist", "LaunchDaemons/com.acme.demo.other.plist", "Application Support/Demo/x",
                     "PrivilegedHelperTools/com.acme.helper", "PrivilegedHelperTools/com.apple.tool"] {
            try sandbox.file("../SystemLibrary/" + path)
        }
        let demo = app("Demo", "com.acme.demo")
        #expect(systemFiles(demo) == ["LaunchDaemons/com.acme.demo.plist"])
        // Helpers the app declares count too, but never Apple's or a path.
        let helpers = ["com.acme.helper": "", "com.apple.tool": "", "../Application Support/Demo": ""]
        let info = try PropertyListSerialization.data(fromPropertyList: ["SMPrivilegedExecutables": helpers], format: .xml, options: 0)
        try FileManager.default.createDirectory(at: demo.url.appending(path: "Contents"), withIntermediateDirectories: true)
        try info.write(to: demo.url.appending(path: "Contents/Info.plist"))
        #expect(systemFiles(demo) == ["LaunchDaemons/com.acme.demo.plist", "PrivilegedHelperTools/com.acme.helper"])
        #expect(systemFiles(app("X", "../../etc")).isEmpty)
    }

    @Test func findsSystemJobsThatRunFromInsideTheApp() throws {
        let demo = app("Demo", "com.acme.demo")
        let job: [String: Any] = ["Label": "com.other.name", "ProgramArguments": [demo.url.path + "/Contents/Resources/daemon"]]
        let other: [String: Any] = ["Label": "com.other.two", "Program": demo.url.path + " Two.app/daemon"]
        for (name, plist) in [("com.other.name", job), ("com.other.two", other)] {
            let file = try sandbox.file("../SystemLibrary/LaunchDaemons/\(name).plist")
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
        }
        #expect(systemFiles(demo) == ["LaunchDaemons/com.other.name.plist"])
    }

    @Test func findsJobsThatSayTheyBelongToTheApp() throws {
        try sandbox.file("../SystemLibrary/PrivilegedHelperTools/other.helper")
        try sandbox.file("../SystemLibrary/PrivilegedHelperTools/shared.helper")
        func write(_ folder: String, _ name: String, _ owners: [String]) throws {
            let tool = sandbox.root.appending(path: "SystemLibrary/PrivilegedHelperTools/\(name)").path
            let plist: [String: Any] = ["Label": name, "Program": tool, "AssociatedBundleIdentifiers": owners]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: try sandbox.file("\(folder)/\(name).plist"))
        }
        for folder in ["../SystemLibrary/LaunchDaemons", "Library/LaunchAgents"] {
            try write(folder, "other.helper", ["com.acme.demo"])
            // Another app needs it too.
            try write(folder, "shared.helper", ["com.acme.demo", "com.acme.two"])
        }
        let demo = app("Demo", "com.acme.demo")
        #expect(systemFiles(demo) == ["LaunchDaemons/other.helper.plist", "PrivilegedHelperTools/other.helper"])
        let catalog = AppCatalog(folders: [], library: sandbox.home.appending(path: "Library"))
        let jobs = catalog.places(of: demo, installed: [demo]).filter { $0.reason == .backgroundJob }.map { URL(filePath: $0.path).lastPathComponent }
        #expect(jobs == ["other.helper.plist"])
        let copy = InstalledApp(url: sandbox.apps.appending(path: "Demo 2.app"), name: "Demo 2", bundleID: "com.acme.demo", version: "2", build: "2",
                                feedURL: nil, isAppStore: false, lastUsed: nil)
        #expect(!catalog.places(of: demo, installed: [demo, copy]).contains { $0.reason == .backgroundJob })
    }

    @Test func searchesBothNamesAndTheIdentifier() {
        var demo = app("Demo", "com.acme.demo")
        demo.localizedName = "Bản thử"
        #expect(demo.displayName == "Bản thử")
        #expect(demo.matches("ban thu") && demo.matches("demo") && demo.matches("acme"))
        #expect(!demo.matches("other"))
    }

    /// Second line of defence, should a system file ever end up in a request.
    @Test func systemFilesAreRefusedForEveryPurpose() {
        for purpose in [PathGuard.Purpose.cache, .userFile, .leftover, .app] {
            #expect(throws: PathRejection.outsideAllowedArea) { try PathGuard().validate("/Library/Preferences", for: purpose) }
        }
    }

    @Test func saysWhatDataIsAndWhyItMatched() async throws {
        for path in ["Caches/com.acme.demo/x", "Application Support/Demo/x", "Group Containers/T1.com.acme.demo/x"] {
            try sandbox.file("Library/" + path)
        }
        let demo = app("Demo", "com.acme.demo")
        let catalog = AppCatalog(folders: [], library: sandbox.home.appending(path: "Library"))
        let found = await catalog.leftovers(of: demo, installed: [demo]).items
        #expect(found.map(\.kind) == [.cache, .supportFiles, .sharedContainer])
        #expect(found.map(\.reason) == [.identifier, .name, .relatedIdentifier])
        #expect(found.map(\.isCertain) == [true, false, false])
        let withCopy = await catalog.leftovers(of: demo, installed: [demo, app("Demo 2", "com.acme.demo")]).items
        #expect(withCopy.first?.reason == .otherCopy)
    }

    /// A container that Roly may not read is listed with no size, which must not pass for empty.
    @Test func tellsWhenTheSizeOfAContainerIsHidden() async throws {
        for path in ["Caches/com.acme.demo/x", "Containers/com.acme.demo/Data/x"] { try sandbox.file("Library/" + path) }
        let library = sandbox.home.appending(path: "Library")
        let container = library.appending(path: "Containers/com.acme.demo").path
        let demo = app("Demo", "com.acme.demo"), catalog = AppCatalog(folders: [], library: library)
        #expect(await catalog.leftovers(of: demo, installed: [demo]).items.allSatisfy { !$0.isSizeHidden })
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: container)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: container) }
        #expect(await catalog.leftovers(of: demo, installed: [demo]).items.filter(\.isSizeHidden).map(\.path) == [container])
    }

    @Test func findsDataUnderAnotherNameThanTheApp() async throws {
        let library = sandbox.home.appending(path: "Library")
        for path in ["Application Support/Code/x", "Caches/Google/Chrome/x", "Application Support/Google/Chrome/x", "Application Support/Google/Drive/x",
                     "Application Support/JetBrains/IdeaIC2026.2/x", "Application Support/JetBrains/PyCharm2026.2/x", "Application Support/Electron/x"] {
            try sandbox.file("Library/" + path)
        }
        func install(_ name: String, _ id: String, inner: String, product: String? = nil) throws {
            let contents = sandbox.apps.appending(path: name + ".app/Contents")
            try FileManager.default.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": id, "CFBundleName": inner]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
            if let product { try Data(#"{"dataDirectoryName":"\#(product)"}"#.utf8).write(to: contents.appending(path: "Resources/product-info.json")) }
        }
        try install("Visual Studio Code", "com.microsoft.VSCode", inner: "Code")
        try install("Google Chrome", "com.google.Chrome", inner: "Chrome")
        try install("IntelliJ IDEA CE", "com.jetbrains.intellij.ce", inner: "IntelliJ IDEA", product: "IdeaIC2026.2")
        try install("Home Made", "com.acme.made", inner: "Electron")
        try install("Path", "com.acme.path", inner: "../Preferences")
        let catalog = AppCatalog(folders: [sandbox.apps], library: library)
        let installed = await catalog.installedApps()
        func found(_ id: String) async throws -> [String] {
            let app = try #require(installed.first { $0.bundleID == id })
            let items = await catalog.leftovers(of: app, installed: installed).items
            // Nothing found by such a name is ticked, or taken along when several apps go at once.
            #expect(items.allSatisfy { !$0.isCertain && !$0.startsTicked && $0.kind != nil })
            return items.map { String($0.path.dropFirst(library.path.count + 1)) }
        }
        #expect(try await found("com.microsoft.VSCode") == ["Application Support/Code"])
        #expect(try await found("com.google.Chrome") == ["Application Support/Google/Chrome", "Caches/Google/Chrome"])
        #expect(try await found("com.jetbrains.intellij.ce") == ["Application Support/JetBrains/IdeaIC2026.2"])
        #expect(try await found("com.acme.made").isEmpty)
        #expect(try await found("com.acme.path").isEmpty)
        // Another app that calls itself the same may own the folder.
        try install("Code Two", "com.acme.code", inner: "Code")
        let more = await catalog.installedApps()
        let code = try #require(more.first { $0.bundleID == "com.microsoft.VSCode" })
        #expect(await catalog.leftovers(of: code, installed: more).items.isEmpty)
    }

    /// The stable and the beta version of an Electron app often name the folder for their updates the same.
    @Test func aSharedUpdateFolderIsNotTicked() async throws {
        try sandbox.file("Library/Caches/chat-updater/pending/x")
        try sandbox.file("Library/Application Support/Chat/x")
        var chat = app("Chat", "com.acme.chat"), beta = app("Chat Beta", "com.acme.chat.beta")
        chat.updateFolder = "chat-updater"
        (beta.updateFolder, beta.innerName) = ("chat-updater", "Chat")
        let catalog = AppCatalog(folders: [], library: sandbox.home.appending(path: "Library"))
        #expect(await catalog.leftovers(of: beta, installed: [chat, beta]).items.map(\.reason) == [.otherCopy])
        // The beta calls itself "Chat" as well, so its data may be in that folder.
        #expect(await catalog.leftovers(of: chat, installed: [chat, beta]).items.map(\.reason) == [.otherCopy])
        #expect(await catalog.leftovers(of: chat, installed: [chat]).items.map(\.reason) == [.updates, .name])
    }

    /// Homebrew can leave the old version behind as a real folder when an update could not clean up.
    @Test func anInterruptedUpgradeDoesNotHideARemovedApp() throws {
        let room = sandbox.root.appending(path: "Caskroom"), files = FileManager.default
        try files.createDirectory(at: room.appending(path: "demo/1.0.upgrading/Demo.app/Contents"), withIntermediateDirectories: true)
        try files.createDirectory(at: room.appending(path: "demo/2.0"), withIntermediateDirectories: true)
        let installed = sandbox.apps.appending(path: "Demo.app")
        try files.createDirectory(at: installed, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: room.appending(path: "demo/2.0/Demo.app"), withDestinationURL: installed)
        let record = HomebrewRecord(caskrooms: [room])
        #expect(record.stale(["demo"]).isEmpty)
        try files.removeItem(at: installed)
        #expect(record.stale(["demo"]) == ["demo"])
    }

    @Test func offersHomebrewOnlyWhenEveryAppOfACaskIsGone() throws {
        let room = sandbox.root.appending(path: "Caskroom"), files = FileManager.default
        for (cask, name) in [("pair", "One"), ("pair", "Two"), ("solo", "Three")] {
            let folder = room.appending(path: cask + "/1.0")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = sandbox.apps.appending(path: name + ".app")
            try files.createDirectory(at: target, withIntermediateDirectories: true)
            try files.createSymbolicLink(at: folder.appending(path: name + ".app"), withDestinationURL: target)
        }
        try files.createSymbolicLink(at: room.appending(path: "alias"), withDestinationURL: room.appending(path: "solo"))
        let record = HomebrewRecord(caskrooms: [room])
        let path = sandbox.apps.path
        #expect(record.casks() == [path + "/One.app": "pair", path + "/Two.app": "pair", path + "/Three.app": "solo"])
        #expect(record.stale(["pair", "solo"]).isEmpty)
        for name in ["One", "Three"] { try files.removeItem(at: sandbox.apps.appending(path: name + ".app")) }
        #expect(record.stale(["pair", "solo"]) == ["solo"])
    }

    @Test func theCommandHoldsOnlyPlainCaskNames() {
        #expect(HomebrewRecord.uninstallCommand(["a-b", "font@1"]) == "brew uninstall --cask --force a-b font@1")
        #expect(HomebrewRecord.uninstallCommand(["x; rm -rf ~", "--zap", "$(a)"]) == nil)
        #expect(HomebrewRecord.uninstallCommand([]) == nil)
    }

    @Test func alwaysSkipIsSortedByName() {
        #expect(ProtectedPaths.byName(["/a/z", "/z/B", "/y/a", "/b/z"]) == ["/y/a", "/z/B", "/a/z", "/b/z"])
    }
}
