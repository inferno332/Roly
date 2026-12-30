// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Large data that belongs to an app or tool with its own way to clean it up. Only measured, never offered for removal.
/// The names and folders follow `lib/clean/user.sh` in Mole (GPL-3.0-or-later), so both searches name an item the same.
public struct ManagedData: Sendable {
    private let home: String
    /// In front of the folders that belong to no user. Empty except in tests.
    private let root: String
    private let canReadProtected: Bool
    private let minimum: Int64

    /// Without Full Disk Access macOS asks before an app looks into mail, backups and containers, so they are left out.
    public init() {
        self.init(home: URL.homeDirectory.path, canReadProtected: FullDiskAccess().status() == .granted)
    }

    init(home: String, root: String = "", canReadProtected: Bool, minimum: Int64 = 1 << 30) {
        (self.home, self.root, self.canReadProtected, self.minimum) = (home, root, canReadProtected, minimum)
    }

    private static let open = [
        ("Xcode archives", "Library/Developer/Xcode/Archives"),
        ("Simulator data", "Library/Developer/CoreSimulator/Devices"),
        ("OrbStack data", "OrbStack"),
        ("Lima data", ".lima"),
        ("Colima VM data", ".colima/_lima"),
        ("Android emulators", ".android/avd"),
        ("Android system images", "Library/Android/sdk/system-images"),
        ("LM Studio models", ".lmstudio/models"),
        ("Hugging Face cache", ".cache/huggingface"),
        ("pnpm store", "Library/pnpm/store"),
        ("Maven local repository", ".m2/repository"),
        ("Ivy local repository", ".ivy2/cache"),
        ("NuGet packages", ".nuget/packages"),
        ("Deno module cache", "Library/Caches/deno"),
        ("Conda packages", ".conda/pkgs"),
        ("Anaconda packages", "anaconda3/pkgs"),
        ("FVM Flutter SDKs", "fvm/versions"),
        // Mole does not list these.
        ("Ollama models", ".ollama/models"),
        ("Steam games", "Library/Application Support/Steam/steamapps"),
        ("Parallels virtual machines", "Parallels"),
        ("VMware virtual machines", "Virtual Machines.localized"),
        ("VirtualBox virtual machines", "VirtualBox VMs"),
        ("Vagrant boxes", ".vagrant.d/boxes"),
        ("Podman machines", ".local/share/containers/podman/machine"),
        ("Claude virtual machine", "Library/Application Support/Claude/vm_bundles"),
        ("VS Code extensions", ".vscode/extensions"),
        ("Cursor extensions", ".cursor/extensions"),
        // One database with all chats, and a copy that Cursor makes of it.
        ("Cursor chats", "Library/Application Support/Cursor/User/globalStorage"),
        ("Playwright browsers", "Library/Caches/ms-playwright"),
        ("Zalo files", "Library/Application Support/ZaloData/media"),
        ("Spotify data", "Library/Application Support/Spotify/PersistentCache"),
        ("Spotify cache", "Library/Caches/com.spotify.client"),
        ("Adobe media cache", "Library/Application Support/Adobe/Common/Media Cache Files"),
        ("Apple TV downloads", "Movies/TV"),
        ("CapCut cache", "Movies/CapCut/User Data/Cache"),
        ("DaVinci Resolve cache", "Movies/CacheClip"),
        ("CrossOver bottles", "Library/Application Support/CrossOver/Bottles"),
        ("Go modules", "go/pkg/mod"),
        ("Rust toolchains", ".rustup/toolchains"),
        ("Node.js versions", ".nvm/versions/node"),
        // The folders below come from the documentation or source of each tool.
        ("Whisper models", ".cache/whisper"),
        ("PyTorch models", ".cache/torch"),
        // Newer versions share the Hugging Face cache.
        ("llama.cpp models", "Library/Caches/llama.cpp"),
        ("GPT4All data", "Library/Application Support/nomic.ai/GPT4All"),
        ("GPT4All models", ".cache/gpt4all"),
        ("Jan data", "Library/Application Support/Jan/data"),
        ("AnythingLLM models", "Library/Application Support/anythingllm-desktop/storage/models"),
        ("Docker models", ".docker/models"),
        ("ComfyUI data", "ComfyUI-Shared"),
        // Gemini Nano, which Chrome downloads for its own features and for web pages.
        ("Google Chrome models", "Library/Application Support/Google/Chrome/OptGuideOnDeviceModel"),
        ("Codex worktrees", ".codex/worktrees"),
        ("Puppeteer browsers", ".cache/puppeteer"),
        ("Cypress versions", "Library/Caches/Cypress"),
        ("uv data", ".local/share/uv"),
        ("pipx packages", "Library/Application Support/pipx"),
        ("pipx packages", ".local/pipx"),
        // Simulators that Xcode makes for previews only. Its window for simulators does not show them.
        ("Xcode previews data", "Library/Developer/Xcode/UserData/Previews/Simulator Devices"),
        ("Swift toolchains", "Library/Developer/Toolchains"),
        ("Android NDK versions", "Library/Android/sdk/ndk"),
        // Local History is in here too: old versions of the user's own files.
        ("JetBrains cache", "Library/Caches/JetBrains"),
        ("Dart packages", ".pub-cache"),
        ("Kotlin/Native data", ".konan"),
        ("Bazel cache", "Library/Caches/bazel"),
        ("Miniconda packages", "miniconda3/pkgs"),
        ("Miniforge packages", "miniforge3/pkgs"),
        ("mise versions", ".local/share/mise/installs"),
        ("asdf versions", ".asdf/installs"),
        ("SDKMAN versions", ".sdkman/candidates"),
        ("Python versions", ".pyenv/versions"),
        ("Ruby versions", ".rbenv/versions"),
        ("Rancher Desktop data", "Library/Application Support/rancher-desktop/lima"),
        ("Apple container data", "Library/Application Support/com.apple.container"),
        ("minikube data", ".minikube"),
        ("Tart virtual machines", ".tart"),
        ("Lume virtual machines", ".lume"),
        // Also holds files that are not uploaded yet.
        ("Google Drive cache", "Library/Application Support/Google/DriveFS"),
    ]
    /// Outside the home folder.
    private static let shared = [
        ("macOS updates cache", "/Library/Updates"),
        ("GarageBand sounds", "/Library/Application Support/GarageBand"),
        ("Logic sounds", "/Library/Application Support/Logic"),
        ("Apple Loops", "/Library/Audio/Apple Loops"),
        // Systems that were added by hand, and those of an old Xcode. For the others see `families`.
        ("Simulator runtimes", "/Library/Developer/CoreSimulator/Images"),
        ("Simulator runtimes", "/Library/Developer/CoreSimulator/Profiles/Runtimes"),
        // Bazel 8 and older.
        ("Bazel cache", "/private/var/tmp/_bazel_" + NSUserName()),
    ]

