// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SQLite3

/// Reads a list in which macOS keeps what apps may use.
enum PrivacyDatabase {
    struct Grant: Hashable, Sendable {
        let permission: Permission
        /// The bundle ID of an app, or the path of a program that has none.
        let client: String
    }

    /// Nil when the file is missing, closed to Roly, or laid out in another way.
    /// As an immutable file, so SQLite takes no lock and writes nothing, not even beside it.
    static func grants(in file: URL) -> Set<Grant>? {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(file.absoluteString + "?immutable=1", &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        // 0 is off, 1 not decided. From 2 on it is allowed, at times only in part, such as chosen photos.
        let question = "SELECT service, client FROM access WHERE auth_value >= 2"
        var rows: OpaquePointer?
        defer { sqlite3_finalize(rows) }
        guard sqlite3_prepare_v2(database, question, -1, &rows, nil) == SQLITE_OK else { return nil }
        var grants: Set<Grant> = []
        while true {
            switch sqlite3_step(rows) {
            case SQLITE_ROW:
                guard let service = sqlite3_column_text(rows, 0), let client = sqlite3_column_text(rows, 1),
                      let permission = Permission(service: String(cString: service)) else { continue }
                grants.insert(Grant(permission: permission, client: String(cString: client)))
            case SQLITE_DONE: return grants
            // macOS wrote to it in the meantime. Half a list would look like a whole one.
            default: return nil
            }
        }
    }
}
