// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension String {
    /// Where a saved path leads by now. The home folder can get another name, and saved paths still have the old one.
    /// Stays as it is while there is a folder with the old name.
    func followingHome(_ home: String) -> String {
        let users = (home as NSString).deletingLastPathComponent
        guard isBelow(users), !isBelow(home), let name = String(decoding: utf8.dropFirst(users.utf8.count + 1), as: UTF8.self).pathParts.first
        else { return self }
        let old = users + "/" + name
        guard old != home, !FileStamp(path: old).exists else { return self }
        return home + String(decoding: utf8.dropFirst(old.utf8.count), as: UTF8.self)
    }
}

extension HistoryBatch {
    /// The same batch once the home folder has another name. The Trash is in there as well.
    public func followingHome(_ home: String = URL.homeDirectory.path) -> HistoryBatch {
        var batch = self
        batch.items = items.map { item in
            func now(_ url: URL) -> URL {
                let path = url.path.followingHome(home)
                return path == url.path ? url : URL(filePath: path)
            }
            return TrashedItem(original: now(item.original), trashed: now(item.trashed), size: item.size, identity: item.identity)
        }
        return batch
    }
}
