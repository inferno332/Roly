// SPDX-License-Identifier: GPL-3.0-or-later
import CoreGraphics
import Foundation
import Testing
@testable import Roly

struct AppIconTests {
    /// macOS can keep a question for an icon waiting without an end.
    @Test(.timeLimit(.minutes(1))) func otherWorkGoesOnWhileIconsAreWaitedFor() async {
        let isHeld = DispatchSemaphore(value: 0), count = 3 * ProcessInfo.processInfo.activeProcessorCount
        let store = AppIconStore { _ in
            isHeld.wait()
            return nil
        }
        let icons = (0..<count).map { number in Task.detached { await store.load(forPath: "/Applications/\(number).app") } }
        // All of them have asked by the time that work of a lower priority had its turn.
        for _ in 0..<count { await Task.detached(priority: .utility) {}.value }
        for _ in 0..<count { isHeld.signal() }
        for icon in icons { #expect(await icon.value == nil) }
    }
}
