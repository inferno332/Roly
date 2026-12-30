// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

extension CleanCategory {
    var title: String {
        switch self {
        case .appCache: String(localized: "App caches and logs")
        case .browser: String(localized: "Browsers")
        case .developer: String(localized: "Developer tools")
        case .project: String(localized: "Project build folders")
        case .installer: String(localized: "Installer files")
        case .duplicate: String(localized: "Duplicate files")
        case .largeFile: String(localized: "Large files not used for 3 months")
        case .download: String(localized: "Downloads not used for 3 months")
        case .downloadRemains: String(localized: "Unfinished and unpacked downloads")
        case .screenshot: String(localized: "Screenshots not used for 3 months")
        case .orphan: String(localized: "Data from removed apps")
        case .aiSession: String(localized: "Old AI sessions")
        case .system: String(localized: "System files")
        case .other: String(localized: "Other")
        }
    }

    var note: String {
        switch self {
        case .appCache: String(localized: "Apps create these again when needed.")
        case .browser: String(localized: "Websites may load more slowly the first time.")
        case .developer: String(localized: "Tools download packages again when you use them.")
        case .project: String(localized: "node_modules, dist, .venv… Reinstall or rebuild the project before running it.")
        case .installer: String(localized: ".dmg and .pkg files in Downloads and Desktop that you have not used for 2 weeks.")
        case .duplicate: String(localized: "Same content, over 20 MB. The oldest copy is kept and not listed. Copies made in Finder may share space, so removing them can free less.")
        case .largeFile: String(localized: "Your own videos, archives, images and AI models over 200 MB. They cannot be created again.")
        case .download: String(localized: "Files over 5 MB in your Downloads folder. It may not be possible to download them again.")
        case .downloadRemains: String(localized: "Downloads that stopped more than a week ago, and .zip files over 1 MB with all their files beside them.")
        case .screenshot: String(localized: "Pictures and recordings of your screen on the Desktop, in Downloads and where macOS saves them.")
        case .orphan: String(localized: "From apps that are no longer on this Mac. Review before selecting.")
        case .aiSession: String(localized: "Chat history. You will not be able to reopen these sessions.")
        case .system: String(localized: "Downloaded updates for macOS parts and connected devices. Check the path before selecting.")
        case .other: String(localized: "Check the path before selecting.")
        }
    }

    var color: Color {
        switch self {
        case .appCache, .duplicate: .softTeal
        case .browser, .largeFile: .softBlue
        case .developer, .orphan: .softViolet
        case .project, .aiSession, .screenshot: .softGreen
        case .installer, .download, .downloadRemains: .softRose
        case .system, .other: .secondary
        }
    }

    var symbol: String {
        switch self {
        case .appCache: "square.stack.3d.up"
        case .browser: "globe"
        case .developer: "hammer"
        case .project: "folder.badge.gearshape"
        case .installer: "shippingbox"
        case .duplicate: "doc.on.doc"
        case .largeFile: "doc.zipper"
        case .download: "arrow.down.circle"
        case .downloadRemains: "archivebox"
        case .screenshot: "camera.viewfinder"
        case .orphan: "shippingbox.and.arrow.backward"
        case .aiSession: "bubble.left.and.text.bubble.right"
        case .system: "gearshape.2"
        case .other: "questionmark.folder"
        }
    }
}
