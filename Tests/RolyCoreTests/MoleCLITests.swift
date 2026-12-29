// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct MoleCLITests {
    /// The stand-in lists the Trash the way Mole does, unless it is told to leave it out.
    @Test func theCacheSearchLeavesOutTheTrash() async throws {
        let sandbox = try Sandbox()
        let list = try sandbox.file(".config/mole/clean-list.txt")
        let mo = sandbox.root.appending(path: "mo")
        try """
        #!/bin/sh
        [ "$*" = "clean --dry-run" ] || exit 2
        {
            echo "=== User essentials ==="
            echo "/u/Library/Caches/a  # 5MB"
            [ "$MOLE_SKIP_TRASH_CLEANUP" = 1 ] || echo "/u/.Trash/old  # 9MB"
        } > '\(list.path)'
        """.write(to: mo, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mo.path)

        let preview = try await MoleCLI(executable: mo, home: sandbox.home).cleanPreview()

        #expect(preview.entries.map(\.path) == ["/u/Library/Caches/a"])
    }
}
