// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RolyCore

extension AppOrder {
    var title: String {
        switch self {
        case .name: String(localized: "Name")
        case .size: String(localized: "Size")
        case .lastUsed: String(localized: "Last Used")
        case .installed: String(localized: "Date Installed")
        }
    }
}

extension AppFilter {
    var title: String {
        switch self {
        case .all: String(localized: "All Apps")
        case .unused: String(localized: "Not Used in 6 Months")
        case .openNow: String(localized: "Open Now")
        case .homebrew: String(localized: "Homebrew")
        case .appStore: String(localized: "App Store")
        case .otherDisks: String(localized: "Other Disks")
        case .elsewhere: String(localized: "Outside Applications")
        }
    }
}
