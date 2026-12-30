// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import os
import Testing
@testable import RolyCore

struct ScanProgressTests {
    @Test func readsTheSectionMoleStarts() {
        #expect(MolePreview.section(in: "➤ Browsers") == "Browsers")
        #expect(MolePreview.section(in: "\u{1B}[1;35m➤\u{1B}[0m Developer tools") == "Developer tools")
        #expect(MolePreview.section(in: "  → User app cache · 29 items, 5.31GB dry") == nil)
        #expect(MolePreview.section(in: "➤ ") == nil)
    }

    @Test func itemsCanMoveWhileASearchOnlyAdds() {
        #expect(ScanProgress(steps: [.moreCaches]).isReadyToMove)
        var progress = ScanProgress.scan(withSessions: true)
        #expect(!progress.steps.contains(.moreCaches), "Mole's long search runs only when asked")
        for step in progress.steps where step != .managed {
            #expect(!progress.isReadyToMove, "\(step) is not done")
            progress.finish(step)
        }
        #expect(progress.isReadyToMove && !progress.isFinished)
        // One group searched again.
        #expect(!ScanProgress(steps: [.sessions]).isReadyToMove)
    }

    @Test func leavesOutWhatRunsOnlyWhenAsked() {
        let progress = ScanProgress.scan(withSessions: false)
        #expect(progress.steps.contains(.caches) && progress.steps.contains(.builds) && !progress.steps.contains(.moreCaches) && !progress.steps.contains(.sessions))
    }

    @Test func movesForwardWithEachSectionAndEndsAtOne() {
        var progress = ScanProgress(steps: [.duplicates, .moreCaches])
        #expect(progress.fraction == 0)
        progress.finish(.duplicates)
        let quick = progress.fraction
        #expect(quick > 0)
        progress.startCacheSection("Developer tools")
        let later = progress.fraction
        #expect(later > quick)
        // A report that arrives late does not move the bar back.
        progress.startCacheSection("Browsers")
        #expect(progress.fraction == later && progress.cacheSection == "Developer tools")
        // An unknown section changes nothing.
        progress.startCacheSection("Something new")
        #expect(progress.fraction == later)
        for step in ScanProgress.Step.allCases { progress.finish(step) }
        #expect(progress.fraction == 1 && progress.isFinished && progress.cacheSection == nil)
    }

    @Test func namesTheFirstUnfinishedStep() {
        var progress = ScanProgress(steps: [.orphans, .moreCaches])
        #expect(progress.label == String(localized: "Looking for data from removed apps…"))
        progress.finish(.orphans)
        progress.startCacheSection("Browsers")
        #expect(progress.label.contains("Browsers"))
        // A step that is not part of this scan is ignored.
        progress.finish(.builds)
        #expect(!progress.isFinished)
    }

    /// The first search already looks into Desktop and Downloads, so by the third one macOS has asked long ago.
    @Test func doesNotExplainThePermissionQuestionsTooLate() {
        #expect(!ScanProgress(steps: [.installers]).label.contains("macOS"))
    }

    @Test func passesEachLineAsItArrives() async throws {
        let lines = OSAllocatedUnfairLock<[String]>(initialState: [])
        let data = try await CommandRunner.run(
            URL(filePath: "/bin/sh"), ["-c", "printf 'one\\ntwo\\nthree'"], onLine: { line in lines.withLock { $0.append(line) } })
        // The last line has no line break, so only the whole output carries it.
        #expect(lines.withLock { $0 } == ["one", "two"])
        #expect(String(decoding: data, as: UTF8.self) == "one\ntwo\nthree")
    }
}
