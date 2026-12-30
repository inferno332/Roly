// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Speaks through VoiceOver. Without it, nothing happens.
enum Announcer {
    static func say(_ message: String) { AccessibilityNotification.Announcement(message).post() }
}

extension EnvironmentValues {
    /// How a view announces something. A test listens in its place.
    @Entry var announce: @Sendable @MainActor (String) -> Void = { Announcer.say($0) }
}

extension View {
    /// Has VoiceOver say `message` once, when it turns into something new. Nil says nothing.
    func announces(_ message: String?) -> some View { modifier(Announces(event: message, message: message)) }

    /// Has VoiceOver tell about each new `event`, also when the words are the same as the last time. Nil says nothing.
    func announces<Event: Equatable>(_ event: Event?, _ spoken: (Event) -> String?) -> some View {
        modifier(Announces(event: event, message: event.flatMap(spoken)))
    }

    /// Has VoiceOver say how work ended, once.
    func announces(end isRunning: Bool, _ message: @escaping () -> String?) -> some View {
        onChange(of: isRunning) { if !isRunning, let message = message() { Announcer.say(message) } }
    }
}

private struct Announces<Event: Equatable>: ViewModifier {
    let event: Event
    let message: String?
    @Environment(\.announce) private var announce

    func body(content: Content) -> some View {
        content.onChange(of: event) { if let message { announce(message) } }
    }
}
