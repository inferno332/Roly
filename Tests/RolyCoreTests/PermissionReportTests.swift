// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import SQLite3
import Testing
@testable import RolyCore

struct PermissionReportTests {
    private let sandbox: Sandbox
    private let user: URL
    private let system: URL

    /// The table as macOS 14 and 15 make it, and with what later versions added.
    private static let layout14 = """
        CREATE TABLE access (service TEXT NOT NULL, client TEXT NOT NULL, client_type INTEGER NOT NULL, auth_value INTEGER NOT NULL,
        auth_reason INTEGER NOT NULL, auth_version INTEGER NOT NULL, csreq BLOB, policy_id INTEGER, indirect_object_identifier_type INTEGER,
        indirect_object_identifier TEXT NOT NULL DEFAULT 'UNUSED', indirect_object_code_identity BLOB, flags INTEGER,
        last_modified INTEGER NOT NULL DEFAULT 0, pid INTEGER, pid_version INTEGER, boot_uuid TEXT NOT NULL DEFAULT 'UNUSED',
        last_reminded INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (service, client, client_type, indirect_object_identifier))
        """
    private static let layout27 = layout14 + """
        ; ALTER TABLE access ADD COLUMN one_time_reprompt_eligible INTEGER;
        ALTER TABLE access ADD COLUMN reminder_count INTEGER NOT NULL DEFAULT 0;
        """

    init() throws {
        sandbox = try Sandbox()
        user = try sandbox.file("Library/Application Support/com.apple.TCC/TCC.db", bytes: 0)
        system = try sandbox.file("System Library/com.apple.TCC/TCC.db", bytes: 0)
    }

