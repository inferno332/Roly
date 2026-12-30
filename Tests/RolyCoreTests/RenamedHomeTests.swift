// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct RenamedHomeTests {
    private let sandbox: Sandbox
    private var users: String { sandbox.root.path }

    init() throws { sandbox = try Sandbox() }

    @Test(arguments: [
        ("/gone/Movies/a", "/home/Movies/a"), ("/gone", "/home"), ("/gone/\u{FE0F}film", "/home/\u{FE0F}film"),
        ("/home/Movies/a", "/home/Movies/a"), ("/home", "/home"), ("/Applications/A.app", "/Applications/A.app"),
    ]) func leadsToTheHomeFolderOfToday(saved: String, now: String) {
        #expect((users + saved).followingHome(sandbox.home.path).utf8.elementsEqual((users + now).utf8))
    }

    @Test func leavesPathsOutsideTheUsersFolder() {
        for path in ["/Volumes/gone/a", "/gone/a", "/", "", users + " 2/gone/a"] { #expect(path.followingHome(sandbox.home.path) == path) }
    }

    @Test func alwaysSkipStillKnowsItsFolders() throws {
        let store = JSONStore<[String]>(name: "protected.json", folder: sandbox.root)
        try store.save([users + "/gone/Movies/Keep"])
        let list = ProtectedPaths(store: store, home: sandbox.home.path).load()
        #expect(ProtectedPaths.blocks(try sandbox.file("Movies/Keep/a.mov").path, list))
    }
}
