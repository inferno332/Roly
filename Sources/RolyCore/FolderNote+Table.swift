// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Only what Apple, the maker of the app or another solid public source says. Without one that says a folder may go, it is to be left alone.
/// Folders in `ManagedData` need an entry only when their name there does not say what they are.
/// The parts are short, as an older compiler needs too long for one long list.
extension FolderNote {
    static let table: [FolderNote] = [library, macOS, wholeMac, xcode, apps, languages, tools].flatMap { $0 }

    private static let lookInside: LocalizedStringResource = "Leave the folder itself alone, and look inside for what takes the space."
    private static let ownedByMacOS: LocalizedStringResource = "Leave it alone. macOS looks after it."
    private static let useCleanUp: LocalizedStringResource = "Clean Up finds what can go here and leaves the rest."

    private static let library: [FolderNote] = [
        .init("~/Library", is: "Settings and data of your apps and of macOS.", .leave(lookInside)),
        .init("/Library", is: "Settings and data that all users of this Mac share.", .leave(lookInside)),
        .init("~/Library/Application Support", "/Library/Application Support",
              is: "Data that apps need to work, in a folder for each app or maker.", .leave(lookInside)),
        .init("~/Library/Containers", is: "Many apps keep all their files here, each in a folder of its own. Your documents can be among them.",
              .leave(lookInside)),
        .init("~/Library/Group Containers", is: "Files that apps of the same maker share. Chats, notes and mail can be among them.",
              .leave(lookInside)),
        .init("~/Library/Daemon Containers", is: "Files of background programs, each in a folder of its own.", .leave(ownedByMacOS)),
        .init("~/Library/Caches", is: "Files that apps can make or download again.", .leave(useCleanUp)),
        .init("~/Library/Mobile Documents", is: "Your files in iCloud Drive, and what apps keep there.",
              .leave("What you delete here is also deleted on your other devices. To free space only on this Mac, choose Remove Download in Finder.")),
        .init("~/Library/CloudStorage", is: "Your files in Dropbox, Google Drive, OneDrive and other cloud services.",
              .leave("What you delete here is also deleted in the cloud. To free space only on this Mac, make files online-only in Finder.")),
    ]

    private static let macOS: [FolderNote] = [
        .init("~/Library/Application Support/FileProvider",
              is: "What macOS needs to sync iCloud Drive and other cloud storage. Files that are not uploaded yet can be in here.",
              .leave(ownedByMacOS)),
        .init("~/Library/Biome", is: "Records of what you do on this Mac, for the suggestions of Siri and macOS.", .leave(ownedByMacOS)),
        .init("~/Library/Metadata", "~/Library/Metadata/CoreSpotlight", is: "The Spotlight index of what is inside your apps, such as mail and notes.",
              .leave(ownedByMacOS)),
        .init("~/Library/Containers/com.apple.mediaanalysisd",
              is: "Working files of the part of macOS that finds text and objects in your pictures.", .leave(ownedByMacOS)),
        .init("~/Library/Application Support/com.apple.wallpaper", "/Library/Application Support/com.apple.idleassetsd",
              is: "Moving wallpapers and screen savers that macOS has downloaded.", .leave(ownedByMacOS)),
        .init("~/Library/Messages", "~/Library/Messages/Attachments", is: "Your chats in Messages, with their photos and files.",
              .managed("Messages attachments")),
        .init("~/Library/Mail", is: "Your mail in the Mail app, with its attachments.", .managed("Mail data")),
        .init("~/Library/Application Support/MobileSync", "~/Library/Application Support/MobileSync/Backup",
              is: "Backups of your iPhone and iPad. Without them you cannot restore a device from this Mac.", .managed("iOS backups")),
    ]

    /// Outside the home folder, where Roly moves nothing.
    private static let wholeMac: [FolderNote] = [
        .init("/System", is: "macOS itself, and what it has downloaded for its own use.", .leave(ownedByMacOS)),
        .init("/System/Library/AssetsV2", is: "Parts of macOS that it downloads when needed, such as languages, Siri voices and AI models.",
              .leave(ownedByMacOS)),
        .init("/private", "/private/var", "/private/var/db", is: "Working files of macOS, such as logs, databases and temporary files.",
              .leave(ownedByMacOS)),
        .init("/private/var/vm", is: "Memory that macOS keeps on the disk, for sleep and for when the memory is full.",
              .leave(ownedByMacOS)),
        .init("/private/var/db/diagnostics", "/private/var/db/uuidtext", is: "The log of macOS and your apps, for finding faults.",
              .leave("Leave it alone. macOS deletes old entries by itself.")),
        .init("/private/var/folders", "/private/tmp", is: "Temporary files and caches of macOS and your apps.",
              .leave("Leave it alone. Open apps can still need these files.")),
        .init("/Library/Updates", is: "Updates that macOS has downloaded or prepared.", .managed("macOS updates cache")),
        .init("/opt/homebrew", "/opt/homebrew/Cellar", "/usr/local/Cellar", is: "The apps and tools that you installed with Homebrew.",
              .leave("Uninstall what you do not use with “brew uninstall” in Terminal. “brew cleanup” deletes old versions.")),
    ]

