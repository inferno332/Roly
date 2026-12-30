// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import RolyCore

/// Every row of the table in `docs/native-build-folders.md` has a folder here that must stay.
struct BuildFolderFinderTests {
    private let sandbox: Sandbox
    private let home: String
    private static let long = Date.now.addingTimeInterval(-30 * 86_400)

    init() throws {
        sandbox = try Sandbox()
        home = try #require(PathGuard.canonical(sandbox.home.path))
    }

    private func finder(_ use: FolderUse = FolderUse(), folders: [String] = ["Projects"], git: TrackedFiles = TrackedFiles()) -> BuildFolderFinder {
        let home = home
        return BuildFolderFinder(home: home, folders: { folders.map { home + "/" + $0 } }, pathGuard: sandbox.pathGuard, files: git) { _ in use }
    }

    /// Paths below `Projects`.
    private func found(_ use: FolderUse = FolderUse(), git: TrackedFiles = TrackedFiles()) async throws -> [String] {
        makeOld()
        return try await finder(use, git: git).search().map { String($0.path.dropFirst(home.count + "/Projects/".count)) }.sorted()
    }

    private func add(_ paths: String...) throws {
        for path in paths { try sandbox.file("Projects/" + path, bytes: 5_000) }
    }

    /// Everything was last changed a month ago, except what a test changes after this.
    private func makeOld() {
        guard let all = FileManager.default.enumerator(atPath: home) else { return }
        for case let path as String in all where !touched.paths.contains(home + "/" + path) { setDate(Self.long, home + "/" + path) }
    }

    private final class Touched { var paths = Set<String>() }
    private let touched = Touched()

    private func touch(_ path: String, _ date: Date = .now) {
        let path = home + "/Projects/" + path
        touched.paths.insert(path)
        setDate(date, path)
    }

    private func setDate(_ date: Date, _ path: String) {
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
    }

    private func addWeb(_ project: String = "web") throws {
        try add("\(project)/package.json", "\(project)/package-lock.json", "\(project)/node_modules/.package-lock.json", "\(project)/node_modules/a/index.js")
    }

    /// The Clean Up page keeps one finder for as long as Roly runs, which can be weeks.
    @Test func countsTheQuietDaysFromTheSearch() async throws {
        try addWeb()
        makeOld()
        let home = home, clock = OSAllocatedUnfairLock(initialState: Self.long)
        let finder = BuildFolderFinder(
            home: home, folders: { [home + "/Projects"] }, pathGuard: sandbox.pathGuard, now: clock.withLock { $0 }) { _ in FolderUse() }
        #expect(try await finder.search().isEmpty, "Made only now")

        clock.withLock { $0 = .now }

        #expect(try await finder.search().map(\.path) == [home + "/Projects/web/node_modules"])
    }

    // MARK: Found

