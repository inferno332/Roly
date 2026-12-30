// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Speaks through VoiceOver. Without it, nothing happens.
enum Announcer {
    static func say(_ message: String) { AccessibilityNotification.Announcement(message).post() }
}

extension View {
    /// Has VoiceOver say `message` once, when it turns into something new. Nil says nothing.
    func announces(_ message: String?) -> some View {
        onChange(of: message) { if let message { Announcer.say(message) } }
    }

    /// Has VoiceOver say how work ended, once.
    func announces(end isRunning: Bool, _ message: @escaping () -> String?) -> some View {
        onChange(of: isRunning) { if !isRunning, let message = message() { Announcer.say(message) } }
    }
}
