// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct SystemUpdateTests {
    private func pending(_ updates: [[String: Any]], system: String = "27.0.0", build: String? = "26A5388g") throws -> [String] {
        let sandbox = try Sandbox(), file = try sandbox.file("updates.plist")
        try PropertyListSerialization.data(fromPropertyList: ["RecommendedUpdates": updates], format: .binary, options: 0).write(to: file)
        return SystemUpdate.pending(in: file, system: system, build: build).map(\.name)
    }

    private func macOS(_ version: String, build: String) -> [String: Any] {
        ["Display Name": "macOS \(version)", "Display Version": version, "Identifier": "MSU_UPDATE_\(build)_full_\(version)_minor", "MobileSoftwareUpdate": true]
    }

    @Test func listsWhatMacOSFound() throws {
        let tools = ["Display Name": "Command Line Tools for Xcode 27.3", "Display Version": "27.3", "Identifier": "Command Line Tools for Xcode 27.3"]
        #expect(try pending([tools, macOS("27.3.1", build: "26C91"), tools]) == ["Command Line Tools for Xcode 27.3", "macOS 27.3.1"])
        #expect(try pending([["Display Name": "No identifier"], ["Identifier": "No name"], ["Identifier": "x", "Display Name": "Printer"]]) == ["Printer"])
    }

    @Test func leavesOutAMacOSThatRunsAlready() throws {
        // Installed since macOS wrote the list.
        #expect(try pending([macOS("27.3.1", build: "26C91")], system: "27.3.1", build: "26C91").isEmpty)
        #expect(try pending([macOS("27.3.1", build: "26C91")], system: "27.4.0", build: "26D50").isEmpty)
        // From a beta to the release with the same number.
        #expect(try pending([macOS("27.0", build: "26A5428")]) == ["macOS 27.0"])
    }

    @Test func anUnreadableListIsEmpty() throws {
        let sandbox = try Sandbox()
        #expect(SystemUpdate.pending(in: try sandbox.file("bad.plist"), system: "27.0.0", build: nil).isEmpty)
        #expect(SystemUpdate.pending(in: sandbox.home.appending(path: "missing.plist"), system: "27.0.0", build: nil).isEmpty)
    }
}
