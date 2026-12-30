// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension UserDefaults {
    /// Runs `action` on the main thread after any setting changed. An observer with `queue: .main` would do so at once, but a
    /// setting can change on every thread, and that thread would wait for the main one, which may be waiting for it.
    static func onChange(_ action: @escaping @MainActor @Sendable () -> Void) {
        NotificationCenter.default.addObserver(forName: didChangeNotification, object: nil, queue: nil) { _ in
            Task { @MainActor in action() }
        }
    }
}
