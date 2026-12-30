// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension ManagedItem {
    /// The name in the user's language. A name that Mole made up and nothing here knows stays as it is.
    public var title: String {
        switch name {
        case "Trash": return String(localized: "Trash")
        case "macOS updates cache": return String(localized: "macOS updates cache")
        case "Messages attachments": return String(localized: "Messages attachments")
        case "Claude virtual machine": return String(localized: "Claude virtual machine")
        default: break
        }
        // The longer ending first where one ends in another.
        if let app = start(before: "virtual machines") { return String(localized: "\(app) virtual machines") }
        if let app = start(before: "render files") { return String(localized: "\(app) render files") }
        if let app = start(before: "media cache") { return String(localized: "\(app) media cache") }
        if let app = start(before: "local repository") { return String(localized: "\(app) local repository") }
        if let app = start(before: "system images") { return String(localized: "\(app) system images") }
        if let app = start(before: "data") { return String(localized: "\(app) data") }
        if let app = start(before: "cache") { return String(localized: "\(app) cache") }
        if let app = start(before: "files") { return String(localized: "\(app) files") }
        if let app = start(before: "models") { return String(localized: "\(app) models") }
        if let app = start(before: "extensions") { return String(localized: "\(app) extensions") }
        if let app = start(before: "downloads") { return String(localized: "\(app) downloads") }
        if let app = start(before: "chats") { return String(localized: "\(app) chats") }
        if let app = start(before: "sounds") { return String(localized: "\(app) sounds") }
        if let app = start(before: "packages") { return String(localized: "\(app) packages") }
        if let app = start(before: "versions") { return String(localized: "\(app) versions") }
        if let app = start(before: "games") { return String(localized: "\(app) games") }
        if let app = start(before: "backups") { return String(localized: "\(app) backups") }
        if let app = start(before: "archives") { return String(localized: "\(app) archives") }
        if let app = start(before: "browsers") { return String(localized: "\(app) browsers") }
        if let app = start(before: "emulators") { return String(localized: "\(app) emulators") }
        if let app = start(before: "toolchains") { return String(localized: "\(app) toolchains") }
        if let app = start(before: "runtimes") { return String(localized: "\(app) runtimes") }
        if let app = start(before: "worktrees") { return String(localized: "\(app) worktrees") }
        return name
    }

    private func start(before ending: String) -> String? {
        name.hasSuffix(" " + ending) ? String(name.dropLast(ending.count + 1)) : nil
    }
}
