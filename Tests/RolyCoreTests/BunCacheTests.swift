// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct BunCacheTests {
    private let sandbox: Sandbox
    private var scanner: CleanScanner { CleanScanner(home: sandbox.home.path) }

    init() throws { sandbox = try Sandbox() }

    @Test func theCacheIsOneFolderInItsUsualRow() async throws {
        try sandbox.file(".bun/install/cache/a.npm", bytes: 5000)
        try sandbox.file(".bun/install/cache/react@19/index.js", bytes: 5000)
        try sandbox.file(".bun/install/global/package.json")

        let item = try #require(await scanner.bunCache { false })

        #expect(item.id == "developer:\(sandbox.home.path)/.bun/install")
        #expect(item.title == "bun · install")
        #expect(item.requests.map(\.path) == [sandbox.home.path + "/.bun/install/cache"])
        #expect(item.size == FileSize.allocated(at: sandbox.home.appending(path: ".bun/install/cache")))
        #expect(throws: Never.self) { try sandbox.pathGuard.validate(item.requests[0].path, for: item.requests[0].purpose) }
    }

    @Test func aRunningOrUnknownBunKeepsItsCache() async throws {
        try sandbox.file(".bun/install/cache/a.npm")
        #expect(await scanner.bunCache { true } == nil)
        #expect(await scanner.bunCache { throw CancellationError() } == nil)
    }

    @Test(arguments: [("~/.bun/install/cache/*", true), ("/Users/a/.bun/install/cache", true), ("# ~/.bun/install/cache", false), ("~/.npm", false)])
    func molesWhitelistCounts(line: String, isKept: Bool) async throws {
        try sandbox.file(".bun/install/cache/a.npm")
        try Data((line + "\n").utf8).write(to: sandbox.file(".config/mole/whitelist"))
        #expect(await (scanner.bunCache { false } == nil) == isKept)
    }

    @Test func aMissingEmptyOrLinkedCacheIsNotListed() async throws {
        #expect(await scanner.bunCache { false } == nil)
        try sandbox.file("elsewhere/a.npm")
        let cache = sandbox.home.appending(path: ".bun/install/cache")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        #expect(await scanner.bunCache { false } == nil)
        try FileManager.default.removeItem(at: cache)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: sandbox.home.appending(path: "elsewhere"))
        #expect(await scanner.bunCache { false } == nil)
    }

    /// Mole still lists each package when `bun` is installed somewhere else.
    @Test func molesOwnRowDoesNotComeOnTop() async throws {
        try sandbox.file(".bun/install/cache/a.npm")
        let item = try #require(await scanner.bunCache { false })
        let fromMole = scanner.caches(from: [
            .init(section: "Developer tools", path: sandbox.home.path + "/.bun/install/cache/a.npm", size: 10),
        ])
        #expect(fromMole.usable(listed: Set(item.requests.map(\.path)), kept: [], protected: []).isEmpty)
    }
}
