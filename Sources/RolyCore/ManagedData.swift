// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Large data that belongs to an app or tool with its own way to clean it up. Only measured, never offered for removal.
/// The names and folders follow `lib/clean/user.sh` in Mole (GPL-3.0-or-later), so both searches name an item the same.
public struct ManagedData: Sendable {
    private let home: String
    private let canReadProtected: Bool
    private let minimum: Int64

    /// Without Full Disk Access macOS asks before an app looks into mail, backups and containers, so they are left out.
    public init() {
        self.init(home: URL.homeDirectory.path, canReadProtected: FullDiskAccess().status() == .granted)
    }

    init(home: String, canReadProtected: Bool, minimum: Int64 = 1 << 30) {
        (self.home, self.canReadProtected, self.minimum) = (home, canReadProtected, minimum)
    }

    private static let open = [
        ("Xcode archives", "Library/Developer/Xcode/Archives"),
        ("Simulator data", "Library/Developer/CoreSimulator/Devices"),
        ("macOS updates cache", "Library/Updates"),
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
        ("Playwright browsers", "Library/Caches/ms-playwright"),
        ("Zalo files", "Library/Application Support/ZaloData/media"),
    ]
    private static let protected = [
        ("Mail data", "Library/Mail"),
        ("Mail downloads", "Library/Mail Downloads"),
        ("iOS backups", "Library/Application Support/MobileSync/Backup"),
        ("Docker Desktop data", "Library/Containers/com.docker.docker/Data"),
        ("OrbStack data", "Library/Group Containers/HUAQ24HBR6.dev.orbstack/data"),
        // Mole does not list these.
        ("UTM virtual machines", "Library/Containers/com.utmapp.UTM/Data/Documents"),
        ("Messages attachments", "Library/Messages/Attachments"),
        ("Telegram data", "Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram"),
        ("WhatsApp data", "Library/Group Containers/group.net.whatsapp.WhatsApp.shared"),
    ]

    /// The largest first.
    public func search() async -> [ManagedItem] {
        let places = Self.open + (canReadProtected ? Self.protected : [])
        let names = Dictionary(uniqueKeysWithValues: places.map { (home + "/" + $1, $0) })
        // `fts` does not follow a link, so a folder that was moved elsewhere measures as nothing.
        let found = names.keys.filter { FileStamp(path: $0).exists }
        var items: [ManagedItem] = []
        await FileSize.measure(found.map { URL(filePath: $0) }) { url, size in
            guard size >= minimum, let name = names[url.path] else { return }
            items.append(.init(name: name, size: size, path: url.path))
        }
        return items.sorted { ($0.size, $1.path) > ($1.size, $0.path) }
    }
}
