// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct StartupTests {
    private func plist(_ sandbox: Sandbox, label: String, program: String, disabled: Bool? = nil) throws -> URL {
        let file = try sandbox.file("\(label).plist")
        var plist: [String: Any] = ["Label": label, "ProgramArguments": [program, "-x"]]
        plist["Disabled"] = disabled
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
        return file
    }

    @Test func readsStartupItems() throws {
        let sandbox = try Sandbox()
        let file = try plist(sandbox, label: "com.acme.agent", program: "/missing/tool")
        let overrides = StartupManager.parseDisabled("\t\t\"com.acme.agent\" => disabled\n\t\t\"b\" => enabled\n")
        #expect(overrides == ["com.acme.agent": true, "b": false])
        let item = try #require(StartupManager.read(file, scope: .user, overrides: overrides))
        #expect(!item.isEnabled)
        #expect(item.isProgramMissing)
        #expect(item.displayName == "com.acme.agent")
    }

    @Test func namesTheAppAnItemBelongsTo() async throws {
        let sandbox = try Sandbox()
        func write(_ label: String, _ more: [String: Any]) throws {
            let plist = ["Label": label, "Program": "/usr/bin/true"].merging(more) { $1 }
            let file = try sandbox.file("Agents/\(label).plist")
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
        }
        try write("one.other.helper", ["AssociatedBundleIdentifiers": ["com.acme.gone", "com.acme.app"]])
        try write("two.other.helper", ["AssociatedBundleIdentifiers": "com.acme.app"])
        try write("com.acme.app.system.helper", [:])
        try write("com.acme.apple", [:])
        try write("com.acme.app.inside", ["Program": "/Applications/Inside.app/Contents/MacOS/x"])
        let manager = StartupManager(folders: [(sandbox.home.appending(path: "Agents"), .user)], launchctl: { _ in Data() }) {
            $0 == "com.acme.app" ? URL(filePath: "/Applications/Acme.app") : nil
        }
        let names = Dictionary(uniqueKeysWithValues: await manager.items().map { ($0.label, $0.displayName) })
        #expect(names == ["one.other.helper": "Acme", "two.other.helper": "Acme", "com.acme.app.system.helper": "Acme",
                          "com.acme.apple": "com.acme.apple", "com.acme.app.inside": "Inside"])
    }

    @Test func anEnableRecordWinsOverTheFile() throws {
        let sandbox = try Sandbox()
        let file = try plist(sandbox, label: "com.acme.on", program: "/bin/ls", disabled: true)
        #expect(try #require(StartupManager.read(file, scope: .user, overrides: [:])).isEnabled == false)
        #expect(try #require(StartupManager.read(file, scope: .user, overrides: ["com.acme.on": false])).isEnabled)
        #expect(try #require(StartupManager.read(file, scope: .user, overrides: ["com.acme.on": true])).isEnabled == false)
    }

    @Test func aDriveThatIsNotConnectedIsNotMissingSoftware() throws {
        let sandbox = try Sandbox()
        let offline = try plist(sandbox, label: "com.acme.drive", program: "/Volumes/NoSuchDrive-\(UUID().uuidString)/tool")
        let item = try #require(StartupManager.read(offline, scope: .user, overrides: [:]))
        #expect(item.isOnDisconnectedDisk)
        #expect(!item.isProgramMissing)
        let gone = try plist(sandbox, label: "com.acme.gone", program: "/usr/local/nowhere/tool")
        let lost = try #require(StartupManager.read(gone, scope: .user, overrides: [:]))
        #expect(lost.isProgramMissing && !lost.isOnDisconnectedDisk)
    }

    @Test func aProgramThatCannotBeSeenIsNotMissing() throws {
        let sandbox = try Sandbox()
        let program = try sandbox.file("closed/tool")
        let folder = program.deletingLastPathComponent().path
        let file = try plist(sandbox, label: "com.acme.closed", program: program.path)
        chmod(folder, 0)
        defer { chmod(folder, 0o700) }
        let item = try #require(StartupManager.read(file, scope: .user, overrides: [:]))
        #expect(!item.isProgramMissing && !item.isRemovable)
    }

    @Test func aJobIsBrokenWithoutItsScript() throws {
        let sandbox = try Sandbox()
        let script = try sandbox.file("backup.sh").path, gone = script + ".gone"
        func read(_ arguments: [String]) throws -> StartupItem {
            let file = try sandbox.file("com.acme.job.plist")
            try PropertyListSerialization.data(
                fromPropertyList: ["Label": "com.acme.job", "ProgramArguments": arguments], format: .xml, options: 0).write(to: file)
            return try #require(StartupManager.read(file, scope: .user, overrides: [:]))
        }
        let broken = try read(["/bin/bash", gone])
        #expect(broken.isRemovable && broken.missingScript == gone && broken.program == "/bin/bash")
        #expect(try read(["/usr/bin/python3", gone, "-v"]).isRemovable)
        #expect(try !read(["/bin/bash", script]).isProgramMissing)
        // A command, an option and a path for another kind of program say nothing about a script.
        #expect(try !read(["/bin/bash", "-c", gone]).isProgramMissing)
        #expect(try !read(["/bin/bash", "backup.sh"]).isProgramMissing)
        #expect(try !read(["/usr/bin/open", gone]).isProgramMissing)
        // On a drive that is not connected.
        let away = try read(["/bin/sh", "/Volumes/NoSuchDrive-\(UUID().uuidString)/backup.sh"])
        #expect(away.isOnDisconnectedDisk && !away.isProgramMissing)
    }

    @Test(arguments: [("server.js", true), ("server", false)])
    func nodeAlsoFindsAScriptWithoutItsExtension(name: String, isMissing: Bool) {
        let script = "/nonexistent/\(name)"
        #expect(StartupManager.absentScript(program: "/opt/homebrew/bin/node", arguments: ["node", script]) == (isMissing ? script : nil))
    }

    @Test func readsWhatLaunchdSaysAboutAJob() {
        let running = StartupRuntime.parse("\n\tpid = 412\n\tlast exit code = 0\n")
        #expect(running.isRunning && running.failureCode == nil)
        // It crashed once and was started again: not an error.
        #expect(StartupRuntime.parse("\n\tpid = 9\n\tlast exit code = 78\n").failureCode == nil)
        #expect(StartupRuntime.parse("\n\tlast exit code = 78\n").failureCode == 78)
        #expect(StartupRuntime.parse("\n\tlast exit code = 0\n").failureCode == nil)
        #expect(StartupRuntime.parse("\n\tlast exit code = (never exited)\n").failureCode == nil)
        #expect(StartupRuntime.notLoaded.failureCode == nil)
    }

    @Test func securitySoftwareHasNoSwitch() {
        func item(_ label: String, _ scope: StartupItem.Scope = .shared) -> StartupItem {
            StartupItem(label: label, file: URL(filePath: "/a.plist"), program: "/x", scope: scope, isEnabled: true, isProgramMissing: false)
        }
        #expect(item("com.CrowdStrike.falcond").lock == .security)
        #expect(item("com.jamf.management.daemon").canToggle == false)
        #expect(item("com.acme.helper", .system).lock == .needsAdministrator)
        #expect(item("com.acme.helper").canToggle)
    }

    @Test func searchesNameLabelAndPath() {
        let item = StartupItem(label: "com.acme.helper", file: URL(filePath: "/a.plist"),
                               program: "/Applications/Acme Pro.app/Contents/MacOS/helper",
                               scope: .user, isEnabled: true, isProgramMissing: false)
        #expect(item.matches("acme"))
        #expect(item.matches("PRO helper"))
        #expect(!item.matches("zoom"))
    }
}
