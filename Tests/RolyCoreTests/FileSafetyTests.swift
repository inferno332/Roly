// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

/// Names that are written in more than one way, and files that are not what their name says.
struct FileSafetyTests {
    let sandbox: Sandbox
    let files = FileManager.default
    init() throws { sandbox = try Sandbox() }

    /// The Trash was emptied, and Finder put another file there under the same name.
    @Test func restoreLeavesAnotherFileWithTheSameNameInTheTrash() async throws {
        let file = try sandbox.file("Documents/RolyTest-\(UUID().uuidString)")
        let trasher = Trasher(pathGuard: sandbox.pathGuard)
        let item = try #require(await trasher.move([.init(path: file.path, size: 10, purpose: .userFile)]).moved.first)
        defer { try? files.removeItem(at: item.trashed) }
        #expect(item.isInTrash)
        try files.removeItem(at: item.trashed)
        try Data(count: 77).write(to: item.trashed)
        try files.setAttributes([.creationDate: Date.now.addingTimeInterval(-900)], ofItemAtPath: item.trashed.path)

        #expect(!item.isInTrash && !item.canComeBack)
        let (restored, failures) = await trasher.restore([item])
        #expect(restored.isEmpty && failures.map(\.kind) == [.missing])
        #expect(files.fileExists(atPath: item.trashed.path) && !files.fileExists(atPath: file.path))
    }

    /// A copy of the disk on a new Mac gives the file another number.
    @Test func aCopyWithTheSameDateIsStillTheFile() throws {
        let file = try sandbox.file("trash/a"), date = Date(timeIntervalSince1970: 1_000_000)
        try files.setAttributes([.creationDate: date], ofItemAtPath: file.path)
        let item = TrashedItem(original: URL(filePath: "/u/a"), trashed: file, size: 1, identity: .init(path: file.path))
        let copy = try sandbox.file("trash/b")
        try files.removeItem(at: file)
        try files.moveItem(at: copy, to: file)
        #expect(!item.isInTrash)
        try files.setAttributes([.creationDate: date], ofItemAtPath: file.path)
        #expect(item.isInTrash)
    }

    @Test func aHistoryWithoutIdentitiesCanStillBeRead() throws {
        let file = try sandbox.file("trash/a")
        let old = #"{"original":"file:///u/a","trashed":"\#(file.absoluteString)","size":1}"#
        #expect(try JSONDecoder().decode(TrashedItem.self, from: Data(old.utf8)).isInTrash)
    }

    /// Such a mark stays behind when an emoji is taken out of a name. Swift joins it with the slash before it.
    @Test func alwaysSkipCoversNamesThatStartWithAMark() async throws {
        let film = try sandbox.file("Movies/Keep/\u{FE0F}RolyTest-\(UUID().uuidString).mov")
        let keep = film.deletingLastPathComponent().path
        let result = await Trasher(pathGuard: sandbox.pathGuard, protected: [keep])
            .move([.init(path: film.path, size: 1, purpose: .userFile)])
        for item in result.moved { try? files.removeItem(at: item.trashed) }
        #expect(result.moved.isEmpty && files.fileExists(atPath: film.path))
        #expect(ProtectedPaths.blocks(keep, [film.path]))
    }

    /// "ự" can be one letter or a "u" with two marks. The disk takes both for the same name.
    @Test(arguments: [true, false], [true, false])
    func alwaysSkipKnowsANameInEveryForm(isSplitOnDisk: Bool, isSplitInList: Bool) async throws {
        func form(_ text: String, _ isSplit: Bool) -> String {
            isSplit ? text.decomposedStringWithCanonicalMapping : text.precomposedStringWithCanonicalMapping
        }
        let movies = try sandbox.file("Movies/x").deletingLastPathComponent().path, name = "Dự án RolyTest-\(UUID().uuidString)"
        // `FileManager` would write the name in its own form.
        let folder = movies + "/" + form(name, isSplitOnDisk), film = folder + "/" + form("Hè.mov", isSplitOnDisk)
        #expect(mkdir(folder, 0o700) == 0)
        close(open(film, O_CREAT | O_WRONLY, 0o600))
        let listed = movies + "/" + form(name, isSplitInList)

        #expect(ProtectedPaths.blocks(film, [listed]) && ProtectedPaths.blocks(folder, [listed + "/" + form("Hè.mov", isSplitInList)]))
        #expect(!ProtectedPaths.blocks(folder + " 2", [listed]))
        #expect(TrashRefusal.reason(for: film, pathGuard: sandbox.pathGuard, protected: [listed]) == .excluded)
        for protected in [listed, listed + "/" + form("Hè.mov", isSplitInList)] {
            let result = await Trasher(pathGuard: sandbox.pathGuard, protected: [protected])
                .move([film, folder].map { .init(path: $0, size: 1, purpose: .userFile) })
            for item in result.moved { try? files.removeItem(at: item.trashed) }
            #expect(result.moved.isEmpty && files.fileExists(atPath: film))
        }
    }

