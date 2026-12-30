// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Roly

/// Roly's questions at the start come one after the other.
@MainActor
struct StartQuestionsTests {
    /// Settings in a temporary folder.
    private let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "RolyTests-\(UUID().uuidString)").path)!

    private final class Updates { var starts = 0 }
    private let updates = Updates()

    private func start(patience: Duration = .seconds(600)) -> StartQuestions {
        StartQuestions(defaults: defaults, patience: patience) { [updates] in updates.starts += 1 }
    }

    @Test func theWelcomeWaitsForTheOfferAndTheUpdatesForTheWelcome() {
        let questions = start()
        questions.windowOpened(needsAccess: true)
        #expect(questions.sheet == nil && !defaults.bool(forKey: StartQuestions.welcomeKey), "A copy that takes over still shows the welcome")
        questions.offerAnswered(opensWindow: true)
        #expect(questions.sheet == .welcome && updates.starts == 0)
        questions.sheet = nil
        questions.sheetClosed()
        #expect(updates.starts == 1)
        // The window was closed and opened again.
        questions.windowOpened(needsAccess: true)
        #expect(questions.sheet == nil)
    }

    @Test(arguments: [true, false]) func theSecondStartAsksAboutUpdatesLast(isWindowFirst: Bool) {
        defaults.set(true, forKey: StartQuestions.welcomeKey)
        let questions = start()
        if isWindowFirst { questions.windowOpened(needsAccess: true) }
        questions.offerAnswered(opensWindow: true)
        if !isWindowFirst { questions.windowOpened(needsAccess: true) }
        #expect(questions.sheet == .access && updates.starts == 0)
        questions.sheetClosed()
        #expect(updates.starts == 1)
    }

    @Test func updatesStartAtOnceWhenThereIsNothingToAsk() {
        defaults.set(true, forKey: StartQuestions.welcomeKey)
        let questions = start()
        questions.windowOpened(needsAccess: false)
        questions.offerAnswered(opensWindow: true)
        #expect(questions.sheet == nil && updates.starts == 1)
    }

    /// At login only the menu bar item appears, so nobody would close the sheet.
    @Test func updatesDoNotWaitForAWindowThatStaysClosed() async {
        defaults.set(true, forKey: StartQuestions.welcomeKey)
        start().offerAnswered(opensWindow: false)
        #expect(updates.starts == 1)
        let hidden = start()
        hidden.windowOpened(needsAccess: true)
        hidden.offerAnswered(opensWindow: false)
        #expect(updates.starts == 2 && hidden.sheet == .access)

        let without = start(patience: .zero)
        without.offerAnswered(opensWindow: true)
        await wait { updates.starts == 3 }
    }
}
