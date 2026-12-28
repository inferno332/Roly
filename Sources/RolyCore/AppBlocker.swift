// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Why moving an app to the Trash is likely to fail, found before the user tries.
/// Why the Trash would refuse an app. Moving a folder needs write access to the folder it lies in
/// and to the folder itself, and App Store apps belong to root.
public enum AppBlocker: Equatable, Sendable {
    case rootOwned, locked, notWritable

    public static func check(_ app: URL) -> AppBlocker? {
        var info = stat()
        guard lstat(app.path, &info) == 0 else { return nil }
        if info.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0 { return .locked }
        // A link is moved as a link, so what it points to does not matter.
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        let canMove = access(app.deletingLastPathComponent().path, W_OK) == 0 && (!isFolder || access(app.path, W_OK) == 0)
        guard !canMove else { return nil }
        return info.st_uid == 0 ? .rootOwned : .notWritable
    }
}
