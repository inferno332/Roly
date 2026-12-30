// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct ManagedDataTests {
    let sandbox: Sandbox
    init() throws { sandbox = try Sandbox() }

    private func search(canReadProtected: Bool = true) async -> [ManagedItem] {
        await ManagedData(home: sandbox.home.path, root: sandbox.root.path, canReadProtected: canReadProtected, minimum: 100_000).search()
    }

    /// The file inside the folder, then the name and the folder of its row.
    @Test(arguments: [
        (".cache/whisper/large-v3.pt", "Whisper models", ".cache/whisper"),
        (".cache/torch/hub/checkpoints/a.pth", "PyTorch models", ".cache/torch"),
        ("Library/Caches/llama.cpp/a.gguf", "llama.cpp models", "Library/Caches/llama.cpp"),
        ("Library/Application Support/nomic.ai/GPT4All/a.gguf", "GPT4All data", "Library/Application Support/nomic.ai/GPT4All"),
        ("Library/Application Support/Jan/data/llamacpp/models/a/a.gguf", "Jan data", "Library/Application Support/Jan/data"),
        (".docker/models/blobs/sha256/a", "Docker models", ".docker/models"),
        ("Library/Application Support/Google/Chrome/OptGuideOnDeviceModel/1/weights.bin", "Google Chrome models",
         "Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"),
        (".codex/worktrees/1/App/a", "Codex worktrees", ".codex/worktrees"),
        (".cache/puppeteer/chrome/a", "Puppeteer browsers", ".cache/puppeteer"),
        ("Library/Caches/Cypress/15.0.0/Cypress.app/a", "Cypress versions", "Library/Caches/Cypress"),
        (".local/share/uv/python/a", "uv data", ".local/share/uv"),
        ("Library/Developer/Xcode/UserData/Previews/Simulator Devices/A/a", "Xcode previews data",
         "Library/Developer/Xcode/UserData/Previews/Simulator Devices"),
        ("Library/Caches/JetBrains/IntelliJIdea2026.3/index/a", "JetBrains cache", "Library/Caches/JetBrains"),
        ("Library/Android/sdk/ndk/29.0.1/a", "Android NDK versions", "Library/Android/sdk/ndk"),
        ("Library/Caches/bazel/_bazel_me/1/a", "Bazel cache", "Library/Caches/bazel"),
        ("Library/Application Support/com.apple.container/content/a", "Apple container data", "Library/Application Support/com.apple.container"),
        (".tart/vms/a/disk.img", "Tart virtual machines", ".tart"),
        ("Library/Application Support/Google/DriveFS/1/content_cache/a", "Google Drive cache", "Library/Application Support/Google/DriveFS"),
    ])
    func dataWithItsOwnToolIsOnlyListed(file: String, name: String, folder: String) async throws {
        try sandbox.file(file, bytes: 200_000)
        let found = await search()
        #expect(found.map(\.title) == [name])
        #expect(found.map(\.path) == [sandbox.home.path + "/" + folder])
        let caches = CacheFinder(
            home: sandbox.home.path, applications: sandbox.apps.path, temporaryCaches: sandbox.root.appending(path: "C"),
            canReadContainers: true, runningPrograms: { [] })
        #expect(await caches.search().entries.isEmpty)
    }

    @Test func listsTheSystemsOfSimulators() async throws {
        let assets = "../System/Library/AssetsV2/com_apple_MobileAsset_"
        try sandbox.file(assets + "iOSSimulatorRuntime/1.asset/AssetData/Restore/a.dmg", bytes: 600_000)
        try sandbox.file(assets + "watchOSSimulatorRuntime/1.asset/AssetData/Restore/a.dmg", bytes: 400_000)
        try sandbox.file(assets + "Font8/1.asset/a.ttc", bytes: 900_000)
        try sandbox.file("../Library/Developer/CoreSimulator/Images/a.dmg", bytes: 200_000)
        // Rebuilt by the simulator, and left alone on purpose.
        try sandbox.file("../Library/Developer/CoreSimulator/Caches/dyld/a", bytes: 900_000)
        let found = await search()
        #expect(found.map(\.title) == ["Simulator runtimes", "Simulator runtimes", "Simulator runtimes"])
        #expect(found.map { ($0.path as NSString).lastPathComponent } == [
            "com_apple_MobileAsset_iOSSimulatorRuntime", "com_apple_MobileAsset_watchOSSimulatorRuntime", "Images",
        ])
    }

    @Test func listsEachVersionOfAndroidStudio() async throws {
        let google = "Library/Caches/Google/"
        try sandbox.file(google + "AndroidStudio2026.1/index/a", bytes: 400_000)
        try sandbox.file(google + "AndroidStudioPreview2026.2/index/a", bytes: 200_000)
        try sandbox.file(google + "Chrome/Default/Cache/a", bytes: 900_000)
        let found = await search()
        #expect(found.map(\.title) == ["Android Studio cache", "Android Studio cache"])
        #expect(found.map(\.path) == ["AndroidStudio2026.1", "AndroidStudioPreview2026.2"].map { sandbox.home.path + "/" + google + $0 })
    }

    @Test func outlookNeedsFullDiskAccess() async throws {
        try sandbox.file("Library/Group Containers/UBF8T346G9.Office/Outlook/Outlook 15 Profiles/Main Profile/Data/a", bytes: 200_000)
        #expect(await search().map(\.name) == ["Outlook data"])
        #expect(await search(canReadProtected: false).isEmpty)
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

    @Test func listsTheChatsOfCursor() async throws {
        try sandbox.file("Library/Application Support/Cursor/User/globalStorage/state.vscdb", bytes: 200_000)
        try sandbox.file("Library/Application Support/Cursor/User/settings.json", bytes: 900_000)
        let found = await search()
        #expect(found.map(\.title) == ["Cursor chats"])
        #expect(try #require(found.first).size < 400_000)
    }

    @Test func listsMediaAndTheSoundsOfAllUsers() async throws {
        try sandbox.file("Library/Application Support/Spotify/PersistentCache/Storage/a", bytes: 600_000)
        try sandbox.file("Library/Group Containers/243LU875E5.groups.com.apple.podcasts/Library/Cache/a.mp3", bytes: 400_000)
        try sandbox.file("../Library/Application Support/Logic/a.caf", bytes: 800_000)
        #expect(await search().map(\.name) == ["Logic sounds", "Spotify data", "Podcasts downloads"])
        #expect(await search(canReadProtected: false).map(\.name) == ["Logic sounds", "Spotify data"])
    }

    @Test func countsOnlyTheRenderedPartsOfAVideoLibrary() async throws {
        try sandbox.file("Movies/My Library.imovielibrary/Trip/Render Files/a", bytes: 150_000)
        try sandbox.file("Movies/My Library.imovielibrary/Party/Render Files/High Quality Media/a", bytes: 150_000)
        try sandbox.file("Movies/My Library.imovielibrary/Trip/Original Media/clip.mov", bytes: 900_000)
        try sandbox.file("Movies/Work.fcpbundle/Event/Render Files/a", bytes: 200_000)
        try sandbox.file("Movies/Small.fcpbundle/Event/Original Media/clip.mov", bytes: 900_000)
        try sandbox.file("Movies/Render Files/a", bytes: 900_000)
        let found = await search()
        #expect(found.map(\.name) == ["iMovie render files", "Final Cut render files"])
        #expect(found.first?.path == sandbox.home.path + "/Movies/My Library.imovielibrary")
        #expect(try #require(found.first).size < 400_000)
    }

    @Test func keepsTheNameInEnglish() {
        for name in ["Trash", "Steam games", "UTM virtual machines", "macOS updates cache", "Adobe media cache", "Go modules", "iMovie render files",
                     "Simulator runtimes", "Codex worktrees"] {
            #expect(ManagedItem(name: name, size: 0, path: "/a").title == name)
        }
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
