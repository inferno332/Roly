// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct DiskMemoryTests {
    private let sandbox: Sandbox
    private let scanner: DiskScanner

    init() throws {
        sandbox = try Sandbox()
        scanner = DiskScanner(home: sandbox.home.path)
    }

    private func index() async throws -> DiskIndex { try await scanner.scan(sandbox.home).index }
    private func folder(_ path: String) -> URL { sandbox.home.appending(path: path) }

    /// What a scan of that folder alone would show.
    private func expectSame(_ known: DiskReport, _ url: URL) async throws {
        let fresh = try await scanner.report(of: url)
        #expect(known.entries == fresh.entries)
        #expect(known.totalSize == fresh.totalSize)
        #expect(known.scanStatus == fresh.scanStatus)
        #expect(known.largeFilesBySize == fresh.largeFilesBySize)
    }

    @Test func aFolderInsideShowsTheSameAsAScanOfItsOwn() async throws {
        let linked = try sandbox.file("A/one/linked", bytes: 3_000_000)
        try sandbox.file("A/one/deep/er/film.mov", bytes: 2_000_000)
        try sandbox.file("A/two/Tên có dấu/b", bytes: 40_000)
        try sandbox.file("A/app/node_modules/tool/tool.node", bytes: 2_000_000)
        try sandbox.file("A/top", bytes: 9_000)
        try sandbox.file("B/other", bytes: 1)
        try sandbox.file("A/closed/x", bytes: 5_000)
        // Its other name lies outside of A, so A has it once.
        try FileManager.default.linkItem(at: linked, to: folder("B/linked"))
        let closed = folder("A/closed").path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed) }

        let index = try await index()
        for path in ["A", "A/one", "A/one/deep", "A/one/deep/er", "A/two", "A/two/Tên có dấu", "A/app", "B"] {
            let known = try #require(await scanner.report(of: folder(path), from: index), "\(path)")
            try await expectSame(known, folder(path))
        }
        // Tool data and what cannot be read are left to a scan.
        #expect(await scanner.report(of: folder("A/app/node_modules"), from: index) == nil)
        #expect(await scanner.report(of: folder("A/closed"), from: index) == nil)
    }

    /// The names lie in one folder, in several, some levels apart, and in tool data.
    @Test func aFileWithSeveralNamesCountsWhereAScanWouldCountIt() async throws {
        for (index, bytes) in [50_000, 2_000_000].enumerated() {
            let file = try sandbox.file("A/y/deep/file\(index)", bytes: bytes)
            for path in ["A/y/deep/same", "A/y/other/x", "A/x/file", "A/x/more/file", "A/app/node_modules/file", "B/a/file", "B/b/file"] {
                // `A/x` holds a name and has another further inside.
                let other = folder(path + "\(index)")
                try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.linkItem(at: file, to: other)
            }
        }
        let index = try await index()
        for path in ["A", "A/y", "A/y/deep", "A/y/other", "A/x/more", "A/app", "B", "B/b"] {
            let known = try #require(await scanner.report(of: folder(path), from: index), "\(path)")
            try await expectSame(known, folder(path))
        }
        #expect(await scanner.report(of: folder("A/x"), from: index) == nil)
    }

    @Test func noticesWhatIsNewOrGone() async throws {
        try sandbox.file("A/one/a", bytes: 5_000)
        let film = try sandbox.file("A/one/film.mov", bytes: 2_000_000)
        try sandbox.file("A/two/b", bytes: 5_000)
        let index = try await index()
        try FileManager.default.removeItem(at: film)
        let known = try #require(await scanner.report(of: folder("A/one"), from: index))
        #expect(known.entries.map(\.name) == ["a"])
        #expect(try #require(await scanner.report(of: folder("A"), from: index)).largeFiles.isEmpty)
        try sandbox.file("A/three/c", bytes: 5_000)
        #expect(await scanner.report(of: folder("A"), from: index) == nil)
    }

    @Test func remembersUntilToldToForget() async throws {
        try sandbox.file("A/one/in/a", bytes: 5_000)
        try sandbox.file("A/two/in/b", bytes: 5_000)
        let memory = DiskMemory(scanner: scanner)
        func size(_ path: String) async throws -> Int64 { try await memory.report(of: folder(path)).totalSize }
        _ = try await size("A")
        let (one, two) = (try await size("A/one"), try await size("A/two"))
        try sandbox.file("A/one/in/more", bytes: 90_000)
        try sandbox.file("A/two/in/more", bytes: 90_000)
        #expect(try await size("A/one") == one)

        memory.forget([folder("A/one/in/a").path])
        #expect(try await size("A/one") >= one + 90_000)
        #expect(try await size("A/two") == two)
        memory.forgetAll()
        #expect(try await size("A/two") >= two + 90_000)
    }
}
