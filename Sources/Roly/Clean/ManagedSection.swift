// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import RolyCore

/// Large data that only its own app should clean up. Nothing here can be selected.
struct ManagedSection: View {
    let items: [ManagedItem]
    let isSearching: Bool
    @State private var isExpanded = false

    var body: some View {
        let isOpen = isExpanded || isSearching
        CleanGroupHeader(title: String(localized: "Managed by other apps"),
                         note: String(localized: "Large data that is safer to clean up where it was made. Shown for information and not counted above."),
                         symbol: "externaldrive.badge.person.crop", color: .softBlue, size: items.reduce(0) { $0 + $1.size },
                         count: String(localized: "\(items.count) items"), isOpen: isOpen) {
            isExpanded.toggle()
        } selector: {} accessory: {
            CleanBadge(title: "Information only", symbol: "info.circle")
        }
        if isOpen {
            ForEach(items) { ManagedRow(item: $0).padding(.leading, 52) }
        }
    }
}

private struct ManagedRow: View {
    let item: ManagedItem
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Surface.ink(scheme)
        let muted = Surface.muted(scheme)

        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text((item.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.advice)
                    .font(.caption)
                    .foregroundStyle(muted)
            }
            Spacer()
            Text(bytes(item.size))
                .monospacedDigit()
                .foregroundStyle(ink)
            Button("Show in Finder", systemImage: "folder", action: showInFinder)
                .labelStyle(.iconOnly)
                .ledgerGhostButton(compact: true)
                .help("Show in Finder")
                .accessibilityLabel(Text(verbatim: item.title), action: "Show in Finder")
        }
        .help(item.path)
        .contextMenu { Button("Show in Finder", action: showInFinder) }
    }

    private func showInFinder() {
        let url = URL(filePath: item.path)
        // The folder is hidden, so it is opened rather than shown among others.
        if item.isTrash { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

private extension ManagedItem {
    var isTrash: Bool { name == "Trash" }

    /// Where to free this space. The names come from `ManagedData` and Mole.
    var advice: String {
        func has(_ words: String...) -> Bool { words.contains(where: name.localizedCaseInsensitiveContains) }
        return if isTrash {
            String(localized: "Look through it, then empty it in Finder. After that, Roly cannot put items back.")
        } else if has("Mail") {
            String(localized: "Delete messages and attachments in Mail.")
        } else if has("iOS backups") {
            String(localized: "Connect the device, then choose Manage Backups in Finder.")
        } else if has("Simulator runtimes") {
            String(localized: "Delete versions you no longer test with in Xcode, under Settings > Components.")
        } else if has("Simulator") {
            String(localized: "Delete simulators in Xcode, under Window > Devices and Simulators.")
        } else if has("Xcode previews") {
            String(localized: "Delete them with “xcrun simctl --set previews delete all” in Terminal. Xcode makes new ones for the next preview.")
        } else if has("Xcode") {
            String(localized: "Manage it in Xcode, in the Organizer or under Settings > Locations.")
        } else if has("Google Chrome models") {
            String(localized: "Turn off “On-device AI” in Chrome, under Settings > AI Innovations. Chrome then deletes them.")
        } else if has("LM Studio", "Hugging Face", "model", "GPT4All", "Jan data", "ComfyUI") {
            String(localized: "Delete models in the app or tool that downloaded them.")
        } else if has("Docker", "OrbStack", "Lima", "virtual machines", "Vagrant", "Podman", "Rancher", "Apple container", "minikube") {
            String(localized: "Delete images, volumes and machines you do not need in the app that runs them.")
        } else if has("JetBrains", "Android Studio cache") {
            String(localized: "Choose File > Invalidate Caches in the editor. For versions you no longer use, choose Help > Delete Leftover IDE Directories.")
        } else if has("Android") {
            String(localized: "Manage it in Android Studio, with the Device Manager and the SDK Manager.")
        } else if has("Codex worktrees") {
            String(localized: "Codex deletes old ones itself. Set how many it keeps in its settings. They can hold changes that are saved nowhere else.")
        } else if has("Google Drive") {
            String(localized: "Make files online-only in Google Drive. Do not delete the folder: it can hold files that are not uploaded yet.")
        } else if has("Outlook") {
            String(localized: "Delete old mail, or accounts you no longer use, in Outlook.")
        } else if has("Steam") {
            String(localized: "Uninstall games you no longer play in Steam.")
        } else if has("extensions") {
            String(localized: "Uninstall extensions you do not use in the editor.")
        } else if has("Cursor chats") {
            String(localized: "Delete chats you do not need in Cursor. It may keep the space for new ones.")
        } else if has("Playwright") {
            String(localized: "Remove all of them with “npx playwright uninstall --all” in Terminal.")
        } else if has("Puppeteer") {
            String(localized: "Remove all of them with “npx puppeteer browsers clear” in Terminal.")
        } else if has("Cypress") {
            String(localized: "Remove all but the version in use with “npx cypress cache prune” in Terminal.")
        } else if has("Bazel") {
            String(localized: "Run “bazel clean --expunge” in each project you no longer build.")
        } else if has("Messages") {
            String(localized: "Review large attachments in System Settings, under General > Storage > Messages.")
        } else if has("Zalo", "Telegram", "WhatsApp") {
            String(localized: "Delete chats and files in the storage settings of the app.")
        } else if has("Spotify") {
            String(localized: "Clear the cache in Spotify, under Settings > Storage.")
        } else if has("Adobe") {
            String(localized: "Delete it in Premiere Pro, under Settings > Media Cache.")
        } else if has("iMovie") {
            String(localized: "Delete them in iMovie, under Settings > Render Files. iMovie makes them again when needed.")
        } else if has("Final Cut") {
            String(localized: "Select the library in Final Cut Pro, then choose File > Delete Generated Library Files.")
        } else if has("DaVinci") {
            String(localized: "Delete it in DaVinci Resolve, under Playback > Delete Render Cache.")
        } else if has("CapCut") {
            String(localized: "Clear the cache in the settings of the app.")
        } else if has("GarageBand", "Logic", "Apple Loops") {
            String(localized: "Review them in System Settings, under General > Storage > Music Creation.")
        } else if has("downloads") {
            String(localized: "Remove downloads you have finished in the app.")
        } else if has("toolchains", " versions") {
            String(localized: "Uninstall versions you do not use with the tool that installed them.")
        } else if has("uv data") {
            String(localized: "Uninstall what you no longer use with “uv tool uninstall” and “uv python uninstall” in Terminal.")
        } else if has("pipx") {
            String(localized: "Uninstall tools you no longer use with “pipx uninstall” in Terminal.")
        } else if has("macOS updates") {
            String(localized: "macOS uses these for updates and clears them itself.")
        } else if has("pnpm", "Maven", "Ivy", "NuGet", "Deno", "conda", "Miniforge", "Gradle", "Go modules", "Dart") {
            String(localized: "Use the cleanup command of the package manager.")
        } else {
            String(localized: "Manage it in the app or tool that made it.")
        }
    }
}