    /// Folders that carry a version or a platform in their name. Each is a row of its own.
    private static let families: [(name: String, folder: String, matches: @Sendable (String) -> Bool)] = [
        ("Android Studio cache", "~/Library/Caches/Google", { $0.hasPrefix("AndroidStudio") }),
        // The systems that Xcode downloads for simulators, one folder for each platform. iOS 26 takes 8 GB.
        ("Simulator runtimes", "/System/Library/AssetsV2", { $0.hasSuffix("SimulatorRuntime") }),
    ]
    private static let protected = [
        ("Mail data", "Library/Mail"),
        ("Mail downloads", "Library/Mail Downloads"),
        ("iOS backups", "Library/Application Support/MobileSync/Backup"),
        ("Docker Desktop data", "Library/Containers/com.docker.docker/Data"),
        ("OrbStack data", "Library/Group Containers/HUAQ24HBR6.dev.orbstack/data"),
        // Mole does not list these.
        ("Trash", ".Trash"),
        ("UTM virtual machines", "Library/Containers/com.utmapp.UTM/Data/Documents"),
        ("Messages attachments", "Library/Messages/Attachments"),
        ("Podcasts downloads", "Library/Group Containers/243LU875E5.groups.com.apple.podcasts"),
        ("Telegram data", "Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram"),
        ("WhatsApp data", "Library/Group Containers/group.net.whatsapp.WhatsApp.shared"),
        ("Outlook data", "Library/Group Containers/UBF8T346G9.Office/Outlook/Outlook 15 Profiles"),
    ]