    /// Many at once must give the same answers as one by one.
    @Test func manyPicksAreCheckedLikeOne() throws {
        var paths = try (0..<300).map { try sandbox.file("Movies/\($0).mov").path }
        paths += try [".ssh/id", "Movies/Keep/a.mov", "Library/Mail/x", "Pictures/A.photoslibrary/b"].map { try sandbox.file($0).path }
        paths += [sandbox.home.path + "/Movies", sandbox.home.path + "/Movies/gone/x", "/etc/hosts", "relative"]
        let protected = [sandbox.home.path + "/Movies/Keep", paths[7]]
        let movable = TrashRefusal.movable(paths, pathGuard: sandbox.pathGuard, protected: protected)
        #expect(movable == Set(paths.filter { TrashRefusal.reason(for: $0, pathGuard: sandbox.pathGuard, protected: protected) == nil }))
        #expect(movable.count == 299)
        #expect(TrashRefusal.movable([], pathGuard: sandbox.pathGuard, protected: []).isEmpty)
    }

    @Test func theSavedListsKnowANameInEveryForm() throws {
        let composed = "/u/Dự án".precomposedStringWithCanonicalMapping, split = composed.decomposedStringWithCanonicalMapping
        #expect(Array(composed.utf8) != Array(split.utf8))
        let list = ProtectedPaths(store: JSONStore(name: "protected.json", folder: sandbox.home), home: sandbox.home.path)
        try list.save([composed, split])
        #expect(list.load().count == 1 && list.load().filter { $0 != split }.isEmpty)

        func batch(_ path: String, _ date: Double) -> HistoryBatch {
            .init(title: "", items: [.init(original: URL(filePath: "/u/a"), trashed: URL(filePath: path), size: 1)], date: Date(timeIntervalSince1970: date))
        }
        // The later move has the place in the Trash.
        let old = batch(composed, 1), new = batch(split, 2)
        #expect(HistoryBatch.withoutReplaced([new, old]) == [new])
    }

    /// The folder around the copy that stays must not be offered.
    @Test func aFolderWithTheKeptCopyIsFoundWhateverItsName() {
        let kept = "/u/app/dist/\u{FE0F}film.mov"
        #expect(kept.pathAndFolders == [kept, "/u/app/dist", "/u/app", "/u"])
        let row = CleanItem(category: .project, title: "dist", location: "/u/app/dist", requests: [.init(path: "/u/app/dist", size: 1, purpose: .userFile)])
        #expect([row].usable(listed: [], kept: [kept], protected: []).isEmpty)
    }

    @Test func aProgramInAFolderThatStartsWithAMarkIsNoticed() {
        #expect(FolderUse(workFolders: ["/u/app/\u{FE0F}web"]).isWorkedOn("/u/app"))
    }

    @Test func molesWhitelistCoversNamesThatStartWithAMark() {
        #expect(MoleWhitelist(text: "~/Keep", home: "/u").covers("/u/Keep/\u{FE0F}web/dist"))
    }

    @Test(arguments: [("\u{FE0F}web/dist", "a"), ("web/dist", "\u{FE0F}a")])
    func trackedFilesAreFoundWhenANameStartsWithAMark(folder: String, file: String) async throws {
        try sandbox.file("repo/\(folder)/\(file)")
        let repository = try #require(PathGuard.canonical(sandbox.home.path)) + "/repo"
        let git = try #require(["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"].first(where: files.isExecutableFile))
        for arguments in [["init", "-q"], ["add", "."]] {
            _ = try await CommandRunner.run(URL(filePath: git), ["-C", repository] + arguments)
        }
        #expect(await TrackedFiles().untracked([repository + "/" + folder]).isEmpty)
    }

