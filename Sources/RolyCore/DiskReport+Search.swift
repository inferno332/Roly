// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension DiskReport {
    /// The items of a list that have the text in their name, or in a folder between the scanned one and them.
    public func matching(_ query: String, in list: [Entry]) -> [Entry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        if query.isEmpty { return list }
        // Without this, the name of the scanned folder itself would match everything.
        let above = path == "/" ? 1 : path.utf8.count + 1
        return list.filter { String(decoding: $0.path.utf8.dropFirst(above), as: UTF8.self).localizedStandardContains(query) }
    }
}
