// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyArt
import RolyCore

extension CleanScope {
    var title: String {
        switch self {
        case .caches: String(localized: "System & App Caches")
        case .builds: String(localized: "Build & Dev Folders")
        case .leftovers: String(localized: "Removed App Leftovers")
        case .files: String(localized: "Duplicates & Large Files")
        case .installers: String(localized: "Installers & Old Sessions")
        }
    }

    /// For the label on the object in the scene.
    var shortTitle: String {
        switch self {
        case .caches: String(localized: "Caches")
        case .builds: String(localized: "Dev folders")
        case .leftovers: String(localized: "Leftovers")
        case .files: String(localized: "Large files")
        case .installers: String(localized: "Installers & AI")
        }
    }

    var note: String {
        switch self {
        case .caches: String(localized: "Temporary files of browsers and other apps, which make them again when needed.")
        case .builds: String(localized: "Files that coding tools such as Xcode and npm can make or download again.")
        case .leftovers: String(localized: "Support folders and preferences left behind by deleted apps.")
        case .files: String(localized: "Exact copies, leftover downloads, and big files and screenshots you have not opened in 3 months.")
        case .installers: String(localized: "Installer files, and old conversations with AI coding tools.")
        }
    }

    var tag: String {
        switch self {
        case .caches, .builds: String(localized: "Rebuilt automatically")
        case .leftovers, .files, .installers: String(localized: "Review first")
        }
    }

    /// The object that stands for it in the scene.
    var spot: CottonPackingStage.Spot {
        switch self {
        case .caches: .upperScroll
        case .builds: .gear
        case .leftovers: .lint
        case .files: .cards
        case .installers: .lowerScroll
        }
    }

    init?(_ spot: CottonPackingStage.Spot) {
        guard let scope = Self.allCases.first(where: { $0.spot == spot }) else { return nil }
        self = scope
    }
}