    @Test func molesWhitelistKnowsANameInEveryForm() {
        let composed = "/u/Dự án/web".precomposedStringWithCanonicalMapping, split = composed.decomposedStringWithCanonicalMapping
        #expect(MoleWhitelist(text: composed, home: "/u").covers(split))
        #expect(MoleWhitelist(text: split, home: "/u").covers(composed))
        #expect(MoleWhitelist(text: composed, home: "/u").covers(composed.uppercased().replacing("/U/", with: "/u/")))
        #expect(MoleWhitelist(text: "~/site [old]/dist", home: "/u").covers("/u/site [old]/dist"))
    }

    /// Git keeps the form and the case in which a name was added.
    @Test(arguments: ["Dự án".decomposedStringWithCanonicalMapping, "DỰ ÁN".precomposedStringWithCanonicalMapping])
    func trackedFilesAreFoundWhenTheIndexWritesTheNameAnotherWay(name: String) async throws {
        let repository = try #require(PathGuard.canonical(sandbox.home.path)) + "/repo"
        func git(_ arguments: String...) async throws {
            let git = try #require(["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"].first(where: files.isExecutableFile))
            _ = try await CommandRunner.run(URL(filePath: git), ["-C", repository] + arguments)
        }
        // `FileManager` would write the name in its own form.
        for folder in [repository, repository + "/" + name, repository + "/\(name)/build", repository + "/\(name)/dist"] {
            #expect(mkdir(folder, 0o700) == 0)
        }
        close(open(repository + "/\(name)/build/a", O_CREAT | O_WRONLY, 0o600))
        try await git("init", "-q")
        try await git("config", "core.precomposeunicode", "false")
        try await git("add", ".")
        try await git("config", "core.precomposeunicode", "true")
        let project = repository + "/" + "Dự án".precomposedStringWithCanonicalMapping
        #expect(rename(repository + "/" + name, repository + "/x") == 0 && rename(repository + "/x", project) == 0)
        #expect(await TrackedFiles().untracked([project + "/build", project + "/dist"]) == [project + "/dist"])
    }

    /// Cargo builds `target/debug/app` as a second name of a file in `target/debug/deps`.
    @Test func aFileWithTwoNamesCountsOnce() throws {
        let file = try sandbox.file("target/debug/deps/app-1", bytes: 500_000), folder = sandbox.home.appending(path: "target")
        try files.linkItem(at: file, to: folder.appending(path: "debug/app"))
        let size = FileSize.allocated(at: file)
        #expect(size >= 500_000)
        #expect(FileSize.allocated(at: folder) == size)
        #expect(BuildFolderContents.size(of: folder.path, quietSince: .now.addingTimeInterval(60), installRecord: nil) == size)
    }

    @Test func aDuplicateWithHolesCountsWhatItTakes() async throws {
        let paths = ["a.img", "b.img"].map { sandbox.home.path + "/" + $0 }
        for path in paths {
            let file = open(path, O_CREAT | O_RDWR, 0o600)
            #expect(pwrite(file, "x", 1, 0) == 1 && ftruncate(file, 50_000_000) == 0)
            close(file)
        }
        let copy = try #require(await DuplicateFinder(home: sandbox.home.path).group(paths).items.first)
        #expect(copy.size == FileSize.allocated(at: URL(filePath: copy.location)) && copy.size < 50_000_000)
    }

    /// Built by the user and kept outside the Applications folders, so only macOS knows the app itself.
    @Test func dataOfHelpersOfAnAppElsewhereStays() async throws {
        for path in ["Preferences/com.acme.editor.helper.plist", "Caches/com.acme.editor/a", "Application Support/com.acme.license/key",
                     "Preferences/net.solo.app.agent.plist", "Preferences/com.gone.editor.plist"] { try sandbox.file("Library/" + path) }
        let scanner = OrphanScanner(library: sandbox.home.appending(path: "Library")) { ["com.acme.editor", "net.solo.app"].contains($0) }
        let items = await scanner.scan(installed: [], now: .now.addingTimeInterval(90 * 86_400))
        #expect(items.map(\.title) == ["com.gone.editor"])
    }
}
