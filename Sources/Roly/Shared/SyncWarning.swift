// SPDX-License-Identifier: GPL-3.0-or-later
import RolyCore

extension CleanItem {
    static func syncWarning(_ count: Int) -> String {
        String(localized: "\(count) items are in iCloud and will also be removed from your other devices.")
    }
}
