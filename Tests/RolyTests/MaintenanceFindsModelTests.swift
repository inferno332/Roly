// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import Roly
@testable import RolyCore

/// Stands in for `hdiutil`: the images that are mounted now, and what was ejected.
private actor Mounts {
    private var images: [String: String]
    private(set) var ejected: [String] = []
    init(_ images: [String: String]) { self.images = images }

    func mount(_ images: [String: String]) { self.images = images }

    func run(_ tool: URL, _ arguments: [String]) throws -> Data {
        guard tool.lastPathComponent == "hdiutil" else { throw CommandError.failed(command: "lsof", code: 1, message: "") }
        if arguments.first == "detach" {
            ejected.append(arguments[1])
            images[arguments[1]] = nil
            return Data()
        }
        let list = images.sorted { $0.key < $1.key }.map { device, path -> [String: Any] in
            ["image-path": path, "system-entities": [["dev-entry": device, "mount-point": "/Volumes/\(URL(filePath: path).lastPathComponent)"]]]
        }
        return try PropertyListSerialization.data(fromPropertyList: ["images": list], format: .xml, options: 0)
    }
}

@MainActor
struct MaintenanceFindsModelTests {
    private func scanned(_ mounts: Mounts, _ home: TestHome) async -> MaintenanceFindsModel {
        let model = MaintenanceFindsModel(library: home.home.appending(path: "Library")) { try await mounts.run($0, $1) }
        await model.scan()
        return model
    }

    /// macOS gives the number of an ejected disk to the next one.
    @Test func anotherImageWithTheSameNumberIsNotTicked() async throws {
        try await TestHome.run { home in
            let mounts = Mounts(["/dev/disk4": "/d/First.dmg"])
            let model = await scanned(mounts, home)
            model.chosenImages = ["/dev/disk4"]

            await mounts.mount(["/dev/disk4": "/d/Second.dmg"])
            await model.scan()

            #expect(model.images?.map(\.name) == ["Second.dmg"])
            #expect(model.chosenImages.isEmpty)
        }
    }

    @Test func findsAFileAgainOnceItWasPutBack() async throws {
        try await TestHome.run { home in
            let broken = try home.file("Library/Preferences/com.acme.demo.plist", "not a list")
            let model = await scanned(Mounts([:]), home)
            model.chosenFiles = [broken.path]
            await model.trash(using: home.history)
            #expect(!home.exists(broken) && model.preferences?.isEmpty == true && model.result != nil)

            await home.history.restore(try #require(home.history.batches.first))
            await model.relist([broken.path])
            #expect(model.preferences?.map(\.path) == [broken.path])
            #expect(model.chosenFiles.isEmpty && model.result == nil)
        }
    }

    /// Asking for the mounted images takes a while, and the files were looked for before.
    @Test func findsAFileThatWasPutBackDuringASearch() async throws {
        try await TestHome.run { home in
            let broken = try home.file("Library/Preferences/com.acme.demo.plist", "not a list")
            let (hold, release) = AsyncStream.makeStream(of: Void.self), mounts = Mounts([:])
            let isAsked = OSAllocatedUnfairLock(initialState: 0)
            let model = MaintenanceFindsModel(library: home.home.appending(path: "Library")) {
                if $0.lastPathComponent == "hdiutil", isAsked.withLock({ $0 += 1; return $0 }) == 2 { for await _ in hold {} }
                return try await mounts.run($0, $1)
            }
            await model.scan()
            model.chosenFiles = [broken.path]
            await model.trash(using: home.history)
            let search = Task { await model.scan() }
            await wait { isAsked.withLock { $0 } == 2 }

            await home.history.restore(try #require(home.history.batches.first))
            await model.relist([broken.path])
            release.finish()
            await search.value

            #expect(model.preferences?.map(\.path) == [broken.path] && !model.isScanning)
        }
    }

    @Test func anImageThatTookThePlaceOfAnotherStaysMounted() async throws {
        try await TestHome.run { home in
            let mounts = Mounts(["/dev/disk4": "/d/First.dmg", "/dev/disk5": "/d/Other.dmg"])
            let model = await scanned(mounts, home)
            model.chosenImages = ["/dev/disk4", "/dev/disk5"]

            // The list on screen is older than this change.
            await mounts.mount(["/dev/disk4": "/d/Second.dmg", "/dev/disk5": "/d/Other.dmg"])
            await model.eject()

            #expect(await mounts.ejected == ["/dev/disk5"])
            #expect(model.imageErrors.count == 1)
            #expect(model.images?.map(\.name) == ["Second.dmg"])
        }
    }
}
