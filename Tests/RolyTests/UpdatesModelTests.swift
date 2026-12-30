// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct UpdatesModelTests {
    private func check(asked: Int, failed: [String]) -> UpdateCheck {
        var check = UpdateCheck()
        (check.asked, check.failed) = (asked, failed)
        return check
    }

    @Test func isCurrentOnlyWhenEverySourceAnswered() async throws {
        try await TestHome.run { home in
            #expect(UpdatesModel(folder: home.support, lastCheck: check(asked: 3, failed: [])).isEverythingCurrent)
            #expect(!UpdatesModel(folder: home.support, lastCheck: check(asked: 3, failed: ["Figma"])).isEverythingCurrent)
            #expect(!UpdatesModel(folder: home.support, lastCheck: check(asked: 3, failed: ["A", "B", "C"])).isEverythingCurrent)
        }
    }

    /// Roly can start again between a check that was not complete and the next one.
    @Test func remembersWhatCouldNotBeChecked() async throws {
        try await TestHome.run { home in
            let records = JSONStore<UpdateRecord>(name: "updates.json", folder: home.support)
            try records.save(UpdateRecord(updates: [], failed: ["Figma"]))
            let model = UpdatesModel(folder: home.support)
            #expect(!model.isEverythingCurrent)
            #expect(model.problem?.contains("Figma") == true)
        }
    }

    /// Command line tools come only from Homebrew.
    @Test func offersToolsOnlyWithHomebrew() {
        #expect(UpdatesView.Filter.offered(hasHomebrew: true) == [.all, .apps, .cli])
        #expect(UpdatesView.Filter.offered(hasHomebrew: false) == [.all, .apps])
    }

    @Test func readsARecordWithoutFailures() throws {
        let old = Data(#"{"date":0,"updates":[]}"#.utf8)
        #expect(try JSONDecoder().decode(UpdateRecord.self, from: old).failed == nil)
    }
}
