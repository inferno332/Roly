// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct CleanReminderTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [(nil, true), (0.0, false), (6.9, false), (7.0, true), (30.0, true), (-1.0, true)] as [(Double?, Bool)])
    func isDueAfterAWeek(daysAgo: Double?, isDue: Bool) {
        #expect(CleanReminder.isDue(lastLook: daysAgo.map { Self.now.addingTimeInterval(-$0 * 86_400) }, now: Self.now) == isDue)
    }

    /// The same three limits as on Clean Up: what an open app uses, what the user always skips, and what is too little.
    @Test func countsOnlyWhatIsSafeNow() async throws {
        let sandbox = try Sandbox()
        for app in ["com.acme.idle", "com.acme.open", "com.acme.kept"] {
            try sandbox.file("Library/Caches/\(app)/data", bytes: 50_000)
        }
        let store = ProtectedPaths(store: JSONStore(name: "protected.json", folder: sandbox.root))
        try store.save([sandbox.home.appending(path: "Library/Caches/com.acme.kept").path])
        func size(minimum: Int64) async -> Int64? {
            await CleanReminder(
                finder: CacheFinder(home: sandbox.home.path, applications: sandbox.apps.path, temporaryCaches: sandbox.root.appending(path: "C"),
                                    canReadContainers: true, runningPrograms: { [] }),
                scanner: CleanScanner(home: sandbox.home.path) { _ in nil }, protected: store, minimum: minimum
            ).size(whileOpen: OpenApps([OpenApp(bundleID: "com.acme.open", name: "Open", canQuit: true)]))
        }
        let found = try #require(await size(minimum: 1))
        #expect((50_000..<100_000).contains(found))
        #expect(await size(minimum: 100_000) == nil)
    }
}
