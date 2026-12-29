// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct MoleCLITests {
    /// The stand-in lists the Trash and Bun's packages the way Mole does, unless Roly spares it that work.
    @Test func theCacheSearchLeavesOutTheTrashAndBunsPackages() async throws {
        let sandbox = try Sandbox()
        let list = try sandbox.file(".config/mole/clean-list.txt")
        let bun = try sandbox.file(".bun/bin/roly-test-bun")
        let mo = sandbox.root.appending(path: "mo")
        try """
        #!/bin/sh
        [ "$*" = "clean --dry-run" ] || exit 2
        {
            echo "=== User essentials ==="
            echo "/u/Library/Caches/a  # 5MB"
            [ "$MOLE_SKIP_TRASH_CLEANUP" = 1 ] || echo "/u/.Trash/old  # 9MB"
            command -v roly-test-bun > /dev/null || echo "/u/.bun/install/cache/a.npm  # 1MB"
        } > '\(list.path)'
        """.write(to: mo, atomically: true, encoding: .utf8)
        for program in [mo, bun] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }

        let preview = try await MoleCLI(executable: mo, home: sandbox.home).cleanPreview()

        #expect(preview.entries.map(\.path) == ["/u/Library/Caches/a"])
    }
}
