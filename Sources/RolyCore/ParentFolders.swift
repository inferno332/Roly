// SPDX-License-Identifier: GPL-3.0-or-later

extension String {
    /// The path itself, then every folder around it, the closest first. The root is left out.
    /// Pages ask this for every listed file while they redraw, so it avoids the slower `NSString` calls.
    var pathAndFolders: [String] {
        var all = [self], folder = self[...]
        // By bytes: a name can start with a mark, such as U+FE0F, which Swift joins with the slash to one character.
        while let slash = folder.utf8.lastIndex(of: UInt8(ascii: "/")), slash > folder.startIndex {
            folder = folder[..<slash]
            all.append(String(folder))
        }
        return all
    }
}
