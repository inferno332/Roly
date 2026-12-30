// SPDX-License-Identifier: GPL-3.0-or-later
import CoreGraphics
import Foundation
import Testing
@testable import RolyCore

struct ScannerTests {
    @Test func parsesCleanListAndDropsNestedEntries() {
        let text = """
        # header
        === User essentials ===
        /u/Library/Caches/A  # 334.1MB
        /u/Library/Caches/A/inner  # 4KB, counted under /u/Library/Caches/A
        /u/Library/Caches/A2  # size unknown
        === Developer tools ===
        /u/odd  # name/x  # 546B
        """
        #expect(MolePreview.parseCleanList(text) == [
            .init(section: "User essentials", path: "/u/Library/Caches/A", size: 334_100_000),
            .init(section: "User essentials", path: "/u/Library/Caches/A2", size: 0),
            .init(section: "Developer tools", path: "/u/odd  # name/x", size: 546),
        ])
    }

    @Test func parsesPurgeOutput() {
        let text = "\u{1B}[32m✓\u{1B}[0m [DRY RUN] ~/w/a, b/node_modules, 1.38GB\nWould free: 1GB, 2\n"
        #expect(MolePreview.parsePurge(text, home: "/u") == [
            .init(section: "Project", path: "/u/w/a, b/node_modules", size: 1_380_000_000),
        ])
    }

    @Test func groupsCachesAndSkipsTrash() throws {
        let entries: [PreviewEntry] = [
            .init(section: "App caches", path: "/u/Library/Caches/Foo/a", size: 1),
            .init(section: "App caches", path: "/u/Library/Caches/Foo/b", size: 2),
            .init(section: "User essentials", path: "/u/.Trash/old", size: 9),
        ]
        let items = CleanScanner(home: "/u").caches(from: entries)
        let item = try #require(items.first)
        #expect(items.count == 1)
        #expect(item.title == "Foo")
        #expect(item.size == 3)
        #expect(item.requests.count == 2)
    }

    @Test func oldSessionsOnlyIncludeSessionFiles() async throws {
        let sandbox = try Sandbox()
        let old = Date.now.addingTimeInterval(-100 * 86_400)
        for (path, isOld) in [("p/old.jsonl", true), ("p/new.jsonl", false), ("p/memory/MEMORY.md", true)] {
            let file = try sandbox.file(".claude/projects/" + path)
            if isOld { try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path) }
        }
        let items = await CleanScanner(home: sandbox.home.path).aiSessions()
        #expect(items.flatMap(\.requests).map { ($0.path as NSString).lastPathComponent } == ["old.jsonl"])
    }

    @Test(arguments: [
        (#"{"type":"x","cwd":"/Users/a/b"}"#, "/Users/a/b"),
        (#"{"cwd": null}\#n{"cwd" : 1, "cwd":  "/a \"b\" \\ é"}"#, #"/a "b" \ é"#),
        (#"{"cwd":"","cwd":"/second"}"#, "/second"),
        (#"{"cwd":"/cut of"#, nil), (#"{"cwd":"/cut of\"#, nil), (#"{"cwd":"#, nil), ("", nil), (#"{"dir":"/a"}"#, nil),
    ])
    func readsTheFolderOfASession(start: String, folder: String?) {
        #expect(CleanScanner.workingFolder(in: Data(start.utf8)) == folder)
    }

    @Test func leftoversSeparateCertainFromPossible() async throws {
        let sandbox = try Sandbox()
        for path in ["Caches/com.acme.demo/x", "Containers/com.acme.demo.helper/x", "Application Support/Demo/x",
                     "Containers/com.acme.demo.other/x", "Caches/com.acme.unrelated/x"] {
            try sandbox.file("Library/" + path)
        }
        func app(_ name: String, _ id: String) -> InstalledApp {
            .init(url: sandbox.apps.appending(path: name + ".app"), name: name, bundleID: id, version: "1",
                  build: "1", feedURL: nil, isAppStore: false, lastUsed: nil)
        }
        let demo = app("Demo", "com.acme.demo"), other = app("Other", "com.acme.demo.other")
        let catalog = AppCatalog(folders: [], library: sandbox.home.appending(path: "Library"))
        let found = await catalog.leftovers(of: demo, installed: [demo, other])
        let names = Dictionary(uniqueKeysWithValues: found.items.map { (($0.path as NSString).lastPathComponent, $0.isCertain) })
        #expect(names == ["com.acme.demo": true, "com.acme.demo.helper": false, "Demo": false])

        // A second copy still uses the data, so nothing is certain any more.
        let copy = app("Demo 2", "com.acme.demo")
        #expect(await catalog.leftovers(of: demo, installed: [demo, copy]).items.allSatisfy { !$0.isCertain })
        // An identifier is never allowed to act as a path.
        #expect(await catalog.leftovers(of: app("X", "../../Documents"), installed: []).items.isEmpty)
    }

    @Test func leftoversIncludeTheUpdaterAndTheSettingsOfThisMac() async throws {
        let sandbox = try Sandbox(), mac = "88366889-B5ED-5809-9DA5-000000000000"
        let own = ["Caches/com.acme.demo.ShipIt", "Preferences/ByHost/com.acme.demo.\(mac).plist", "Preferences/ByHost/com.acme.demo.ShipIt.\(mac).plist"]
        try sandbox.file("Library/" + own[0] + "/update.abc/a")
        for path in own.dropFirst() + ["Preferences/ByHost/com.acme.demo.other.\(mac).plist", "Preferences/ByHost/com.acme.demo.x.plist",
                                       "Caches/com.acme.demo.other.ShipIt/a"] {
            try sandbox.file("Library/" + path)
        }
        let library = sandbox.home.appending(path: "Library")
        let demo = InstalledApp(url: sandbox.apps.appending(path: "Demo.app"), name: "Demo", bundleID: "com.acme.demo", version: "1",
                                build: "1", feedURL: nil, isAppStore: false, lastUsed: nil)
        let items = await AppCatalog(folders: [], library: library).leftovers(of: demo, installed: [demo]).items
        #expect(Set(items.map(\.path)) == Set(own.map { library.path + "/" + $0 }))
        #expect(items.allSatisfy { $0.startsTicked } && items.map(\.kind).filter { $0 == .settings }.count == 2)
        for item in items { #expect(throws: Never.self) { try sandbox.pathGuard.validate(item.path, for: .leftover) } }
    }

    @Test func namesStartupItemAfterOutermostApp() {
        let item = StartupItem(label: "com.acme.helper", file: URL(filePath: "/a.plist"),
                               program: "/Applications/Acme Pro.app/Contents/Helpers/Wake.app/Contents/MacOS/wake",
                               scope: .user, isEnabled: true, isProgramMissing: false)
        #expect(item.displayName == "Acme Pro")
        #expect(item.appURL?.path == "/Applications/Acme Pro.app")
    }
}

struct UpdateTests {
    @Test(arguments: [
        ("1.10", "1.9", true), ("1.0", "1.0.0", false), ("2.0-beta", "2.0", false), ("1.2", "1.3", false), ("", "1", false),
        // A beta comes before its release, and after the release before it.
        ("1.2b3", "1.3", false), ("5.0", "5.0b3", true), ("5.0b3", "5.0", false), ("5.0b4", "5.0b3", true),
        ("5.0b1", "4.9", true), ("2.0", "2.0-beta.2", true), ("2.0-rc1", "2.0 Beta 3", true), ("v2.0", "2.0alpha", true),
        // Letters that are no sign of a beta.
        ("3.4", "3.4a", false), ("3.4a", "3.4", false), ("1.2", "1.2-b3", false), ("1.2+12a4", "1.2", false),
        ("21A600", "21A559", true), ("2.1 (345)", "2.1", false),
    ])
    func comparesVersions(new: String, old: String, expected: Bool) {
        #expect(Version.isNewer(new, than: old) == expected)
    }

    @Test func appcastPicksNewestStableCompatibleRelease() {
        let xml = """
        <rss xmlns:sparkle="x"><channel>
        <item><sparkle:version>30</sparkle:version><sparkle:channel>beta</sparkle:channel></item>
        <item><sparkle:version>25</sparkle:version><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion></item>
        <item><enclosure sparkle:version="20" sparkle:shortVersionString="2.0"/>
          <sparkle:deltas><enclosure sparkle:version="99"/></sparkle:deltas></item>
        <item><enclosure sparkle:version="10" sparkle:shortVersionString="1.0"/></item>
        </channel></rss>
        """
        #expect(Appcast.latest(in: Data(xml.utf8), system: "14.0") == .init(build: "20", display: "2.0"))
    }

    /// Sparkle lists the older versions that only get a notice in elements of the same name.
    @Test func appcastKeepsTheVersionOfAnInformationalUpdate() {
        let xml = """
        <rss xmlns:sparkle="x"><channel><item>
          <sparkle:version><![CDATA[30]]></sparkle:version><sparkle:shortVersionString>3.0</sparkle:shortVersionString>
          <sparkle:informationalUpdate><sparkle:version>10</sparkle:version><sparkle:belowVersion>5</sparkle:belowVersion></sparkle:informationalUpdate>
        </item></channel></rss>
        """
        #expect(Appcast.latest(in: Data(xml.utf8), system: "14.0") == .init(build: "30", display: "3.0"))
    }

    @Test func appcastLeavesOutReleasesForOtherMacs() {
        let xml = """
        <rss xmlns:sparkle="x"><channel>
        <item><sparkle:version>50</sparkle:version><enclosure sparkle:os="windows"/></item>
        <item><sparkle:version>40</sparkle:version><sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements></item>
        <item><sparkle:version>30</sparkle:version><sparkle:maximumSystemVersion>14.9</sparkle:maximumSystemVersion></item>
        <item><sparkle:version>20</sparkle:version><enclosure sparkle:os="macos"/></item>
        </channel></rss>
        """
        func latest(_ system: String, isAppleSilicon: Bool) -> String? {
            Appcast.latest(in: Data(xml.utf8), system: system, isAppleSilicon: isAppleSilicon)?.build
        }
        #expect(latest("15.0", isAppleSilicon: true) == "40")
        #expect(latest("14.5", isAppleSilicon: false) == "30")
        #expect(latest("15.0", isAppleSilicon: false) == "20")
    }

    @Test func parsesBrewOutdated() throws {
        let json = #"{"formulae":[{"name":"a","installed_versions":["1"],"current_version":"2","pinned":true}],"casks":[{"name":"c","installed_versions":["1.0,abc"],"current_version":"1.1,def"}]}"#
        let answer = try UpdateChecker.parseBrew(Data(json.utf8))
        #expect(answer.updates == [.init(name: "c", current: "1.0", latest: "1.1", source: .homebrew(name: "c", isCask: true))])
        #expect(answer.pinnedCasks.isEmpty)
    }

    /// Homebrew says that there is a newer version, but will not install it.
    @Test func aPinnedCaskIsNeitherOfferedNorUpToDate() throws {
        let json = #"{"formulae":[],"casks":[{"name":"held","installed_versions":["1.0"],"current_version":"2.0","pinned":true,"pinned_version":"1.0"}]}"#
        let answer = try UpdateChecker.parseBrew(Data(json.utf8))
        #expect(answer.updates.isEmpty)
        var check = UpdateCheck(), apps = ["held", "free"].map { name in
            InstalledApp(url: URL(filePath: "/Applications/\(name).app"), name: name, bundleID: "x.\(name)", version: "1.0", build: "1",
                         feedURL: nil, isAppStore: false, lastUsed: nil)
        }
        for index in apps.indices { apps[index].cask = apps[index].name }
        check.pinnedCasks = answer.pinnedCasks
        #expect(UpdateCoverage.upToDate(apps: apps, check: check, homebrewAnswered: true).map(\.name) == ["free"])
        #expect(UpdateCoverage.withoutSource(apps: apps, check: check).map(\.name) == ["held"])
    }
}

struct UpdateMergeTests {
    private func app(_ name: String) -> InstalledApp {
        .init(url: URL(filePath: "/Applications/\(name).app"), name: name, bundleID: "x", version: "1", build: "1",
              feedURL: nil, isAppStore: false, lastUsed: nil)
    }
    private func brew(_ name: String, isCask: Bool) -> AppUpdate {
        .init(name: name, current: "1", latest: "2", source: .homebrew(name: name, isCask: isCask))
    }

    @Test func dropsCaskTheAppAlreadyReports() {
        let both = InstalledApp(url: URL(string: "file:///Applications/Updatest.app/")!, name: "Updatest", bundleID: "x", version: "1", build: "1",
                                feedURL: nil, isAppStore: false, lastUsed: nil)
        let caskOnly = app("MongoDB Compass")
        let online = AppUpdate(name: "Updatest", current: "3", latest: "4", source: .sparkle(app: both.url), app: both.url)
        let merged = UpdateChecker.merge(
            online: [online],
            homebrew: [brew("updatest", isCask: true), brew("mongodb-compass", isCask: true),
                       brew("unknown", isCask: true), brew("updatest", isCask: false)],
            apps: [both, caskOnly],
            // Homebrew's link has no slash at the end, the catalog's URL does.
            caskApps: { ["updatest": [URL(string: "file:///Applications/Updatest.app")!], "mongodb-compass": [caskOnly.url, app("Extra").url]][$0] ?? [] })
        // The command-line tool only shares a name with the app, so it stays.
        #expect(merged.map(\.name) == ["Updatest", "MongoDB Compass", "unknown", "updatest"])
        #expect(merged[1].app == caskOnly.url)
        #expect(merged[1].allApps == [caskOnly.url, app("Extra").url] && merged[2].allApps.isEmpty)
        #expect(merged[1].source == .homebrew(name: "mongodb-compass", isCask: true))
    }
}

struct TreemapTests {
    @Test func areasMatchWeightsWithoutOverlap() {
        let bounds = CGRect(x: 10, y: 20, width: 300, height: 200)
        let weights: [Double] = [60, 30, 20, 10, 5, 1, 0]
        let tiles = Treemap.layout(weights, in: bounds)
        let total = weights.reduce(0, +)
        for (weight, tile) in zip(weights, tiles) {
            #expect(abs(tile.width * tile.height - weight / total * 60_000) < 0.01)
            if weight > 0 { #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(tile)) }
        }
        for (index, tile) in tiles.enumerated() {
            for other in tiles[(index + 1)...] {
                let shared = tile.intersection(other)
                #expect(shared.isNull || shared.width * shared.height < 0.01)
            }
        }
    }

    @Test func handlesEmptyInput() {
        #expect(Treemap.layout([], in: CGRect(x: 0, y: 0, width: 1, height: 1)).isEmpty)
        #expect(Treemap.layout([0], in: CGRect(x: 0, y: 0, width: 1, height: 1)) == [.zero])
    }
}
