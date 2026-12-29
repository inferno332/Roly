// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct UpdateInstalledTests {
    private func update(_ current: String, _ latest: String, app: URL? = nil, cask: Bool = true) -> AppUpdate {
        .init(name: "Tool", current: current, latest: latest, source: .homebrew(name: "tool", isCask: cask), app: app)
    }

    @Test(arguments: [("2.0", true), ("2.1", true), ("1.5", false), ("1.0", false)])
    func comparesWithTheInstalledApp(installed: String, isSettled: Bool) throws {
        let sandbox = try Sandbox()
        let plist = try sandbox.file("Tool.app/Contents/Info.plist")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": installed], format: .xml, options: 0).write(to: plist)
        let app = sandbox.home.appending(path: "Tool.app")
        #expect(UpdateChecker.isSettled(update("1.0", "2.0", app: app), homebrew: []) == isSettled)
    }

    @Test func keepsANewBuildOfTheSameVersion() throws {
        let sandbox = try Sandbox()
        let plist = try sandbox.file("Tool.app/Contents/Info.plist")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "2.0"], format: .xml, options: 0).write(to: plist)
        #expect(!UpdateChecker.isSettled(update("2.0", "2.0", app: sandbox.home.appending(path: "Tool.app")), homebrew: []))
    }

    /// The app leaves out the revision or the beta that Homebrew counts, as Emacs and KeePassXC do.
    @Test(arguments: [("31.1-1", "31.1-2", "31.1"), ("2.8.0-beta1", "2.8.0-beta2", "2.8.0")])
    func keepsAnUpdateThatOnlyHomebrewCanTell(current: String, latest: String, installed: String) throws {
        let sandbox = try Sandbox()
        let plist = try sandbox.file("Tool.app/Contents/Info.plist")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": installed], format: .xml, options: 0).write(to: plist)
        #expect(!UpdateChecker.isSettled(update(current, latest, app: sandbox.home.appending(path: "Tool.app")), homebrew: []))
    }

    @Test func findsAToolFromAnotherSource() throws {
        let sandbox = try Sandbox()
        _ = try sandbox.file("Cellar/tool/2.0/bin/tool")
        let tool = AppUpdate(name: "acme/tap/tool", current: "1.0", latest: "2.0", source: .homebrew(name: "acme/tap/tool", isCask: false))
        #expect(UpdateChecker.isSettled(tool, homebrew: [sandbox.home]))
    }

    @Test func dropsARemovedApp() throws {
        let sandbox = try Sandbox()
        #expect(UpdateChecker.isSettled(update("1.0", "2.0", app: sandbox.home.appending(path: "Gone.app")), homebrew: []))
    }

    @Test(arguments: [("2.0", true), ("2.0_1", true), ("2.0.1", false), ("1.0", false)])
    func looksInTheCellar(folder: String, isSettled: Bool) throws {
        let sandbox = try Sandbox()
        _ = try sandbox.file("Cellar/tool/\(folder)/bin/tool")
        #expect(UpdateChecker.isSettled(update("1.0", "2.0", cask: false), homebrew: [sandbox.home]) == isSettled)
    }
}
