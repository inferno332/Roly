// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

/// Update sources are read by the rules of the updater inside the app, so Roly says what the app itself would say.
struct UpdateSourceTests {
    private func app(build: String = "10", version: String = "1.0") -> InstalledApp {
        InstalledApp(url: URL(filePath: "/Applications/Demo.app"), name: "Demo", bundleID: "com.acme.demo", version: version, build: build,
                     feedURL: URL(string: "https://acme.test/feed.xml"), isAppStore: false, lastUsed: nil)
    }

    private func check(_ items: String, build: String = "10") async -> UpdateCheck {
        let feed = "<rss xmlns:sparkle=\"x\"><channel>\(items)</channel></rss>"
        return await UpdateChecker { _ in Data(feed.utf8) }.online(for: [app(build: build)])
    }

    // MARK: Versions

    @Test(arguments: [
        // Builds as Apple writes them: the number after the letter starts again.
        ("22A5", "21A600", true), ("21A600", "22A5", false), ("21B5", "21A600", true),
        // A revision must not make the number before it larger.
        ("1.4r12", "1.5", false), ("1.5", "1.4r12", true), ("1.4r12", "1.4r9", true), ("1.0_2", "1.1", false), ("1.2c3", "1.3", false),
        // The build in brackets counts only between two of the same version.
        ("5.2 (1235)", "5.2 (1234)", true), ("5.2 (1234)", "5.2 (1235)", false), ("5.2 (9)", "5.3 (1)", false), ("5.2 (1234)", "5.2", false),
        ("2025.12.30", "2025.9.1", true),
    ])
    func comparesBuilds(new: String, old: String, expected: Bool) {
        #expect(Version.isNewer(new, than: old) == expected)
    }

    // MARK: Sparkle

    /// The app offers 2.5 first, and 3.0 once that is installed.
    @Test func leavesOutAReleaseThatNeedsAnotherOneFirst() async {
        let items = """
        <item><sparkle:version>30</sparkle:version><sparkle:minimumUpdateVersion>25</sparkle:minimumUpdateVersion></item>
        <item><sparkle:version>25</sparkle:version></item>
        """
        #expect(await check(items).updates.map(\.latest) == ["25"])
        #expect(await check(items, build: "25").updates.map(\.latest) == ["30"])
    }

    /// Old feeds name the version only in the file name, and Sparkle reads it from there.
    @Test func readsTheVersionFromTheFileName() async {
        #expect(await check("<item><enclosure url=\"https://acme.test/Demo_20.zip\"/></item>").updates.map(\.latest) == ["20"])
        let current = await check("<item><enclosure url=\"https://acme.test/Demo_10.zip\"/></item>")
        #expect(current.updates.isEmpty && current.failed.isEmpty)
    }

    /// Nobody can tell whether it is newer.
    @Test func aReleaseWithoutAVersionIsNotUpToDate() async {
        let answer = await check("<item><title>Demo 2</title><enclosure url=\"https://acme.test/Demo.zip\"/></item>")
        #expect(answer.updates.isEmpty && answer.failed == ["Demo"])
    }

    // MARK: Electron

    private func electron(_ feed: String, _ answer: String, darwin: String = "24.0.0") async -> UpdateCheck {
        var chat = app()
        chat = InstalledApp(url: chat.url, name: "Chat", bundleID: chat.bundleID, version: "1.0", build: "1", feedURL: nil, isAppStore: false, lastUsed: nil)
        chat.electronFeed = ElectronFeed.parse(feed)
        return await UpdateChecker { _ in Data(answer.utf8) }.online(for: [chat])
    }

    /// Some projects publish a release for Windows alone.
    @Test func aReleaseWithoutAFileForTheMacIsNoUpdate() async {
        func answer(_ files: String...) async -> UpdateCheck {
            let assets = files.map { "{\"name\":\"\($0)\"}" }.joined(separator: ",")
            return await electron("provider: github\nowner: a\nrepo: b", "{\"tag_name\":\"v2.0\",\"assets\":[\(assets)]}")
        }
        let windows = await answer("Chat Setup 2.0.exe", "latest.yml")
        #expect(windows.updates.isEmpty && windows.failed == ["Chat"])
        #expect(await answer("Chat-2.0-mac.zip", "latest-mac.yml").updates.map(\.latest) == ["2.0"])
    }

    /// The number is that of the kernel, as the updater of these apps compares it.
    @Test func aReleaseForANewerMacOSIsNoUpdate() async {
        let feed = "provider: generic\nurl: https://acme.test"
        #expect(await electron(feed, "version: 2.0\nminimumSystemVersion: 99.0.0\n").updates.isEmpty)
        #expect(await electron(feed, "version: 2.0\nminimumSystemVersion: '20.0.0'\n").updates.map(\.latest) == ["2.0"])
    }

    /// Another server than github.com would be asked about a project of the same name.
    @Test func aCompanysOwnGitHubIsNotAsked() {
        #expect(ElectronFeed.parse("provider: github\nhost: git.acme.test\nowner: a\nrepo: b") == nil)
        #expect(ElectronFeed.parse("provider: github\nhost: github.com\nowner: a\nrepo: b") != nil)
    }
}
