// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct StartupGroupTests {
    private func item(_ label: String, program: String = "/usr/bin/true") -> StartupItem {
        StartupItem(label: label, file: URL(filePath: "/\(label).plist"), program: program, scope: .user, isEnabled: true, isProgramMissing: false)
    }

    @Test func groupsByAppThenByVendor() {
        let app = "/Applications/Acme.app/Contents/MacOS/"
        let groups = StartupGroup.group([
            item("com.acme.agent", program: app + "agent"), item("com.acme.helper", program: app + "helper"),
            item("com.google.keystone.agent"), item("com.google.GoogleUpdater.wake"), item("org.solo")])
        #expect(groups.map(\.name) == ["Acme", "Google", "org.solo"])
        #expect(groups.map(\.items.count) == [2, 2, 1])
    }

    @Test func groupsAHelperWithTheAppItBelongsTo() {
        let app = "/Applications/Acme.app/Contents/MacOS/"
        var helper = item("net.other.helper")
        helper.owner = URL(filePath: "/Applications/Acme.app")
        let groups = StartupGroup.group([item("com.acme.agent", program: app + "agent"), helper, item("net.other.tool")])
        #expect(groups.map(\.name) == ["Acme", "net.other.tool"])
        #expect(groups.map(\.items.count) == [2, 1])
    }

    @Test func locksAHelperOfSecuritySoftwareWhateverItsLabel() {
        var helper = item("ABCDE12345.agent")
        #expect(helper.canToggle)
        helper.ownerIDs = ["com.example.app", "com.crowdstrike.falcon.App"]
        #expect(helper.lock == .security && !helper.canToggle && !helper.isRemovable)
    }

    @Test func readsVendorFromTheLabel() {
        #expect(item("com.google.keystone").vendor == "Google")
        #expect(item("homebrew.mxcl.postgresql").vendor == nil)
        #expect(item("com.x").vendor == nil)
    }

    @Test func readsHowAJobStarts() {
        let atLoad = LaunchBehavior(["RunAtLoad": true, "ProgramArguments": ["/bin/tool", "--token", "abc"]])
        #expect(atLoad.runsAtLoad)
        #expect(atLoad.command == "/bin/tool --token \(CommandLineRedaction.hidden)")
        let timed = LaunchBehavior(["StartInterval": 600, "KeepAlive": ["NetworkState": true], "WatchPaths": ["/tmp/a"]])
        #expect(timed.interval == 600)
        #expect(timed.keepsAlive)
        #expect(timed.watchedPaths == ["/tmp/a"])
        #expect(LaunchBehavior(["Label": "x"]).isOnDemand)
        #expect(!timed.isOnDemand)
    }
}