    @Test func findsWhatCanBeMadeAgain() async throws {
        try addWeb()
        try add("web/dist/app.js", "web/.next/a", "rust/Cargo.toml", "rust/target/debug/a", "py/requirements.txt", "py/.venv/pyvenv.cfg",
                "py/src/__pycache__/a.pyc", "net/App.csproj", "net/bin/Debug/a.dll", "net/obj/a", "php/composer.json", "php/vendor/a/b.php")
        #expect(try await found() == [
            "net/bin", "net/obj", "php/vendor", "py/.venv", "py/src/__pycache__", "rust/target", "web/.next", "web/dist", "web/node_modules",
        ])
    }

    @Test func givesTheSizeAndListsTheLargestFirst() async throws {
        try add("a/Makefile", "a/dist/one", "b/Makefile")
        try sandbox.file("Projects/b/dist/two", bytes: 90_000)
        makeOld()
        let entries = try await finder().search()
        #expect(entries.map(\.path) == ["b", "a"].map { "\(home)/Projects/\($0)/dist" })
        #expect(entries.map(\.size) == entries.map { FileSize.allocated(at: URL(filePath: $0.path)) })
        #expect(entries.allSatisfy { $0.section == "Project" && $0.size > 0 })
    }

    @Test func aSwiftPackageWithDependenciesKeepsTheirSource() async throws {
        try add("one/Package.swift", "one/.build/arm64-apple-macosx/a.o", "one/.build/workspace-state.json",
                "two/Package.swift", "two/.build/arm64-apple-macosx/a.o", "two/.build/checkouts/dep/.git/HEAD", "two/.build/artifacts/x",
                "two/.build/index-build/arm64-apple-macosx/b.o", "two/.build/index-build/checkouts/dep/a.swift")
        #expect(try await found() == ["one/.build", "two/.build/arm64-apple-macosx", "two/.build/index-build/arm64-apple-macosx"])
    }

    // MARK: Someone's own work

    @Test(arguments: ["dist/.git/HEAD", "dist/deep/down/.git/HEAD", "dist/deploy/program-keypair.json", "dist/unit/terraform.tfstate", "dist/Cargo.toml", "dist/pyproject.toml"])
    func leavesOutOwnWork(file: String) async throws {
        try add("app/Makefile", "app/dist/a", "app/" + file)
        #expect(try await found().isEmpty)
    }

    @Test(arguments: ["build", "dist", "target", "venv", "vendor", "bin", "obj", "coverage"])
    func aCommonNameOutsideAProjectIsNotOutput(name: String) async throws {
        try add("holiday/\(name)/pyvenv.cfg", "holiday/\(name)/Debug/photo.jpg")
        #expect(try await found().isEmpty)
    }

    /// `~/Projects` itself is no project.
    @Test func aProjectBesideItDoesNotCount() async throws {
        try add("app/Makefile", "build/a")
        #expect(try await found().isEmpty)
    }

    @Test func scriptsAndSourceStay() async throws {
        try add("app/Makefile", "app/bin/deploy.sh", "go/go.mod", "go/vendor/dep/a.go", "net/App.csproj", "net/bin/tool.sh", "py/pyproject.toml", "py/venv/a")
        #expect(try await found().isEmpty)
    }

    @Test func packagesWithoutALockFileOrRecordStay() async throws {
        try add("nolock/package.json", "nolock/node_modules/.package-lock.json", "norecord/package.json", "norecord/package-lock.json",
                "norecord/node_modules/a.js", "mixed/package.json", "mixed/yarn.lock", "mixed/node_modules/.modules.yaml",
                "bun/package.json", "bun/bun.lock", "bun/node_modules/a.js")
        #expect(try await found().isEmpty)
    }

    @Test func packagesEditedAfterTheInstallStay() async throws {
        try addWeb("edited")
        try addWeb("cached")
        try addWeb("looked")
        try add("cached/node_modules/.cache/x/a", "cached/node_modules/.vite/a", "looked/node_modules/.DS_Store")
        let later = Self.long.addingTimeInterval(3600)
        touch("edited/node_modules/a/index.js", later)
        ["cached/node_modules/.cache/x/a", "cached/node_modules/.vite/a", "looked/node_modules/.DS_Store"].forEach { touch($0, later) }
        #expect(try await found() == ["cached/node_modules", "looked/node_modules"])
    }

    // MARK: Git

    private func git(_ arguments: String..., in folder: String) async throws {
        let git = try #require(["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"].first(where: FileManager.default.isExecutableFile))
        let name = ["-c", "user.name=Test", "-c", "user.email=test@example.com"]
        _ = try await CommandRunner.run(URL(filePath: git), ["-C", home + "/Projects/" + folder] + name + arguments)
    }

    @Test func whatGitTracksStays() async throws {
        try add("app/Makefile", "app/dist/kept.js", "app/build/a.o", "app/we*ird [x]/dist/kept", "app/we*ird [x]/build/a")
        try await git("init", "-q", in: "app")
        try await git("add", "Makefile", "dist", ":(literal)we*ird [x]/dist", in: "app")
        #expect(try await found() == ["app/build", "app/we*ird [x]/build"])
    }

    @Test func aLinkedCopyOfARepositoryCountsAsOne() async throws {
        try add("app/Makefile", "app/dist/kept.js")
        try await git("init", "-q", in: "app")
        try await git("add", ".", in: "app")
        try await git("commit", "-q", "-m", "a", in: "app")
        try await git("worktree", "add", "-q", "../copy", in: "app")
        try add("copy/build/a.o")
        #expect(try await found() == ["copy/build"])
    }

    @Test func withoutAnAnswerFromGitNothingInARepositoryIsListed() async throws {
        try add("app/Makefile", "app/build/a.o", "broken/Makefile", "broken/build/a.o", "broken/.git/nothing", "plain/Makefile", "plain/build/a.o")
        try await git("init", "-q", in: "app")
        #expect(try await found() == ["app/build", "plain/build"])
        #expect(try await found(git: TrackedFiles(git: nil)) == ["plain/build"])
    }

    // MARK: In use

    @Test func aFolderThatChangedThisWeekStays() async throws {
        try add("file/Makefile", "file/dist/a", "folder/Makefile", "folder/dist/a", "old/Makefile", "old/dist/a", "old/dist/.DS_Store")
        touch("file/dist/a", .now.addingTimeInterval(-6.9 * 86_400))
        touch("folder/dist")
        touch("old/dist/a", .now.addingTimeInterval(-7.1 * 86_400))
        touch("old/dist/.DS_Store")
        #expect(try await found() == ["old/dist"])
    }

    @Test func whatAProgramUsesStays() async throws {
        for name in ["open", "work", "named", "free"] { try add("\(name)/Makefile", "\(name)/dist/a") }
        let projects = home + "/Projects"
        let use = FolderUse(opened: ["\(projects)/open/dist/a"], workFolders: ["\(projects)/WORK/dist"], commands: ["serve \(projects)/named/dist --port 80"])
        #expect(try await found(use) == ["free/dist"])
    }

    /// A server in the project needs its packages, though not what it built.
    @Test func packagesOfARunningProjectStay() async throws {
        for name in ["web", "website"] {
            try addWeb(name)
            try add("\(name)/coverage/a")
        }
        let expected = ["web/coverage", "website/coverage", "website/node_modules"]
        #expect(try await found(FolderUse(workFolders: [home + "/Projects/web/src"])) == expected)
        #expect(try await found(FolderUse(commands: ["node \(home)/Projects/web/server.js"])) == expected)
    }

    @Test func outputOfASwiftPackageThatIsBeingBuiltStays() async throws {
        try add("app/Package.swift", "app/.build/arm64-apple-macosx/a.o", "app/.build/checkouts/dep/a.swift")
        #expect(try await found(FolderUse(workFolders: [home + "/Projects/app"])).isEmpty)
    }

    @Test func whatStartsAtLoginStays() async throws {
        for name in ["direct", "script", "free"] { try add("\(name)/Makefile", "\(name)/dist/a", "\(name)/coverage/a") }
        let projects = home + "/Projects"
        let use = FolderUse(agents: ["\(projects)/direct/coverage/run", "/bin/sh\n-c\ncd \(projects)/script && make"])
        #expect(try await found(use) == ["free/coverage", "free/dist", "script/coverage"])
    }

    @Test func aSearchFailsWhenItCannotTellWhatIsInUse() async throws {
        try add("app/Makefile", "app/dist/a")
        makeOld()
        let home = home
        let finder = BuildFolderFinder(home: home, folders: { [home + "/Projects"] }, pathGuard: sandbox.pathGuard) { _ in
            throw FolderUse.Failure.unreadable("a program")
        }
        await #expect(throws: FolderUse.Failure.self) { try await finder.search() }
    }

    // MARK: Where it looks

    @Test func staysOutOfSomePlaces() async throws {
        try add("a/Makefile", "a/Library/dist/a", "a/sub/.git/dist/a", "a/Applications/dist/a", "a/.claude/skills/x/node_modules/a", "a/.claude/skills/x/dist/a",
                "a/.claude/worktrees/x/dist/a", "a/1/2/3/4/dist/a", "a/1/2/3/4/5/dist/a")
        try sandbox.file("elsewhere/Makefile")
        try sandbox.file("elsewhere/dist/a")
        try FileManager.default.createSymbolicLink(atPath: home + "/Projects/a/link", withDestinationPath: home + "/elsewhere")
        try FileManager.default.createSymbolicLink(atPath: home + "/Projects/a/build", withDestinationPath: home + "/elsewhere")
        #expect(try await found() == ["a/.claude/worktrees/x/dist", "a/1/2/3/4/dist"])
    }

    @Test func whatTheUserToldMoleToKeepStays() async throws {
        try add("a/Makefile", "a/dist/a", "b/Makefile", "b/dist/a")
        try Data("~/Projects/a/dist\n".utf8).write(to: sandbox.file(".config/mole/whitelist"))
        #expect(try await found() == ["b/dist"])
    }

    @Test func aFolderThatCannotBeReadIsNotListed() async throws {
        try add("app/Makefile", "app/dist/a", "app/dist/closed/b")
        makeOld()
        let closed = home + "/Projects/app/dist/closed"
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }
        #expect(try await finder().search().isEmpty)
    }

    @Test func looksForProjectFoldersWhenNoneIsChosen() throws {
        for path in ["Workspace/a", "mine/app/package.json", "single/Makefile", "Photos/2024/a.jpg", "Dropbox/app/package.json", "OneDrive - Work/Makefile",
                     "node_modules/x/package.json", ".hidden/Makefile", "Library/x/Makefile", ".codex/worktrees/a"] { try sandbox.file(path) }
        #expect(finder(folders: []).roots().map { String($0.dropFirst(home.count + 1)) }.sorted() == [".codex/worktrees", "Workspace", "mine", "single"])
    }

    @Test func leavesOutChosenFoldersThatSyncOrLieOutsideHome() throws {
        for path in ["Library/CloudStorage/Drive/a", "Dropbox/a", "Projects/x/node_modules/a/b", "Projects/a"] { try sandbox.file(path) }
        let chosen = ["Library/CloudStorage/Drive", "Dropbox", "Projects/x/node_modules/a", "../Applications", "missing", "Projects", "projects"]
        #expect(finder(folders: chosen).roots() == [home + "/Projects"])
    }

    // MARK: Right before the move

    @Test func asksAgainBeforeTheMove() async throws {
        for name in ["a", "b", "c"] { try add("\(name)/Makefile", "\(name)/dist/a") }
        makeOld()
        let paths = try await finder().search().map(\.path)
        #expect(paths.count == 3)
        touch("a/dist/a")
        let use = FolderUse(workFolders: [home + "/Projects/b/dist"])
        #expect(try await finder(use).stillListed(paths + [home + "/Projects/c"]) == [home + "/Projects/c/dist"])
    }
}

