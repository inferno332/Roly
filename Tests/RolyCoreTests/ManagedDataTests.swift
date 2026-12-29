// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct ManagedDataTests {
    let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    private func search(canReadProtected: Bool = true) async -> [ManagedItem] {
        await ManagedData(home: sandbox.home.path, library: sandbox.root.path + "/Library", canReadProtected: canReadProtected, minimum: 100_000).search()
    }

    @Test func listsWhatIsLargeWithTheLargestFirst() async throws {
        try sandbox.file("Library/pnpm/store/v10/a", bytes: 200_000)
        try sandbox.file("Library/Developer/CoreSimulator/Devices/one/a", bytes: 400_000)
        try sandbox.file(".m2/repository/a", bytes: 50_000)
        let found = await search()
        #expect(found.map(\.name) == ["Simulator data", "pnpm store"])
        #expect(found.first?.path == sandbox.home.path + "/Library/Developer/CoreSimulator/Devices")
    }

    @Test func leavesOutWhatMacOSGuardsWithoutFullDiskAccess() async throws {
        try sandbox.file("Library/Application Support/MobileSync/Backup/a", bytes: 200_000)
        #expect(await search().map(\.name) == ["iOS backups"])
        #expect(await search(canReadProtected: false).isEmpty)
    }

    @Test func listsModelsGamesAndVirtualMachines() async throws {
        try sandbox.file(".ollama/models/blobs/a", bytes: 200_000)
        try sandbox.file("Library/Application Support/Steam/steamapps/common/a", bytes: 400_000)
        try sandbox.file("Library/Containers/com.utmapp.UTM/Data/Documents/Linux.utm/a", bytes: 600_000)
        #expect(await search().map(\.name) == ["UTM virtual machines", "Steam games", "Ollama models"])
        #expect(await search(canReadProtected: false).map(\.name) == ["Steam games", "Ollama models"])
    }

    @Test func listsExtensionsAndChatFiles() async throws {
        try sandbox.file(".vscode/extensions/a/a", bytes: 600_000)
        try sandbox.file("Library/Application Support/ZaloData/media/a", bytes: 400_000)
        try sandbox.file("Library/Application Support/ZaloData/Database/a", bytes: 900_000)
        try sandbox.file("Library/Messages/Attachments/00/a", bytes: 200_000)
        #expect(await search().map(\.name) == ["VS Code extensions", "Zalo files", "Messages attachments"])
        #expect(await search(canReadProtected: false).map(\.name) == ["VS Code extensions", "Zalo files"])
    }

    @Test func listsMediaAndTheSoundsOfAllUsers() async throws {
        try sandbox.file("Library/Application Support/Spotify/PersistentCache/Storage/a", bytes: 600_000)
        try sandbox.file("Library/Group Containers/243LU875E5.groups.com.apple.podcasts/Library/Cache/a.mp3", bytes: 400_000)
        try sandbox.file("../Library/Application Support/Logic/a.caf", bytes: 800_000)
        #expect(await search().map(\.name) == ["Logic sounds", "Spotify data", "Podcasts downloads"])
        #expect(await search(canReadProtected: false).map(\.name) == ["Logic sounds", "Spotify data"])
    }

    @Test func tellsWhatTheTrashHolds() async throws {
        try sandbox.file(".Trash/Old movie.mov", bytes: 300_000)
        #expect(await search().map(\.name) == ["Trash"])
        // macOS guards it as well.
        #expect(await search(canReadProtected: false).isEmpty)
    }

    @Test func extensionsThatCanBeRemovedAreNotCountedAgain() async throws {
        let folder = ".cursor/extensions/"
        try sandbox.file(folder + "a.one-1.0/a", bytes: 900_000)
        try sandbox.file(folder + "a.one-2.0/a", bytes: 300_000)
        try Data(#"{"a.one-1.0": true}"#.utf8).write(to: sandbox.file(folder + ".obsolete"))
        try Data(#"[{"relativeLocation": "a.one-2.0"}]"#.utf8).write(to: sandbox.file(folder + "extensions.json"))
        let items = await search()
        #expect(items.map(\.name) == ["Cursor extensions"])
        #expect(items.allSatisfy { (300_000..<400_000).contains($0.size) })
    }

    @Test func doesNotFollowALink() async throws {
        let elsewhere = try sandbox.file("elsewhere/a", bytes: 200_000).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: sandbox.home.appending(path: ".lmstudio"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: sandbox.home.appending(path: ".lmstudio/models"), withDestinationURL: elsewhere)
        #expect(await search().isEmpty)
    }
}
