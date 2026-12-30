// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct FinderServicesTests {
    /// What each service opens for these items on the pasteboard.
    private func opened(_ items: [any NSPasteboardWriting]) -> (uninstall: [String], disk: [String]) {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        var urls: [URL] = [], error: NSString = ""
        let services = FinderServices { urls = $0 }
        services.uninstallWithRoly(pasteboard, userData: "", error: &error)
        let uninstall = urls.map(\.path)
        urls = []
        services.showInRolyDiskUsage(pasteboard, userData: "", error: &error)
        return (uninstall, urls.map(\.path))
    }

    @Test func takesAppsAndFoldersFromFinder() async throws {
        try await TestHome.run { home in
            try home.install("Demo", id: "com.acme.demo")
            let app = home.apps.appending(path: "Demo.app"), file = try home.file("Documents/a.txt")
            let folder = file.deletingLastPathComponent()
            let all = opened([app as NSURL, folder as NSURL, file as NSURL])
            #expect(all.uninstall == [app.path])
            #expect(all.disk == [folder.path], "Neither a file nor an app")
        }
    }

    @Test func takesAFileThatIsNamedByItsNumber() async throws {
        try await TestHome.run { home in
            let folder = try home.file("Documents/a.txt").deletingLastPathComponent()
            let reference = try #require((folder as NSURL).fileReferenceURL() as NSURL?)
            #expect(opened([reference]).disk == [folder.path])
        }
    }

    @Test func ignoresWhatIsNotALocalFile() throws {
        for address in ["https://example.com/Demo.app", "file://server/share/Demo.app", "ftp://example.com/folder/"] {
            let found = opened([try #require(NSURL(string: address))])
            #expect(found.uninstall.isEmpty && found.disk.isEmpty, "\(address)")
        }
        let text = opened(["/Applications" as NSString])
        #expect(text.uninstall.isEmpty && text.disk.isEmpty)
    }

    /// macOS finds a service by its name in the Info.plist, and says nothing when there is no such method or title.
    @Test func theInfoPlistNamesWhatRolyAnswers() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardizedFileURL
        let script = try String(contentsOf: project.appending(path: "scripts/build-app.sh"), encoding: .utf8)
        let start = try #require(script.range(of: "<?xml")), end = try #require(script.range(of: "</plist>"))
        let plist = try PropertyListSerialization.propertyList(from: Data(script[start.lowerBound..<end.upperBound].utf8), format: nil)
        let services = try #require((plist as? [String: Any])?["NSServices"] as? [[String: Any]])
        #expect(services.count == 2)

        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: project.appending(path: "Localization/ServicesMenu.xcstrings")))
        let titles = try #require((catalog as? [String: Any])?["strings"] as? [String: Any])
        for service in services {
            let message = try #require(service["NSMessage"] as? String)
            #expect(FinderServices.instancesRespond(to: Selector("\(message):userData:error:")))
            #expect(titles[try #require((service["NSMenuItem"] as? [String: String])?["default"])] != nil)
        }
    }
}
