// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import Testing
@testable import Roly
@testable import RolyCore

@MainActor
struct AnnouncementTests {
    @MainActor private final class Heard { var words: [String] = [] }

    /// The second time says the same words, and is news all the same.
    @Test func putsBackOneFileAfterTheOtherAndSaysSoEachTime() async throws {
        try await TestHome.run { home in
            let files = try ["a", "b"].map { try home.file("Movies/\($0).mov") }
            _ = await home.history.remove(files.map { .init(path: $0.path, size: 100, purpose: .userFile) }, title: "Clean up")
            let heard = Heard()
            let words = Announcements(
                clean: CleanModel(skipList: home.skipList), apps: AppsModel(folder: home.support), disk: DiskModel(folder: home.support),
                updates: UpdatesModel(folder: home.support), maintenance: MaintenanceModel(defaults: UserDefaults(suiteName: TestSettings.file())!),
                startup: StartupModel(), processes: ProcessesModel())
            let view = NSHostingView(rootView: Color.clear.modifier(words)
                .environment(ToolsModel(volumes: { [] })).environment(home.history).environment(\.announce) { heard.words.append($0) })
            view.layoutSubtreeIfNeeded()

            for count in 1...2 {
                let batch = try #require(home.history.batches.first)
                await home.history.restore(batch, only: batch.items.first)
                // A view without a window is only brought up to date when asked.
                await wait {
                    view.layoutSubtreeIfNeeded()
                    return heard.words.count == count
                }
            }
            #expect(heard.words.count == 2 && Set(heard.words).count == 1)
        }
    }
}