    private static let xcode: [FolderNote] = [
        .init("~/Library/Developer", "/Library/Developer", is: "Data of Xcode and other developer tools.", .leave(lookInside)),
        .init("/Library/Developer/CommandLineTools", is: "Apple's tools for Terminal, such as git and Swift. Homebrew needs them too.",
              .leave("Leave it alone if you use Homebrew or write software.")),
        .init("/Library/Developer/CoreSimulator", is: "Systems for the simulators of Xcode, and files made from them.", .managed("Simulator runtimes")),
        .init("~/Library/Developer/CoreSimulator", "~/Library/Developer/CoreSimulator/Devices",
              is: "The simulators of Xcode, with the apps and data in them.", .managed("Simulator data")),
        .init("~/Library/Developer/Xcode", is: "Build files, settings and archived apps of Xcode. Archives and settings cannot be made again.",
              .leave(lookInside)),
        .init("~/Library/Developer/Xcode/DerivedData", is: "What Xcode builds from your projects.",
              .remove("Safe to remove while Xcode is closed. Xcode makes it again, so the next build takes longer.")),
        .init("~/Library/Developer/Xcode/iOS DeviceSupport", "~/Library/Developer/Xcode/watchOS DeviceSupport",
              "~/Library/Developer/Xcode/tvOS DeviceSupport", is: "System files that Xcode copied from your devices to test apps on them.",
              .remove("Safe to remove while Xcode is closed. Xcode copies them again when you connect a device.")),
    ]

    private static let apps: [FolderNote] = [
        .init("~/Library/Application Support/Google/Chrome", "~/Library/Application Support/Microsoft Edge",
              "~/Library/Application Support/BraveSoftware/Brave-Browser", "~/Library/Application Support/Firefox",
              is: "Your profile in the browser: bookmarks, history, saved passwords and extensions.",
              .leave("Leave the folder alone. Delete browsing data in the settings of the browser.")),
        .init("~/Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram", is: "Your chats in Telegram, with their photos and files.",
              .managed("Telegram data")),
        .init("~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared", is: "Your chats in WhatsApp, with their photos and files.",
              .managed("WhatsApp data")),
        .init("~/Library/Application Support/ZaloData", is: "Your chats in Zalo, with their photos and files.", .managed("Zalo files")),
        .init("~/Library/Group Containers/UBF8T346G9.Office", is: "Data that the apps of Microsoft Office share. The mail of Outlook is in here.",
              .managed("Outlook data")),
        .init("~/Library/Containers/com.docker.docker", "~/Library/Containers/com.docker.docker/Data",
              is: "The images, containers and volumes of Docker.", .managed("Docker Desktop data")),
        .init("~/Library/Group Containers/HUAQ24HBR6.dev.orbstack", is: "The containers and Linux machines of OrbStack.", .managed("OrbStack data")),
        .init("~/Library/Application Support/Code", is: "Settings and other data of Visual Studio Code.", .leave(useCleanUp)),
        .init("~/.vscode", "~/.cursor", is: "Settings of the code editor, and the extensions you added to it.", .managed("VS Code extensions")),
    ]

    private static let languages: [FolderNote] = [
        .init("~/.npm", is: "Packages that npm has downloaded for your projects.", .leave(useCleanUp)),
        .init("~/Library/pnpm", is: "Packages that pnpm shares between your projects, and tools you installed with it.", .managed("pnpm store")),
        .init("~/.gradle", is: "Downloads and settings of Gradle, which builds Android and Java apps.", .leave(useCleanUp)),
        .init("~/.cargo", is: "Downloads of Cargo for Rust projects, and tools you installed with it.", .leave(useCleanUp)),
        .init("~/go", is: "What Go has downloaded for your projects, and tools you installed with it. Your own code can be in here too.",
              .managed("Go modules")),
        .init("~/Library/Android", "~/Library/Android/sdk", "~/.android", is: "Tools, systems and emulators of Android Studio.",
              .managed("Android emulators")),
    ]

    private static let tools: [FolderNote] = [
        .init("~/.ollama", is: "The AI models of Ollama, and its settings.", .managed("Ollama models")),
        .init("~/.codex", "~/.claude", "~/.gemini", is: "Settings, chats and other work of an AI tool for developers.", .leave(lookInside)),
        .init("~/.cache", is: "Caches of tools for Terminal.", .leave(useCleanUp)),
        .init("~/.local", "~/.local/share", is: "Programs and data of tools for Terminal.", .leave(lookInside)),
    ]
}
