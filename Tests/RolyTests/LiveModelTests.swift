// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Testing
@testable import Roly
@testable import RolyCore

/// Nothing is read while no window, panel or menu bar item shows it.
@MainActor
struct LiveModelTests {
    /// Long enough for a slow Mac, and shorter than the pause itself, which is a minute at least.
    private func waits(for isTrue: () -> Bool) async -> Bool {
        for _ in 0..<300 where !isTrue() { try? await Task.sleep(for: .milliseconds(100)) }
        return isTrue()
    }

    @Test func thePanelEndsThePause() async throws {
        let live = LiveModel { false }
        try await Task.sleep(for: .seconds(1))
        #expect(live.menuText == "–" && live.history.isEmpty, "nothing was read")
        live.isPanelOpen = true
        #expect(await waits { live.metrics?.cpuPercent != nil && !live.history.isEmpty })
    }

    @Test func aSettingEndsThePause() async throws {
        var isShown = false
        let live = LiveModel { isShown }
        try await Task.sleep(for: .seconds(1))
        #expect(live.menuText == "–")
        isShown = true
        NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: nil)
        #expect(await waits { live.menuText != "–" })
    }
}
