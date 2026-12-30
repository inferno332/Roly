// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation
import Testing
@testable import RolyCore

@Suite struct ProgramNoteTests {
    private static let all: [ProgramNote] = ProgramNote.macOS + ProgramNote.helpers

    private func process(_ path: String, owner: UInt32 = getuid()) -> RunningProcess {
        RunningProcess(pid: 999_999, owner: owner, cpu: 0, memory: 0, path: path)
    }

    private func startupItem(_ label: String) -> StartupItem {
        StartupItem(label: label, file: URL(filePath: "/tmp/\(label).plist"), program: "/opt/x", scope: .user, isEnabled: true, isProgramMissing: false)
    }

    private func repeated(_ values: [String]) -> [String] {
        Dictionary(grouping: values) { $0.lowercased() }.filter { $0.value.count > 1 }.keys.sorted()
    }

    // MARK: The table

    @Test func noProgramHasTwoNotes() {
        #expect(repeated(Self.all.flatMap(\.names)).isEmpty)
        #expect(repeated(Self.all.flatMap(\.labels)).isEmpty)
        #expect(repeated(Self.all.map(\.purpose.key)).isEmpty)
    }

    @Test func everyNoteStandsForSomething() {
        for note in Self.all {
            #expect(!(note.names + note.labels).isEmpty, "\(note.purpose.key)")
            #expect((note.names + note.labels).allSatisfy { !$0.isEmpty }, "\(note.purpose.key)")
        }
    }

    @Test func everyTextIsASentenceInBothLanguages() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardizedFileURL
        let data = try Data(contentsOf: project.appending(path: "Localization/Localizable.xcstrings"))
        let strings = try JSONDecoder().decode(Catalog.self, from: data).strings
        for key in Set(Self.all.flatMap { [$0.purpose.key] + ($0.detail.map { [$0.key] } ?? []) }) {
            #expect(key.count > 5 && key.hasSuffix("."), "\(key)")
            let translation = strings[key]?.localizations?["vi"]?.stringUnit?.value ?? ""
            #expect(translation.hasSuffix(".") && translation != key, "\(key)")
        }
    }

    private struct Catalog: Decodable {
        struct Entry: Decodable { let localizations: [String: Localization]? }
        struct Localization: Decodable { let stringUnit: Unit? }
        struct Unit: Decodable { let value: String }
        let strings: [String: Entry]
    }

    // MARK: Which program gets a note

    @Test func aPartOfMacOSIsKnownOnlyInTheFoldersOfMacOS() {
        #expect(process("/System/Library/PrivateFrameworks/ChronoCore.framework/Support/chronod").note?.purpose.key.contains("widgets") == true)
        #expect(process("/usr/libexec/logd").note != nil)
        #expect(process("/usr/libexec/something").note == nil)
        // Anything can take the name.
        for path in ["/tmp/chronod", "/usr/local/bin/launchd", "/Users/x/Library/launchd", "launchd"] {
            #expect(process(path).note == nil, "\(path)")
        }
        #expect(process("/usr/libexec/GoogleUpdater").note == nil)
    }

    @Test func everyScannerOfXProtectIsKnown() {
        let folder = "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/MacOS/"
        let known = process(folder + "XProtect").note?.purpose.key
        #expect(known != nil)
        #expect(process(folder + "XProtectRemediatorAdload").note?.purpose.key == known)
    }

    @Test func aHelperIsKnownByItsProgramOrItsLabel() {
        let updater = "/Users/x/Library/Application Support/Google/GoogleUpdater/1.0/GoogleUpdater.app/Contents/MacOS/GoogleUpdater"
        let google = process(updater).note?.purpose.key
        #expect(google?.contains("Google") == true)
        for label in ["com.google.GoogleUpdater.wake", "com.google.keystone", "com.google.keystone.agent", "com.google.googleupdater.wake"] {
            #expect(startupItem(label).note?.purpose.key == google, "\(label)")
        }
        for label in ["com.google.keystones", "com.google", "org.google.keystone", "homebrew", ""] {
            #expect(startupItem(label).note == nil, "\(label)")
        }
        #expect(startupItem("homebrew.mxcl.postgresql@16").note != nil)
    }

    /// The label of an updater can begin like that of the program it updates.
    @Test func theLongestLabelDecides() throws {
        let updater = try #require(startupItem("com.logi.ghub.updater").note).purpose.key
        #expect(updater.contains("updater"))
        #expect(startupItem("com.logi.optionsplus.updater").note?.purpose.key == updater)
        #expect(try #require(startupItem("com.logi.ghub").note).purpose.key != updater)
        #expect(startupItem("com.wacom.UpdateHelper").note == nil)
    }

    // MARK: Stopping

    @Test func aNoteDoesNotMakeAPartOfMacOSStoppable() {
        for name in ProgramNote.macOS.flatMap(\.names) {
            let own = process("/usr/libexec/\(name)"), other = process("/usr/libexec/\(name)", owner: getuid() + 1)
            #expect(own.note != nil && own.stopRefusal == .partOfMacOS, "\(name)")
            #expect(other.stopRefusal == .otherUser, "\(name)")
        }
    }
}
