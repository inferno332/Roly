// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// The user's own list of what Mole must leave alone. Roly's search keeps to it as well.
struct MoleWhitelist: Sendable {
    private let patterns: [[String]]

    init(home: String) {
        let file = URL(filePath: home).appending(path: ".config/mole/whitelist")
        self.init(text: (try? String(contentsOf: file, encoding: .utf8)) ?? "", home: home)
    }

    init(text: String, home: String) {
        patterns = text.split(whereSeparator: \.isNewline).compactMap { line in
            var line = line.trimmingCharacters(in: .whitespaces)
            for start in ["~", "$HOME", "${HOME}"] where line == start || line.hasPrefix(start + "/") {
                line = home + line.dropFirst(start.count)
                break
            }
            return line.hasPrefix("/") ? Self.parts(line) : nil
        }
    }

    /// True for a listed path, for anything inside it, and for a folder around it. Case does not matter.
    func covers(_ path: String) -> Bool {
        let parts = Self.parts(path)
        return patterns.contains { pattern in
            // As in Mole, a name such as `site [old]` counts as it is written, too.
            zip(pattern, parts).allSatisfy { $0 == $1 || fnmatch($0, $1, FNM_CASEFOLD) == 0 }
        }
    }

    /// The disk can hold an accent in another form than the list.
    private static func parts(_ path: String) -> [String] {
        // By bytes, as in `pathAndFolders`.
        path.precomposedStringWithCanonicalMapping.lowercased().utf8.split(separator: UInt8(ascii: "/")).map { String(Substring($0)) }
    }
}
