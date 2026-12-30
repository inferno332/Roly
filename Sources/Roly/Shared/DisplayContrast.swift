// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Observation
import os

/// Whether the user asked macOS for more contrast. SwiftUI tells only a view about it, and the shared colours are plain
/// functions, so they read it here. A view that uses one of them is drawn again when the setting changes.
@Observable
final class DisplayContrast: Sendable {
    static let shared = DisplayContrast()
    @ObservationIgnored private let stored = OSAllocatedUnfairLock(initialState: false)

    var isIncreased: Bool {
        get {
            access(keyPath: \.isIncreased)
            return stored.withLock { $0 }
        }
        set { withMutation(keyPath: \.isIncreased) { stored.withLock { $0 = newValue } } }
    }

    /// Called once when the app starts.
    @MainActor func follow(_ workspace: NSWorkspace = .shared) {
        isIncreased = workspace.accessibilityDisplayShouldIncreaseContrast
        workspace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [self] _ in
            let isIncreasedNow = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            if isIncreased != isIncreasedNow { isIncreased = isIncreasedNow }
        }
    }
}
