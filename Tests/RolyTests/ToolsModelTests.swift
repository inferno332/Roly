// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct ToolsModelTests {
    /// A network drive that does not answer holds up the question for the mounted volumes.
    @Test func aSlowDriveDoesNotHoldUpTheWindow() async {
        let drive = MountedVolume(url: URL(filePath: "/Volumes/RolyTests"), name: "Backup", free: 0, total: 1, isEjectable: true, isRemovable: true)
        let tools = ToolsModel {
            #expect(!Thread.isMainThread)
            Thread.sleep(forTimeInterval: 0.2)
            return [drive]
        }
        tools.refresh()
        #expect(tools.drives.isEmpty)
        await wait { !tools.drives.isEmpty }
        #expect(tools.drives.map(\.name) == ["Backup"])
    }
}