    /// Not to be had again once it is gone: backups, chats, unsaved work and files on their way to the cloud.
    static let irreplaceable: Set = ["iOS backups", "Zalo files", "Google Drive cache", "Codex worktrees", "Cursor chats"]

    /// By folder, in the form of `FolderNote.places`.
    static let names: [String: String] = {
        var names = Dictionary(uniqueKeysWithValues: shared.map { ($1, $0) })
        for (name, folder) in open + protected { names["~/" + folder] = name }
        return names
    }()

    /// The name of the row for the folder at `place`, such as `~/.ollama/models`. Reads nothing. Video libraries have none here,
    /// as only the rendered parts in them are counted.
    static func name(at place: String) -> String? {
        if let name = names[place] { return name }
        let parent = (place as NSString).deletingLastPathComponent, folder = (place as NSString).lastPathComponent
        return families.first { $0.folder == parent && $0.matches(folder) }?.name
    }

    /// Video editors keep the parts they have rendered inside the library, for each project. They make them again when needed.
    private static let libraries = [("iMovie render files", "imovielibrary"), ("Final Cut render files", "fcpbundle")]
    private static let rendered = "Render Files"

    /// The folders with rendered parts, by the library they are in. Finder shows a library as one file.
    private func renderedParts() -> [(name: String, library: String, folders: [String])] {
        let movies = home + "/Movies"
        let files = FileManager.default
        return ((try? files.contentsOfDirectory(atPath: movies)) ?? []).compactMap { file in
            guard let kind = Self.libraries.first(where: { (file as NSString).pathExtension.lowercased() == $0.1 }) else { return nil }
            let library = movies + "/" + file
            let folders = ((try? files.contentsOfDirectory(atPath: library)) ?? []).map { "\(library)/\($0)/\(Self.rendered)" }
            return (kind.0, library, folders.filter { FileStamp(path: $0).exists })
        }
    }

    /// The largest first.
    public func search() async -> [ManagedItem] {
        let places = Self.open + (canReadProtected ? Self.protected : [])
        var names = Dictionary(uniqueKeysWithValues: places.map { (home + "/" + $1, $0) } + Self.shared.map { (root + $1, $0) })
        for family in Self.families {
            let parent = family.folder.hasPrefix("~") ? home + family.folder.dropFirst() : root + family.folder
            let inside = (try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []
            for folder in inside.filter(family.matches) { names[parent + "/" + folder] = family.name }
        }
        // `fts` does not follow a link, so a folder that was moved elsewhere measures as nothing.
        let found = names.keys.filter { FileStamp(path: $0).exists }
        // What Clean Up offers to remove is not counted here once more.
        var parts: [String: String] = [:]
        for folder in found {
            let old = folder.hasSuffix("/extensions") ? CacheFinder.replacedExtensions(in: folder) : []
            let rest = old.isEmpty ? [] : ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { !old.contains($0) }
            for path in old.isEmpty ? [folder] : rest.map({ folder + "/" + $0 }) { parts[path] = folder }
        }
        for found in renderedParts() {
            names[found.library] = found.name
            for folder in found.folders { parts[folder] = found.library }
        }
        var sizes: [String: Int64] = [:]
        await FileSize.measure(parts.keys.map { URL(filePath: $0) }) { url, size in
            if let folder = parts[url.path] { sizes[folder, default: 0] += size }
        }
        let items = sizes.compactMap { path, size in
            size >= minimum ? names[path].map { ManagedItem(name: $0, size: size, path: path) } : nil
        }
        return items.sorted { ($0.size, $1.path) > ($1.size, $0.path) }
    }
}