struct FolderUseTests {
    @Test func aLongerNameIsAnotherFolder() {
        let use = FolderUse(opened: ["/a/website/x"], workFolders: ["/a/web-old"], commands: ["run /a/web.bak /a/web_2 /a/webé"])
        #expect(!use.isUsed("/a/web") && !use.isWorkedOn("/a/web"))
        for command in ["run /a/web", "java -cp /a/web:/b", "run \"/a/web\"", "run /a/web.bak /A/Web/x"] {
            #expect(FolderUse(commands: [command]).isUsed("/a/web"))
        }
    }

    @Test func seesWhatRuns() async throws {
        let sandbox = try Sandbox()
        let file = try sandbox.file("open/a"), work = try sandbox.file("work/a").deletingLastPathComponent()
        try sandbox.file("free/a")
        let reader = Process(), sleeper = Process()
        reader.executableURL = URL(filePath: "/bin/cat")
        reader.standardInput = try FileHandle(forReadingFrom: file)
        // Never read, so `cat` waits for a second file that never ends.
        reader.arguments = ["/dev/zero"]
        reader.standardOutput = Pipe()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["60"]
        sleeper.currentDirectoryURL = work
        try reader.run()
        try sleeper.run()
        defer {
            reader.terminate()
            sleeper.terminate()
        }
        let home = try #require(PathGuard.canonical(sandbox.home.path))
        var use = try FolderUse.current(in: [home], home: home)
        // The new processes take a moment to become the other programs, and longer on a slow Mac.
        for _ in 0..<100 where !use.isUsed(home + "/open") || !use.isWorkedOn(home + "/work") {
            try await Task.sleep(for: .milliseconds(100))
            use = try FolderUse.current(in: [home], home: home)
        }
        #expect(use.isUsed(home + "/open") && !use.isWorkedOn(home + "/open"))
        #expect(use.isUsed(home + "/work") && use.isWorkedOn(home + "/work"))
        #expect(!use.isUsed(home + "/free"))
    }

