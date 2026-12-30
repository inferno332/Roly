// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

/// What the pages say on a Mac where Roly may not read everything.
@MainActor
struct FirstRunTests {
    private struct Failure: Error {}

    @Test func aFailedSearchIsNotATidyMac() {
        let model = CleanModel()
        #expect(!model.hasFailedSearch)
        model.fail(.moreCaches, Failure())
        #expect(!model.hasFailedSearch, "Mole only adds to what Roly searched itself")
        model.fail(.builds, Failure())
        #expect(model.hasFailedSearch)
        model.clear()
        #expect(!model.hasFailedSearch)
    }

    @Test func nothingFoundClaimsNoMoreThanWasSeen() {
        let whole = CleanView.nothingFound(sawEverything: true), part = CleanView.nothingFound(sawEverything: false)
        #expect(whole.title != part.title && whole.detail != part.detail)
    }

    /// Protected files look as if they were not there, so there is nothing to compact and no failure to report.
    @Test func hiddenDatabasesAreNotCalledCompact() throws {
        let library = URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)")
        let messages = library.appending(path: "Messages")
        try FileManager.default.createDirectory(at: messages, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: messages.appending(path: "chat.db"))
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: messages.path)
            try? FileManager.default.removeItem(at: library)
        }
        #expect(SystemUpkeep.databases(library: library).count == 1)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: messages.path)
        #expect(SystemUpkeep.databases(library: library).isEmpty)

        let allowed = UpkeepSection.compactionNote([], access: .granted)
        #expect(UpkeepSection.compactionNote([], access: .denied) != allowed)
        #expect(UpkeepSection.compactionNote([.alreadyCompact], access: .granted) == allowed)
        for skipped in [SystemUpkeep.Compaction.tooLarge, .failed, .appOpen("Mail")] {
            let note = UpkeepSection.compactionNote([.alreadyCompact, skipped], access: .granted)
            #expect(!note.isEmpty && !note.contains(allowed), "Something was left out")
        }
        #expect(UpkeepSection.compactionNote([.failed], access: .denied) == UpkeepSection.compactionNote(nil, access: .denied))
    }

    @Test func aRefusedMoveDoesNotCountZeroItems() {
        let refused = RemovalResult(failures: [RemovalFailure(path: "/tmp/a", error: CocoaError(.fileWriteNoPermission))])
        #expect(!refused.summary.contains("0"))
        #expect(Announcements.spoken(refused).hasPrefix(refused.summary))
    }
}
