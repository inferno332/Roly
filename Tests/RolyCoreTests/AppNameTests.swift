// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import RolyCore

struct AppNameTests {
    private func install(_ name: String, with resource: String?, in sandbox: Sandbox) throws {
        let contents = sandbox.apps.appending(path: name + ".app/Contents")
        let file = contents.appending(path: "Resources/" + (resource ?? "en.lproj/Main.strings"))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        let info = ["CFBundleIdentifier": "com.acme." + name.lowercased(), "CFBundleDisplayName": name]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
    }

    /// macOS registers an app that it is asked about for the first time. Once, ten tests at a time waited for that and all of them hung.
    @Test func asksMacOSOnlyForAnAppThatHasTranslatedNames() async throws {
        let sandbox = try Sandbox()
        try install("Plain", with: nil, in: sandbox)
        try install("Strings", with: "vi.lproj/InfoPlist.strings", in: sandbox)
        try install("Table", with: "InfoPlist.loctable", in: sandbox)
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        var catalog = AppCatalog(folders: [sandbox.apps], library: sandbox.home, homebrew: HomebrewRecord(caskrooms: []))
        catalog.finderName = { path in
            asked.withLock { $0.append((path as NSString).lastPathComponent) }
            return path.hasSuffix("Table.app") ? "Bảng.app" : (path as NSString).lastPathComponent
        }

        let apps = await catalog.installedApps()

        #expect(asked.withLock { $0.sorted() } == ["Strings.app", "Table.app"])
        #expect(Set(apps.map(\.displayName)) == ["Plain", "Strings", "Bảng"])
        #expect(apps.first { $0.name == "Strings" }?.localizedName == nil)
    }
}
