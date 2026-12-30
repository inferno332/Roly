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

    /// Or every icon asked for later would be missing until Roly starts again.
    @Test(.timeLimit(.minutes(1))) func iconsThatNeverComeDoNotHoldUpTheOthers() async {
        let isHeld = DispatchSemaphore(value: 0), hasAnswered = DispatchSemaphore(value: 0)
        let store = AppIconStore(patience: 0.2) { path in
            if path.contains("stuck") { isHeld.wait() } else { hasAnswered.signal() }
            return nil
        }
        let stuck = (0..<8).map { number in Task.detached { await store.load(forPath: "/Applications/stuck \(number).app") } }
        try? await Task.sleep(for: .milliseconds(300))
        let other = Task.detached { await store.load(forPath: "/Applications/other.app") }
        let hasCome = await withCheckedContinuation { answer in
            DispatchQueue.global().async { answer.resume(returning: hasAnswered.wait(timeout: .now() + 20) == .success) }
        }
        #expect(hasCome)
        for _ in stuck { isHeld.signal() }
        for icon in stuck + [other] { _ = await icon.value }
    }

    /// The process list asks for its icons again with each reading.
    @Test(.timeLimit(.minutes(1))) func aStuckIconIsWaitedForOnce() async {
        let isHeld = DispatchSemaphore(value: 0), paths = (0..<10).map { "/Applications/\($0).app" }
        let store = AppIconStore { _ in
            isHeld.wait()
            return nil
        }
        #expect(store.prewarm(paths) == paths)
        for _ in 0..<3 { #expect(store.prewarm(paths + ["/Applications/0.app"]).isEmpty) }
        #expect(store.prewarm(["/Applications/new.app"]) == ["/Applications/new.app"])
        for _ in 0...paths.count { isHeld.signal() }
        // Without an answer it can be asked for again.
        while store.prewarm(["/Applications/0.app"]).isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        isHeld.signal()
    }
}