    /// A drive that was unplugged leaves the programs that work on it without a folder until they quit.
    @Test func aProgramOnADiskThatIsGoneHidesNothing() async throws {
        let sandbox = try Sandbox(), hdiutil = URL(filePath: "/usr/bin/hdiutil")
        let image = sandbox.root.appending(path: "disk.dmg").path, disk = sandbox.root.appending(path: "disk")
        _ = try await CommandRunner.run(hdiutil, ["create", "-size", "2m", "-fs", "HFS+", "-volname", "RolyTest", image])
        _ = try await CommandRunner.run(hdiutil, ["attach", image, "-nobrowse", "-mountpoint", disk.path])
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["60"]
        sleeper.currentDirectoryURL = disk
        try sleeper.run()
        defer { sleeper.terminate() }
        _ = try await CommandRunner.run(hdiutil, ["detach", disk.path, "-force"])
        let home = try #require(PathGuard.canonical(sandbox.home.path))
        #expect(throws: Never.self) { try FolderUse.current(in: [home], home: home) }
    }

    @Test func readsStartupItems() throws {
        let sandbox = try Sandbox()
        let home = try #require(PathGuard.canonical(sandbox.home.path)), folder = home + "/Library/LaunchAgents"
        #expect(try FolderUse.startupItems(in: folder, home: home).isEmpty)
        try sandbox.file("Projects/app/run")
        try FileManager.default.createSymbolicLink(atPath: home + "/link", withDestinationPath: home + "/Projects/app")
        let item: [String: Any] = [
            "Label": "a", "ProgramArguments": ["~/tool", home + "/link/run"], "EnvironmentVariables": ["PATH": "/bin:/x/venv/bin"], "WorkingDirectory": "/w",
        ]
        try sandbox.file("Library/LaunchAgents/broken.plist")
        try PropertyListSerialization.data(fromPropertyList: item, format: .binary, options: 0).write(to: URL(filePath: folder + "/a.plist"))
        let use = FolderUse(agents: try FolderUse.startupItems(in: folder, home: home))
        for path in ["/w", home + "/tool", home + "/Projects/app", "/x/venv"] { #expect(use.isStartedAtLogin(path)) }
        #expect(!use.isStartedAtLogin("/x/ven"))

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder + "/a.plist")
        #expect(throws: FolderUse.Failure.self) { try FolderUse.startupItems(in: folder, home: home) }
    }
}
