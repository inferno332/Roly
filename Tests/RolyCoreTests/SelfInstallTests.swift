// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct SelfInstallTests {
    /// A throwaway folder that stands in for the home folder, with the Trash as a plain folder in it.
    private struct Place {
        let home = URL.temporaryDirectory.appending(path: "SelfInstallTests-\(UUID().uuidString)")
        var downloads: URL { home.appending(path: "Downloads") }
        var apps: URL { home.appending(path: "Applications") }
        var trash: URL { home.appending(path: "Trash") }

        init() throws {
            for folder in [downloads, apps, trash] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        }

        @discardableResult
        func app(_ name: String, in folder: URL, id: String = "dev.test.roly", build: String) throws -> URL {
            let app = folder.appending(path: name), contents = app.appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": id, "CFBundleVersion": build]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
            let mark = Array("0081;x;Safari;".utf8)
            for path in [app.path, contents.appending(path: "Info.plist").path] { setxattr(path, "com.apple.quarantine", mark, mark.count, 0, 0) }
            return app
        }

        func install(_ bundle: URL) -> SelfInstall {
            let trash = trash
            return SelfInstall(bundle: bundle, home: home, folders: [URL(filePath: "/System"), apps]) {
                let trashed = trash.appending(path: $0.lastPathComponent)
                try FileManager.default.moveItem(at: $0, to: trashed)
                return trashed
            }
        }

        func build(_ app: URL) -> String? {
            (NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")))?["CFBundleVersion"] as? String
        }

        func names(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
        func remove() { try? FileManager.default.removeItem(at: home) }
    }

    @Test func copiesADownloadAndClearsItsMark() throws {
        let place = try Place()
        defer { place.remove() }
        let download = try place.app("Roly 2.app", in: place.downloads, build: "7")
        let install = place.install(download)
        #expect(install.isUseful)

        let app = try install.install()

        #expect(app.lastPathComponent == "Roly.app" && place.names(place.apps) == ["Roly.app"])
        #expect(place.names(place.downloads) == ["Roly 2.app"], "The download stays")
        for path in [app.path, app.appending(path: "Contents/Info.plist").path] {
            #expect(getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) == -1)
        }
        #expect(!install.isUseful, "It is installed now")
    }

    @Test func putsAnOlderCopyInTheTrash() throws {
        let place = try Place()
        defer { place.remove() }
        let old = try place.app("Roly.app", in: place.apps, build: "6")
        let install = place.install(try place.app("Roly.app", in: place.downloads, build: "7"))
        #expect(install.isUseful)

        #expect(place.build(try install.install()) == "7")
        #expect(place.build(place.trash.appending(path: old.lastPathComponent)) == "6")
    }

    @Test func putsTheOlderCopyBackWhenTheNewOneCannotTakeItsPlace() throws {
        let place = try Place()
        defer { place.remove() }
        let old = try place.app("Roly.app", in: place.apps, build: "6")
        let download = try place.app("Roly.app", in: place.downloads, build: "7")
        let (apps, trash) = (place.apps, place.trash)
        let install = SelfInstall(bundle: download, home: place.home, folders: [apps]) { app in
            let trashed = trash.appending(path: app.lastPathComponent)
            try FileManager.default.moveItem(at: app, to: trashed)
            // Takes the new copy away, so the last step fails.
            for name in try FileManager.default.contentsOfDirectory(atPath: apps.path) { try FileManager.default.removeItem(at: apps.appending(path: name)) }
            return trashed
        }

        #expect(throws: (any Error).self) { try install.install() }
        #expect(place.build(old) == "6" && place.names(place.apps) == ["Roly.app"] && place.names(place.trash).isEmpty)
    }

    /// Released copies had a placeholder ID.
    @Test func replacesACopyWithTheEarlierID() throws {
        let place = try Place()
        defer { place.remove() }
        try place.app("Roly.app", in: place.apps, id: SettingsMove.placeholder, build: "6")
        let install = place.install(try place.app("Roly.app", in: place.downloads, id: "com.example.roly", build: "7"))
        #expect(place.build(try install.install()) == "7")
        #expect(SettingsMove.ownIDs("dev.local.rolycheck") == ["dev.local.rolycheck"], "A copy for a test is another app")
    }

    @Test func leavesAnotherAppAlone() throws {
        let place = try Place()
        defer { place.remove() }
        let other = try place.app("Roly.app", in: place.apps, id: "com.acme.roly", build: "1")
        let install = place.install(try place.app("Roly.app", in: place.downloads, build: "7"))

        #expect(throws: (any Error).self) { try install.install() }
        #expect(place.build(other) == "1" && place.names(place.apps) == ["Roly.app"] && place.names(place.trash).isEmpty)
    }

    @Test func doesNotAskWhereItCanUpdate() throws {
        let place = try Place()
        defer { place.remove() }
        #expect(!place.install(try place.app("Roly.app", in: place.home, build: "7")).isUseful)
        #expect(!place.install(place.downloads.appending(path: "roly-tool")).isUseful, "Not an app")
        try place.app("Roly.app", in: place.apps, build: "8")
        #expect(!place.install(try place.app("Roly.app", in: place.downloads, build: "7")).isUseful, "A newer one is installed")
    }
}
