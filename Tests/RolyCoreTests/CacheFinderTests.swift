// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct CacheFinderTests {
    private let sandbox: Sandbox
    private var temporaryCaches: URL { sandbox.root.appending(path: "C") }

    init() throws { sandbox = try Sandbox() }

    /// Paths below the home folder.
    private func find(
        canReadContainers: Bool = true, running: @escaping @Sendable () async throws -> [String] = { [] }
    ) async -> [String] {
        let home = sandbox.home.path
        return await finder(canReadContainers: canReadContainers, running: running).search().entries
            .map { $0.path.replacing(home + "/", with: "") }.sorted()
    }

    private func finder(
        canReadContainers: Bool = true, running: @escaping @Sendable () async throws -> [String] = { [] }
    ) -> CacheFinder {
        CacheFinder(
            home: sandbox.home.path, applications: sandbox.apps.path, temporaryCaches: temporaryCaches, canReadContainers: canReadContainers, runningPrograms: running)
    }

    /// The file inside the cache, then what should be listed for it.
    @Test(arguments: [
        ("Library/Caches/com.example.app/data", "Library/Caches/com.example.app"),
        ("Library/Caches/com.apple.helpd/Generated/a", "Library/Caches/com.apple.helpd/Generated"),
        ("Library/Caches/GeoServices/Resources/a", "Library/Caches/GeoServices/Resources"),
        ("Library/Caches/Google/Chrome/Default/Cache/Cache_Data/a", "Library/Caches/Google/Chrome/Default/Cache"),
        ("Library/Caches/Codex/Default/Partitions/app/Code Cache/a", "Library/Caches/Codex/Default/Partitions/app/Code Cache"),
        ("Library/Caches/Homebrew/downloads/a.tar.gz", "Library/Caches/Homebrew/downloads/a.tar.gz"),
        ("Library/Caches/pypoetry/artifacts/a", "Library/Caches/pypoetry/artifacts"),
        ("Library/Containers/com.example.app/Data/Library/Caches/a/b", "Library/Containers/com.example.app/Data/Library/Caches/a"),
        ("Library/Containers/com.apple.geod/Data/tmp/a", "Library/Containers/com.apple.geod/Data/tmp/a"),
        ("Library/Group Containers/group.example/Library/Caches/a", "Library/Group Containers/group.example/Library/Caches/a"),
        ("Library/Logs/Example/main.log", "Library/Logs/Example/main.log"),
        ("Library/Developer/Xcode/DerivedData/App-abc/a", "Library/Developer/Xcode/DerivedData/App-abc"),
        (".npm/_cacache/index/a", ".npm/_cacache"), (".bun/install/cache/a.npm", ".bun/install/cache"),
        (".zcompdump-Mac-5.9", ".zcompdump-Mac-5.9"),
        (".gradle/wrapper/dists/gradle-9.0-bin/a/gradle-9.0/bin/gradle", ".gradle/wrapper/dists"),
        (".cargo/registry/src/index.crates.io-1/serde-1.0/lib.rs", ".cargo/registry/src"),
        (".cargo/git/checkouts/a-1/abc/lib.rs", ".cargo/git/checkouts"), (".cargo/git/db/a-1/HEAD", ".cargo/git/db"),
        (".cache/zig/o/1/a.o", ".cache/zig"), (".cache/pre-commit/repo1/py_env/a", ".cache/pre-commit"),
        (".cache/selenium/chrome/mac-arm64/140/a", ".cache/selenium/chrome"),
        (".cache/selenium/chromedriver/mac-arm64/140/a", ".cache/selenium/chromedriver"),
        (".cache/selenium/firefox/mac-arm64/140/a", ".cache/selenium/firefox"),
        (".cache/selenium/geckodriver/mac-arm64/0.36/a", ".cache/selenium/geckodriver"),
        (".expo/ios-simulator-app-cache/Expo-Go.app/a", ".expo/ios-simulator-app-cache"),
        (".expo/android-apk-cache/Expo-Go.apk", ".expo/android-apk-cache"),
        ("Library/Caches/ccache/0/a", "Library/Caches/ccache"), ("Library/Caches/Mozilla.sccache/0/a", "Library/Caches/Mozilla.sccache"),
        ("Library/Caches/org.swift.swiftpm/repositories/a", "Library/Caches/org.swift.swiftpm"),
        ("Library/Application Support/Zed/languages/gopls/a", "Library/Application Support/Zed/languages"),
        ("Library/Developer/Xcode/DocumentationCache/v1/a.index", "Library/Developer/Xcode/DocumentationCache"),
    ])
    func eachRuleFindsItsCache(file: String, expected: String) async throws {
        try sandbox.file(file)
        #expect(await find() == [expected])
    }

    @Test(arguments: [
        // Apple's, apart from the known ones.
        "Library/Caches/com.apple.Safari/a", "Library/Containers/com.apple.mail/Data/Library/Caches/a",
        "Library/Group Containers/group.com.apple.notes/Library/Caches/a", "Library/Logs/com.apple.CloudTelemetry/a",
        // Installed programs, waiting updates and data that syncs.
        "Library/Caches/ms-playwright/chromium-1/chrome", ".cache/codex-runtimes/node", ".npm/_npx/1/server.js",
        "Library/Caches/com.example.app.ShipIt/update.1/App", "Library/Caches/com.example.Updater/a", "Library/Caches/CloudKit/a",
        "Library/Caches/com.example.app/pending/App.zip", "Library/Group Containers/74J34U3R6X.com.apple.iWork/Library/Caches/a",
        "Library/Caches/pypoetry/virtualenvs/app/bin/python", "Library/Caches/Homebrew/api/formula_names.txt",
        "Library/Caches/Google/AndroidStudio2026.1/index/a", "Library/Caches/JetBrains/IntelliJIdea2026.1/LocalHistory/a",
        // Passwords, connections and typing.
        "Library/Caches/com.1password.1password/a", "Library/Caches/com.bitwarden.desktop/a", "Library/Caches/io.tailscale.ipn.macos/a",
        // Records of Mole and of Roly.
        "Library/Logs/mole/operations.log", "Library/Caches/dev.local.roly/a",
        // Not caches at all.
        "Library/Application Support/Example/Database/a", "Documents/Cache/a", "Library/Preferences/com.example.plist",
        // Beside the caches of a tool: logins, settings, installed programs and chats.
        ".cargo/credentials.toml", ".cargo/config.toml", ".cargo/bin/ripgrep", ".gradle/gradle.properties", ".gradle/jdks/21/bin/java",
        ".gradle/init.d/a.gradle", ".cache/selenium/se-config.toml", ".expo/state.json", ".expo/codesigning/a/key.pem", ".ccache/ccache.conf",
        "Library/Application Support/Zed/db/0-stable/db.sqlite", "Library/Application Support/Zed/threads/threads.db",
        "Library/Application Support/Zed/extensions/installed/a/a.wasm", "Library/Developer/Xcode/UserData/CodeSnippets/a.codesnippet",
        "Library/Developer/Xcode/Archives/2026-01-01/App.xcarchive/a",
        // Shown among large data only.
        ".cache/whisper/large-v3.pt", ".cache/torch/hub/checkpoints/a.pth", ".cache/puppeteer/chrome/a", ".codex/worktrees/1/App/a.swift",
        "Library/Caches/llama.cpp/a.gguf", "Library/Caches/Cypress/15.0.0/Cypress.app/a", "Library/Caches/bazel/_bazel_me/1/a",
        "Library/Developer/Xcode/UserData/Previews/Simulator Devices/A/a", ".local/share/uv/tools/a/bin/a", ".minikube/profiles/a/config.json",
    ])
    func whatIsNotACacheStays(file: String) async throws {
        try sandbox.file(file)
        #expect(await find() == [])
    }

    @Test func aFolderNamedCacheCountsOnlyInsideAProfile() async throws {
        let support = "Library/Application Support/"
        for file in ["Example/Cache/a", "Example/Partitions/one/GPUCache/a", "Example/logs/a", "Google/Chrome/Default/Code Cache/a"] {
            try sandbox.file(support + file)
        }
        #expect(await find() == [])
        for mark in ["Example/Local State", "Example/Partitions/one/Preferences", "Google/Chrome/Default/Cookies"] {
            try sandbox.file(support + mark)
        }
        #expect(await find() == [
            "Example/Cache", "Example/Partitions/one/GPUCache", "Example/logs", "Google/Chrome/Default/Code Cache",
        ].map { support + $0 }.sorted())
    }

    /// Web apps keep files there to work without a connection.
    @Test(arguments: ["Service Worker/CacheStorage/a/Cache", "WebStorage/1/CacheStorage/Cache", "IndexedDB/a/logs", "Extensions/a/Cache"])
    func dataOfWebAppsIsNotEntered(folder: String) async throws {
        let profile = "Library/Application Support/Example/"
        try sandbox.file(profile + "Local State")
        try sandbox.file(profile + (folder as NSString).deletingLastPathComponent + "/Preferences")
        try sandbox.file(profile + folder + "/a")
        #expect(await find() == [])
    }

    @Test func onlyReplacedExtensionsAreOld() async throws {
        let folder = ".vscode/extensions/"
        for name in ["a.one-1.0", "a.one-2.0", "a.two-1.0"] { try sandbox.file(folder + name + "/package.json") }
        try Data(#"{"a.one-1.0": true, "a.one-2.0": true, "a.two-1.0": false, "a.gone-1.0": true}"#.utf8)
            .write(to: sandbox.file(folder + ".obsolete"))
        #expect(await find() == [], "nothing is old while the list of installed ones is missing")

        // Installed again after it was marked.
        try Data(#"[{"location": {"path": "/u/.vscode/extensions/a.one-2.0"}}, {"relativeLocation": "a.two-1.0"}]"#.utf8)
            .write(to: sandbox.file(folder + "extensions.json"))
        #expect(await find() == [folder + "a.one-1.0"])
    }

    @Test func onlyEdgeUpdatesOlderThanTheInstalledOneAreListed() async throws {
        let folder = CacheRules.EdgeUpdates.folder + "/"
        for version in ["99.0.1.2", "159.0.4402.55", "159.0.4402.72", "160.0.1.0", "download"] {
            try sandbox.file(folder + version + "/Microsoft Edge.app/a", bytes: 9000)
        }
        #expect(await find() == [], "without Edge it cannot be told which are old")
        func install(_ version: String, in applications: URL) throws {
            let contents = applications.appending(path: "Microsoft Edge.app/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
        }
        try install("159.0.4402.72", in: sandbox.apps)
        #expect(await find() == [folder + "159.0.4402.55", folder + "99.0.1.2"])
        #expect(await find { ["/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"] } == [])

        let rows = CleanScanner(home: sandbox.home.path).caches(from: await finder().search().entries)
        #expect(rows.map(\.title) == ["Old updates of Microsoft Edge"] && rows.map(\.category) == [.browser])
        for request in rows.flatMap(\.requests) { #expect(throws: Never.self) { try sandbox.pathGuard.validate(request.path, for: .cache) } }

        // A second, older copy could still take the other one.
        try install("100.0.0.0", in: sandbox.home.appending(path: "Applications"))
        #expect(await find() == [folder + "99.0.1.2"])
    }

    @Test func aCacheBehindALinkKeepsItsFolder() async throws {
        let profile = "Library/Application Support/Example/"
        for file in ["Local State", "Cache.noindex/Cache_Data/a", "Code Cache.noindex/js/a", "Notes.noindex/a"] {
            try sandbox.file(profile + file, bytes: 9000)
        }
        try FileManager.default.createSymbolicLink(atPath: sandbox.home.path + "/" + profile + "Cache", withDestinationPath: "Cache.noindex")
        try sandbox.file("Library/Application Support/Not a profile/Cache.noindex/a", bytes: 9000)
        #expect(await find() == [profile + "Cache.noindex/Cache_Data", profile + "Code Cache.noindex/js"])
    }

    @Test func onlyUpdatesThatAreInstalledAreListed() async throws {
        let files = FileManager.default
        func install(_ name: String, _ id: String, downloads: String) throws {
            let contents = sandbox.apps.appending(path: name + ".app/Contents")
            try files.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleExecutable": name], format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
            try Data("provider: custom\nupdaterCacheDirName: \(downloads)\n".utf8).write(to: contents.appending(path: "Resources/app-update.yml"))
        }
        func download(_ path: String, hoursAgo: Double) throws {
            let file = try sandbox.file("Library/" + path, bytes: 9000)
            try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-hoursAgo * 3600)], ofItemAtPath: file.path)
        }
        try install("Chat", "com.acme.chat", downloads: "chat-updater")
        try install("Editor", "com.acme.editor", downloads: "com.acme.editor")
        try install("Notes", "com.acme.notes", downloads: "notes-updater")
        // Such a name could be anyone's.
        try install("Odd", "com.acme.odd", downloads: "Google")
        for (folder, hours) in [("Application Support/Caches/chat-updater", 5.0), ("Caches/com.acme.editor", 5), ("Application Support/Caches/notes-updater", -1),
                                ("Caches/Google", 5), ("Application Support/Caches/gone-updater", 5)] {
            try download(folder + "/pending/App.zip", hoursAgo: hours)
            try download(folder + "/pending/update-info.json", hoursAgo: hours)
        }
        try download("Caches/com.acme.editor/update.zip", hoursAgo: 5)
        // Without the updater's own record it is some other folder.
        try install("Plain", "com.acme.plain", downloads: "plain-updater")
        try download("Application Support/Caches/plain-updater/pending/a", hoursAgo: 5)

        let chat = "Library/Application Support/Caches/chat-updater/pending", editor = "Library/Caches/com.acme.editor/"
        #expect(await find() == [chat, editor + "pending", editor + "update.zip"])
        #expect(await find { ["/Applications/Chat.app/Contents/MacOS/Chat"] } == [editor + "pending", editor + "update.zip"])
        // The app got a new version since the scan.
        let listed = sandbox.home.path + "/" + chat
        #expect(await finder().inUse([listed]).isEmpty)
        try download("Application Support/Caches/chat-updater/pending/App.zip", hoursAgo: -1)
        #expect(await finder().inUse([listed]) == [listed])
        try download("Application Support/Caches/chat-updater/pending/App.zip", hoursAgo: 5)

        let rows = CleanScanner(home: sandbox.home.path).caches(from: await finder().search().entries)
        #expect(Set(rows.map(\.title)) == ["Update that is installed (chat)", "Update that is installed (com.acme.editor)"])
        #expect(rows.map(\.category) == [.appCache, .appCache])
        for request in rows.flatMap(\.requests) { #expect(throws: Never.self) { try sandbox.pathGuard.validate(request.path, for: .cache) } }

        // Uninstalling the app takes the whole folder along.
        let catalog = AppCatalog(folders: [sandbox.apps], library: sandbox.home.appending(path: "Library")), installed = await catalog.installedApps()
        for (name, folder) in [("Chat", "chat-updater"), ("Odd", nil)] {
            let app = try #require(installed.first { $0.name == name })
            let found = await catalog.leftovers(of: app, installed: installed).items
            #expect(found.map { ($0.path as NSString).lastPathComponent } == [folder].compactMap(\.self))
            #expect(found.allSatisfy { $0.isCertain && $0.reason == .updates })
        }
    }

    /// A beta often keeps its downloads in the folder of the stable version, which can be the newer app of the two.
    @Test func anUpdateThatWaitsForOneOfTwoAppsStays() async throws {
        let files = FileManager.default
        func install(_ name: String, _ id: String) throws {
            let contents = sandbox.apps.appending(path: name + ".app/Contents")
            try files.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleExecutable": name], format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
            try Data("provider: custom\nupdaterCacheDirName: chat-updater\n".utf8).write(to: contents.appending(path: "Resources/app-update.yml"))
        }
        try install("Chat Beta", "com.acme.chat.beta")
        // The dates have whole seconds.
        try await Task.sleep(for: .seconds(1.1))
        for name in ["App.zip", "update-info.json"] { try sandbox.file("Library/Caches/chat-updater/pending/" + name, bytes: 9000) }
        try await Task.sleep(for: .seconds(1.1))
        try install("Chat", "com.acme.chat")
        #expect(await find().isEmpty)

        // Once both are newer, it is of no use, unless one of them runs.
        try install("Chat Beta", "com.acme.chat.beta")
        #expect(await find() == ["Library/Caches/chat-updater/pending"])
        for name in ["Chat", "Chat Beta"] { #expect(await find { ["/Applications/\(name).app/Contents/MacOS/\(name)"] }.isEmpty) }
    }

    @Test func onlyOldXcodeDeviceFilesAreListed() async throws {
        let folder = "Library/Developer/Xcode/iOS DeviceSupport/", home = sandbox.home.path
        func copied(_ version: String, daysAgo: Double, in folder: String = folder) throws {
            try sandbox.file(folder + version + "/Symbols/usr/lib/a", bytes: 9000)
            try FileManager.default.setAttributes(
                [.modificationDate: Date.now.addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: home + "/" + folder + version)
        }
        try copied("16.0 (20A362)", daysAgo: 900)
        try copied("17.0 (21A329)", daysAgo: 500)
        #expect(await find() == [], "the newest two stay however old they are")
        try copied("18.0 (22A336)", daysAgo: 80)
        try copied("18.1 (22B83)", daysAgo: 40)
        try copied("18.2 (22C152)", daysAgo: 1)
        // Counted on its own.
        try copied("11.0 (22R349)", daysAgo: 700, in: "Library/Developer/Xcode/watchOS DeviceSupport/")
        try sandbox.file("Library/Developer/Xcode/UserData/a")
        #expect(await find() == [folder + "16.0 (20A362)", folder + "17.0 (21A329)"], "18.0 is not among the newest, but recent")
        #expect(await find { ["/Applications/Xcode.app/Contents/MacOS/Xcode"] } == [])

        try sandbox.file("Library/Developer/Xcode/DerivedData/App-abc/a", bytes: 9000)
        let entries = await finder().search().entries
        let rows = CleanScanner(home: home).caches(from: entries)
        #expect(rows.map(\.title).sorted() == ["Xcode", "Xcode files for old iOS versions"])
        #expect(rows.allSatisfy { $0.category == .developer })
        #expect(rows.first { $0.requests.count == 2 }?.skipPaths(home: home) == [home + "/" + folder.dropLast()])
        for entry in entries { #expect(throws: Never.self) { try sandbox.pathGuard.validate(entry.path, for: .cache) } }
    }

    @Test func onlyOldDeviceFirmwareIsListed() async throws {
        let folder = "Library/iTunes/iPhone Software Updates/", old = [FileAttributeKey.modificationDate: Date.now.addingTimeInterval(-30 * 86_400)]
        for name in ["iPhone_18.0_Restore.ipsw", "notes.txt"] {
            try FileManager.default.setAttributes(old, ofItemAtPath: sandbox.file(folder + name).path)
        }
        try sandbox.file(folder + "iPhone_18.2_Restore.ipsw")
        try FileManager.default.setAttributes(old, ofItemAtPath: sandbox.file("Library/iTunes/iTunes Library.ipsw").path)
        #expect(await find() == [folder + "iPhone_18.0_Restore.ipsw"])

        let rows = CleanScanner(home: sandbox.home.path).caches(from: await finder().search().entries)
        #expect(rows.map(\.title) == ["iPhone Software Updates"] && rows.map(\.category) == [.system])
        #expect(throws: Never.self) { try sandbox.pathGuard.validate(rows[0].requests[0].path, for: .cache) }
    }

    @Test func aRunningToolKeepsItsCache() async throws {
        try sandbox.file(".bun/install/cache/a")
        try sandbox.file(".cache/uv/archive/tool/bin/server")
        let server = sandbox.home.path + "/.cache/uv/archive/tool/bin/server"

        #expect(await find() == [".bun/install/cache", ".cache/uv"])
        #expect(await find { ["/opt/bun/bin/bun"] } == [".cache/uv"])
        #expect(await find { [server] } == [".bun/install/cache"], "a program runs from inside the cache")
        #expect(await find { throw CancellationError() } == [], "it cannot be told what runs")
        #expect(await finder { throw CancellationError() }.search().inUse == [], "Mole's own checks decide then")
        #expect(await finder { [server] }.search().inUse == [sandbox.home.path + "/.cache/uv"])
    }

    /// Asked again right before a move, for what the user picked.
    @Test func tellsWhichCachesAToolUsesByNow() async throws {
        for file in [".bun/install/cache/a", ".cache/uv/bin/server", ".cargo/registry/src/a", "Library/Caches/other/a"] { try sandbox.file(file) }
        let home = sandbox.home.path + "/"
        let paths = [".bun/install/cache", ".cache/uv", ".cargo/registry", "Library/Caches/other"].map { home + $0 }
        #expect(await finder { ["/bin/zsh"] }.inUse(paths) == [])
        #expect(await finder { ["/opt/bun", home + ".cache/uv/bin/server"] }.inUse(paths) == Set(paths[..<2]))
        #expect(await finder { ["/u/bin/cargo"] }.inUse(paths) == [paths[2]], "Mole can list the folder around it")
        #expect(await finder { throw CancellationError() }.inUse(paths) == Set(paths))
    }

    @Test(arguments: [
        (".cargo/registry/src", "/u/.cargo/bin/cargo"), (".cargo/git/checkouts", "/u/.vscode/extensions/rust/server/rust-analyzer"),
        (".cargo/git/db", "/u/.rustup/toolchains/stable/bin/cargo"), (".gradle/wrapper/dists", "/Library/Java/21/bin/java"),
        (".cache/zig", "/opt/homebrew/bin/zig"), (".cache/pre-commit", "/opt/homebrew/bin/pre-commit"), (".cache/pre-commit", "hook-impl"),
        (".cache/selenium/chromedriver", "/u/app/selenium-manager"), (".cache/selenium/chrome", "/u/bin/chromedriver"),
        (".expo/ios-simulator-app-cache", "/u/app/node_modules/.bin/expo"), ("Library/Caches/ccache", "/opt/homebrew/bin/ccache"),
        ("Library/Caches/Mozilla.sccache", "/u/.cargo/bin/sccache"), ("Library/Caches/org.swift.swiftpm", "/usr/bin/swift-package"),
        ("Library/Application Support/Zed/languages", "/Applications/Zed.app/Contents/MacOS/zed"),
        ("Library/Developer/Xcode/DocumentationCache", "/Applications/Xcode.app/Contents/MacOS/Xcode"),
    ])
    func aCacheIsLeftOutWhileItsToolRuns(folder: String, program: String) async throws {
        try sandbox.file(folder + "/a/a")
        #expect(await find() == [folder])
        #expect(await finder { [program] }.search().entries.isEmpty)
        #expect(await finder { [program] }.search().inUse == [sandbox.home.path + "/" + folder])
    }

    /// The hook that pre-commit writes into a project names a module without a space, so its first word is what tells.
    @Test func theHookOfPreCommitIsNoticed() {
        #expect(RunningProcess.script(in: ["/opt/python3", "-mpre_commit", "hook-impl", "--hook-type=pre-commit"]).contains("hook-impl"))
    }

    /// Every fixed place is one that may be moved, and none is shown as large data of an app as well.
    @Test func eachToolCacheMayBeMoved() async throws {
        for tool in CacheRules.tools { try sandbox.file(tool.folder + "/a/a", bytes: 9000) }
        let found = await finder().search().entries
        #expect(found.count == CacheRules.tools.count)
        for entry in found { #expect(throws: Never.self) { try sandbox.pathGuard.validate(entry.path, for: .cache) } }
        let rows = CleanScanner(home: sandbox.home.path).caches(from: found)
        #expect(rows.allSatisfy { $0.category == .developer })
        let managed = await ManagedData(home: sandbox.home.path, root: sandbox.root.path, canReadProtected: true, minimum: 1).search()
        #expect(managed.map(\.path) == [])
    }

    @Test func theRowForZedNamesOnlyItsLanguageServers() async throws {
        let support = "Library/Application Support/Zed/"
        for file in ["languages/gopls/a", "Local State", "Cache/a"] { try sandbox.file(support + file, bytes: 9000) }
        let rows = CleanScanner(home: sandbox.home.path).caches(from: await finder().search().entries)
        let row = try #require(rows.first { $0.title == "Language servers of Zed" })
        #expect(row.location == sandbox.home.path + "/" + support + "languages")
        #expect(row.requests.map(\.path) == [row.location])
    }

    /// Apps from the App Store keep their profile in their container.
    @Test func cachesOfASandboxedElectronAppAreFound() async throws {
        let support = "Library/Containers/com.acme.chat/Data/Library/Application Support/"
        for file in ["Chat/Cache/Cache_Data/a", "Chat/Code Cache/js/a", "Chat/Local Storage/a", "Chat/Service Worker/CacheStorage/a/Cache/a",
                     "Chat/Messages/a", "Acme/Teams/EBWebView/Profile/Preferences", "Acme/Teams/EBWebView/Profile/GPUCache/a",
                     "Notes/Cache/a"] { try sandbox.file(support + file, bytes: 9000) }
        try sandbox.file("Library/Containers/com.apple.example/Data/Library/Application Support/Chat/Preferences")
        try sandbox.file("Library/Containers/com.apple.example/Data/Library/Application Support/Chat/Cache/a")
        #expect(await find() == [support + "Acme/Teams/EBWebView/Profile/GPUCache", support + "Chat/Cache", support + "Chat/Code Cache"])
        #expect(await find(canReadContainers: false) == [])

        let rows = CleanScanner(home: sandbox.home.path) { $0 == "com.acme.chat" ? "Chat" : nil }.caches(from: await finder().search().entries)
        #expect(rows.map(\.title) == ["Chat"])
        let open = OpenApps([.init(bundleID: "com.acme.chat", name: "Chat", canQuit: true)])
        #expect(rows.allSatisfy { open.owner(of: $0)?.name == "Chat" })
        for request in rows.flatMap(\.requests) { #expect(throws: Never.self) { try sandbox.pathGuard.validate(request.path, for: .cache) } }
    }

    @Test(arguments: [
        (["node", "/opt/homebrew/bin/yarn", "install"], "yarn"), (["node", "--no-warnings", "/u/app/.yarn/releases/yarn-4.5.0.cjs"], "yarn"),
        (["node", "/u/corepack/pnpm.js", "add"], "pnpm"), (["python3", "-m", "pip", "install"], "pip"),
        (["/usr/bin/python3", "/usr/local/bin/pip3.12"], "pip"), (["ruby", "/opt/homebrew/bin/pod", "install"], "pod"), (["node"], nil),
    ])
    func theScriptOfAnInterpreterCounts(arguments: [String], name: String?) {
        #expect(RunningProcess.script(in: arguments).last == name)
    }

    /// It writes its command over the arguments. One that only runs a server would keep the cache in use all day.
    @Test(arguments: [("npm install left-pad", ["npm"]), ("npm ci", ["npm"]), ("npm", ["npm"]), ("npm run dev", []), ("npm exec server", [])])
    func npmIsNoticedByItsTitle(title: String, programs: [String]) {
        #expect(RunningProcess.script(in: [title, "", ""]) == programs)
    }

    @Test func aRunningScriptIsNoticed() async throws {
        let script = try sandbox.file("bin/yarn"), process = Process()
        // Waits for input that never comes. With a fixed time it can end before a slow Mac has listed what runs.
        try Data("read\n".utf8).write(to: script)
        (process.executableURL, process.arguments) = (URL(filePath: "/bin/bash"), [script.path, "install"])
        process.standardInput = Pipe()
        try process.run()
        defer { process.terminate() }
        let programs = try await ProcessList.current().filter { $0.pid == process.processIdentifier }.flatMap(\.programs)
        #expect(programs.contains(script.path) && programs.contains("yarn"))
    }

    @Test func clangsModulesAreInTheTemporaryFolder() async throws {
        let modules = temporaryCaches.appending(path: "clang/ModuleCache")
        try FileManager.default.createDirectory(at: modules, withIntermediateDirectories: true)
        try Data(count: 10).write(to: modules.appending(path: "a.pcm"))
        #expect(await find() == [temporaryCaches.appending(path: "clang").path])
        let rows = CleanScanner(home: sandbox.home.path).caches(from: await finder().search().entries)
        #expect(rows.map(\.title) == ["Compiler cache of Swift and Clang"])
        #expect(await find { ["/usr/bin/clang"] } == [])
    }

    @Test func containersNeedFullDiskAccess() async throws {
        try sandbox.file("Library/Containers/com.example.app/Data/Library/Caches/a")
        try sandbox.file("Library/Group Containers/group.example/Library/Caches/a")
        #expect(await find(canReadContainers: false) == [])
    }

    @Test func molesWhitelistCounts() async throws {
        try sandbox.file("Library/Caches/com.example.one/a")
        try sandbox.file("Library/Caches/com.example.two/a")
        try Data("~/Library/Caches/com.example.one/*\n".utf8).write(to: sandbox.file(".config/mole/whitelist"))
        #expect(await find() == ["Library/Caches/com.example.two"])
    }

    @Test func linksSocketsModelsAndEmptyFoldersAreLeftOut() async throws {
        let caches = sandbox.home.appending(path: "Library/Caches"), files = FileManager.default
        try sandbox.file("Documents/shared/a")
        try files.createDirectory(at: caches.appending(path: "com.example.empty"), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: caches.appending(path: "com.example.link"), withDestinationURL: sandbox.home.appending(path: "Documents/shared"))
        try sandbox.file("Library/Caches/com.example.model/com.apple.e5rt.e5bundlecache/a")
        try sandbox.file("Library/Caches/com.example.live/run/a")
        #expect(mkfifo(caches.appending(path: "com.example.live/run/pipe").path, 0o600) == 0)
        #expect(await find() == [])
    }

    /// The same rows as for Mole's list, and all of it may be moved.
    @Test func entriesBecomeRows() async throws {
        try sandbox.file("Library/Caches/com.example.app/a", bytes: 9000)
        try sandbox.file("Library/Caches/Microsoft Edge/Default/Cache/a", bytes: 9000)
        try sandbox.file(".bun/install/cache/a", bytes: 9000)
        let entries = await finder().search().entries
        let rows = CleanScanner(home: sandbox.home.path).caches(from: entries)
        #expect(Set(rows.map(\.category)) == [.appCache, .browser, .developer])
        #expect(rows.contains { $0.title == "bun" })
        #expect(entries.allSatisfy { $0.size > 0 })
        for entry in entries { #expect(throws: Never.self) { try sandbox.pathGuard.validate(entry.path, for: .cache) } }
    }
}

struct MoleWhitelistTests {
    @Test(arguments: [
        ("~/Library/Caches/a", "/u/Library/Caches/a", true), ("~/Library/Caches/a", "/u/Library/Caches/ab", false),
        ("~/Library/Caches/a*", "/u/Library/Caches/ab", true), ("$HOME/.npm/*", "/u/.npm/_cacache", true),
        ("/u/library/caches/A", "/u/Library/Caches/a/b", true), ("~/Library/Caches/a/keep", "/u/Library/Caches/a", true),
        ("# ~/.npm", "/u/.npm", false), ("npm", "/u/.npm", false), ("", "/u/.npm", false),
    ])
    func covers(line: String, path: String, expected: Bool) {
        #expect(MoleWhitelist(text: line, home: "/u").covers(path) == expected)
    }
}

struct CacheComparisonTests {
    private func entry(_ path: String, _ size: Int64) -> PreviewEntry { .init(section: "App caches", path: path, size: size) }

    @Test func countsFoldersAndTheirPartsAsTheSameCache() {
        let comparison = CacheComparison(
            [entry("/a", 100), entry("/b/1", 30), entry("/mine", 5)],
            [entry("/a/1", 60), entry("/a/2", 20), entry("/b", 100), entry("/theirs", 20)])
        #expect(comparison.onlyFirst == [entry("/a", 20), entry("/mine", 5)])
        #expect(comparison.onlySecond == [entry("/b", 70), entry("/theirs", 20)])
        #expect(abs(comparison.coverage - 0.55) < 0.001)
    }

    @Test func nothingToFindIsCovered() { #expect(CacheComparison([], []).coverage == 1) }
}
