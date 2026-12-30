// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// What the context menu of a row holds, behind a button for people who work without a mouse.
/// It shows only while Keyboard navigation is on in System Settings, so the rows stay calm for everyone else.
struct RowMenuButton<Entries: View>: View {
    /// The name of the row, for VoiceOver.
    let row: String
    @ViewBuilder let entries: Entries
    // Asks again when the user comes back from System Settings.
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let _ = appearsActive
        if NSApplication.shared.isFullKeyboardAccessEnabled {
            Menu { entries } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Surface.muted(scheme))
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(FocusablePlainButtonStyle()).menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for \(row)")
        }
    }
}