    private func run(_ sql: String, in file: URL) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        try #require(sqlite3_open(file.path, &database) == SQLITE_OK)
        try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
    }

    /// Each row is a service, a client, and the answer: 0 is off, 1 not decided, 2 on, 3 and 4 on in part or in full.
    private func fill(_ file: URL, layout: String = layout14, _ rows: [(String, String, Int)]) throws {
        try run(layout, in: file)
        for (number, row) in rows.enumerated() {
            try run("""
                INSERT INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier)
                VALUES ('kTCCService\(row.0)', '\(row.1)', \(row.1.hasPrefix("/") ? 1 : 0), \(row.2), 2, 1, 'object \(number)')
                """, in: file)
        }
    }

    private func makeApp(_ name: String) throws -> URL {
        let app = sandbox.apps.appending(path: name + ".app")
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        return app
    }

    private func read(_ installed: [String: URL] = [:]) -> PermissionReport? {
        PermissionReport(files: [user, system]) { installed[$0] }
    }

    @Test(arguments: [layout14, layout27]) func putsBothListsTogetherByApp(layout: String) throws {
        let camera = try makeApp("Studio"), notes = try makeApp("Jotter")
        try fill(user, layout: layout, [("Microphone", "com.acme.studio", 2), ("Camera", "com.acme.studio", 2), ("Photos", "com.acme.jotter", 3), ("Calendar", "com.acme.jotter", 4)])
        try fill(system, layout: layout, [("SystemPolicyAllFiles", "com.acme.studio", 2)])
        let report = try #require(read(["com.acme.studio": camera, "com.acme.jotter": notes]))
        #expect(report.apps.map(\.name) == ["Jotter", "Studio"])
        #expect(report.apps.map(\.permissions) == [[.calendars, .photos], [.fullDiskAccess, .camera, .microphone]])
        #expect(report.gone.isEmpty && !report.isPartial)
    }

    @Test func whatIsOffOrUnknownIsLeftOut() throws {
        let app = try makeApp("Studio")
        try fill(user, [("Camera", "com.acme.studio", 0), ("Microphone", "com.acme.studio", 1), ("Ubiquity", "com.acme.studio", 2), ("SomethingNew", "com.acme.studio", 2)])
        try fill(system, [])
        #expect(try #require(read(["com.acme.studio": app])).apps.isEmpty)
    }

    @Test func helpersAndPathsCountAsTheirApp() throws {
        let app = try makeApp("Studio")
        let tool = try sandbox.file("tools/lister")
        try fill(user, [
            ("Camera", "com.acme.studio.helper", 2), ("Microphone", app.path + "/Contents/MacOS/studio", 2),
            ("AppleEvents", "com.acme.studio", 0), ("AppleEvents", "com.acme.studio", 2), ("SystemPolicyDownloadsFolder", tool.path, 2),
        ])
        try fill(system, [("PostEvent", "com.acme.studio", 2), ("Accessibility", "com.acme.studio", 2)])
        let report = try #require(read(["com.acme.studio": app]))
        #expect(report.apps.map(\.id) == [tool.path, app.path])
        #expect(report.apps.map(\.name) == ["lister", "Studio"])
        #expect(report.apps.last?.permissions == [.accessibility, .camera, .microphone, .automation])
    }

    @Test func aToolNamedAfterItsVersionShowsWhereItIs() throws {
        let tool = try sandbox.file("tools/versions/2.1.3")
        try fill(user, [("Camera", tool.path, 2)])
        #expect(try #require(read()).apps.map(\.name) == [tool.path])
    }

    @Test func whatIsNotFoundIsKeptApart() throws {
        try fill(user, [
            ("Camera", "com.acme.removed", 2), ("Camera", sandbox.apps.path + "/Old.app/Contents/MacOS/old", 2),
            // Not found, but no sign of an app that was removed.
            ("Camera", "com.apple.some.service", 2), ("Camera", "/Volumes/RolyTests \(UUID().uuidString)/Tool.app", 2),
        ])
        try fill(system, [("SystemPolicyAllFiles", "/usr/libexec/sshd-keygen-wrapper", 2), ("Accessibility", "com.apple.finder", 2)])
        let report = try #require(read(["com.apple.finder": URL(filePath: "/System/Library/CoreServices/Finder.app")]))
        #expect(report.apps.isEmpty)
        #expect(report.gone.map(\.name) == ["com.acme.removed", "Old"])
    }

    /// As on macOS 27, where the list of the user is out of reach.
    @Test func oneListIsShownAsPartOfTheWhole() throws {
        try FileManager.default.removeItem(at: user)
        try fill(system, layout: Self.layout27, [("ScreenCapture", "com.acme.studio", 2)])
        let report = try #require(read(["com.acme.studio": try makeApp("Studio")]))
        #expect(report.isPartial)
        #expect(report.apps.map(\.permissions) == [[.screenRecording]])
    }

    @Test(arguments: ["CREATE TABLE other (service TEXT)", "CREATE TABLE access (service TEXT, client TEXT, allowed INTEGER)"])
    func anotherLayoutIsNoListAtAll(layout: String) throws {
        try run(layout, in: user)
        try Data("not a database, only text that is long enough".utf8).write(to: system)
        #expect(read() == nil)
    }

    @Test func readsWithoutALockAndWithoutATrace() throws {
        try fill(user, [("Camera", "com.acme.removed", 2)])
        let folder = user.deletingLastPathComponent().path, before = try Data(contentsOf: user)
        var writer: OpaquePointer?
        defer { sqlite3_close(writer) }
        try #require(sqlite3_open(user.path, &writer) == SQLITE_OK)
        try #require(sqlite3_exec(writer, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
        #expect(read()?.gone.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["TCC.db"])
        #expect(try Data(contentsOf: user) == before)
    }

    @Test func anotherCopyOfAnAppMayUseTheSame() throws {
        let app = try makeApp("Studio"), copy = try makeApp("Studio 2"), other = try makeApp("Jotter")
        try fill(user, [("Camera", "com.acme.studio", 2)])
        let report = try #require(read(["com.acme.studio": app]))
        func installed(_ url: URL, _ id: String) -> InstalledApp {
            InstalledApp(url: url, name: "", bundleID: id, version: "", build: "", feedURL: nil, isAppStore: false, lastUsed: nil)
        }
        #expect(report.permissions(of: installed(app, "com.acme.studio")) == [.camera])
        #expect(report.permissions(of: installed(copy, "com.acme.studio")) == [.camera])
        #expect(report.permissions(of: installed(other, "com.acme.jotter")).isEmpty)
    }

    @Test func everyPermissionHasItsOwnPlaceInSystemSettings() {
        let links = Permission.allCases.map(\.settingsURL.absoluteString)
        #expect(links.allSatisfy { $0.contains("?Privacy_") })
        // Screen and system audio share a list.
        #expect(Set(links).count == links.count - 1)
    }
}
